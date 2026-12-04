import AppKit
import Observation
import TranscriptCore

@MainActor @Observable final class MeetingStore {
    enum State: String { case idle, preparing, recording, finishing, completed, failed }
    var state: State = .idle
    var source: MeetingAudioCapture.Source = .microphone
    var elapsed: Double = 0
    var level: Float = 0
    var interim = ""
    var segments: [TranscriptSegment] = []
    var status = "选择音源，开始会议字幕"
    var error: String?
    var directory: URL?
    var compact = false
    @ObservationIgnored private var engine: LiveEngine?
    @ObservationIgnored private var capture: MeetingAudioCapture?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var accumulator = TranscriptAccumulator()
    @ObservationIgnored private var activity: NSObjectProtocol?
    @ObservationIgnored private var finishWatchdog: Task<Void, Never>?
    var isBusy: Bool { [.preparing, .recording, .finishing].contains(state) }
    var caption: String { !interim.isEmpty ? interim : (segments.last?.text ?? "正在聆听…") }
    var canReveal: Bool { directory?.exists == true }

    func start(replay: URL? = nil) {
        guard !isBusy else { return }
        state = .preparing; error = nil; elapsed = 0; segments = []; interim = ""; level = 0; accumulator = TranscriptAccumulator()
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let folder = EngineService.support.appendingPathComponent("Meetings/会议_" + formatter.string(from: Date()) + "_" + UUID().uuidString.prefix(6), isDirectory: true)
        directory = folder
        let engine = LiveEngine(); self.engine = engine
        status = "正在准备本地字幕引擎…"
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "会议录音和实时字幕")
        task = Task { [weak self, engine] in
            guard let self else { return }
            defer {
                if let activity { ProcessInfo.processInfo.endActivity(activity) }
                activity = nil; self.engine = nil; task = nil; finishWatchdog?.cancel(); finishWatchdog = nil
            }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try persist()
                for try await event in engine.start(in: folder) {
                    switch event {
                    case .ready:
                        guard state == .preparing else { engine.finish(); continue }
                        if let replay {
                            // Developer regression mode: feeds an existing WAV at wall-clock speed, no device capture.
                            state = .recording; status = "实时回放测试"
                            Task { await self.replay(replay, into: engine) }
                        } else {
                            let capture = MeetingAudioCapture(); self.capture = capture
                            status = "正在连接音源…"
                            try await capture.start(source: source, recording: folder.appendingPathComponent("会议录音.wav")) { [weak self, weak engine] data, seconds, peak in
                                let accepted = engine?.send(data) ?? false
                                Task { @MainActor in
                                    guard let self else { return }
                                    self.elapsed = seconds; self.level = peak
                                    if !accepted, self.state == .recording { await self.failAndFinish(AppFailure("识别处理速度不足，录音已保留。请结束后使用录音转写。")) }
                                }
                            } onFailure: { [weak self] problem in Task { @MainActor in await self?.failAndFinish(problem) } }
                            guard state == .preparing else { await capture.stop(); engine.finish(); continue }
                            state = .recording; status = "会议录音中 · 本地实时字幕"
                        }
                    case .interim(let partial):
                        interim = partial.text
                    case .segments(let values):
                        accumulator.append(values); segments = accumulator.segments; interim = ""
                        try persist()
                    case .progress: break
                    }
                }
                if let capture { await capture.stop(); self.capture = nil }
                state = error == nil ? .completed : .failed
                try persist()
                status = error == nil ? "会议已保存 · 录音和两份 TXT" : "录音已保存，字幕未完整完成"
            } catch {
                if let capture { await capture.stop(); self.capture = nil }
                self.error = error.localizedDescription; state = .failed; status = elapsed > 0 ? "会议已停止，已采集的录音仍保留" : "会议未开始，请检查音源权限"
                try? persist()
            }
        }
    }
    func stop() {
        guard state == .recording || state == .preparing else { return }
        state = .finishing; status = "正在收尾并保存…"; level = 0
        Task {
            if let capture { await capture.stop(); self.capture = nil }
            engine?.finish()
            // If preparation has not spawned the engine yet, cancelling avoids a stranded loading panel.
            if elapsed == 0, segments.isEmpty { engine?.cancel() }
        }
        finishWatchdog = Task {
            try? await Task.sleep(for: .seconds(45))
            if !Task.isCancelled, state == .finishing { error = "字幕收尾超时，录音和已识别文字已保留。"; engine?.cancel() }
        }
    }
    private func failAndFinish(_ problem: Error) async {
        guard state == .recording || state == .preparing else { return }
        error = problem.localizedDescription; stop()
    }
    private func persist() throws {
        guard let directory else { return }
        try TranscriptFormat.plain(segments).write(to: directory.appendingPathComponent("会议文字稿.txt"), atomically: true, encoding: .utf8)
        try TranscriptFormat.timed(segments).write(to: directory.appendingPathComponent("会议时间轴.txt"), atomically: true, encoding: .utf8)
        try JSONEncoder().encode(segments).write(to: directory.appendingPathComponent("segments.json"), options: .atomic)
        let metadata: [String: Any] = ["source": source.rawValue, "state": state.rawValue, "duration": elapsed, "updatedAt": ISO8601DateFormatter().string(from: Date()), "error": error ?? ""]
        try JSONSerialization.data(withJSONObject: metadata, options: [.prettyPrinted, .sortedKeys]).write(to: directory.appendingPathComponent("会议信息.json"), options: .atomic)
    }
    func reveal() { if let directory { NSWorkspace.shared.open(directory) } }
    func revealHistory() {
        let folder = EngineService.support.appendingPathComponent("Meetings", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }
    func export() {
        guard let directory else { return }
        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true; panel.prompt = "导出会议文件"
        if panel.runModal() == .OK, let folder = panel.url {
            do {
                var destination = folder.appendingPathComponent(directory.lastPathComponent)
                if destination.exists { destination = folder.appendingPathComponent(directory.lastPathComponent + "-" + UUID().uuidString.prefix(6)) }
                try FileManager.default.copyItem(at: directory, to: destination)
                NSWorkspace.shared.activateFileViewerSelecting([destination])
            } catch { self.error = "导出失败：\(error.localizedDescription)" }
        }
    }
    private func replay(_ source: URL, into engine: LiveEngine) async {
        do {
            let temporary = directory!.appendingPathComponent("replay.pcm")
            let converter = Process(); converter.executableURL = URL(fileURLWithPath: "/usr/bin/afconvert")
            converter.arguments = ["-f", "WAVE", "-d", "LEI16@16000", "-c", "1", source.path, temporary.path]
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                converter.terminationHandler = { process in
                    if process.terminationStatus == 0 { continuation.resume() } else { continuation.resume(throwing: AppFailure("回放转换失败")) }
                }
                do { try converter.run() } catch { continuation.resume(throwing: error) }
            }
            let file = try Data(contentsOf: temporary)
            var position = 12; var pcm = Data()
            while position + 8 <= file.count {
                let count = Int(file[position+4..<position+8].enumerated().reduce(UInt32(0)) { $0 | UInt32($1.element) << ($1.offset*8) })
                if String(decoding: file[position..<position+4], as: UTF8.self) == "data" { pcm = file.subdata(in: position+8..<min(file.count,position+8+count)); break }
                position += 8+count+(count%2)
            }
            guard !pcm.isEmpty else { throw AppFailure("回放音频无数据") }
            let archive = try PCMArchive(url: directory!.appendingPathComponent("会议录音.wav"))
            for start in stride(from: 0, to: pcm.count, by: 3200) {
                guard state == .recording else { break }
                let part = pcm.subdata(in: start..<min(start+3200, pcm.count)); try archive.append(part)
                guard engine.send(part) else { throw AppFailure("Replay send failed") }
                elapsed = Double(start+part.count)/32000
                try await Task.sleep(for: .milliseconds(100))
            }
            try archive.close(); try? FileManager.default.removeItem(at: temporary); stop()
        } catch { await failAndFinish(error) }
    }
}
