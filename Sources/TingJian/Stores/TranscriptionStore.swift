import AppKit
import AVFoundation
import Observation
import TranscriptCore
import UniformTypeIdentifiers

@MainActor @Observable final class TranscriptionStore {
    var recordings: [Recording] = []
    var selection: UUID?
    var status = "准备好把声音留成文字"
    var engineReady = false
    var discovery = ModelDiscovery()
    var isDetecting = false
    var activeID: UUID?
    var message: String?
    var showingMessage = false
    var showTimeline = false
    @ObservationIgnored private var service: EngineService?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var queueStopped = false
    var selected: Recording? { recordings.first { $0.id == selection } }
    var isRunning: Bool { activeID != nil }
    var waitingCount: Int { recordings.filter { $0.state == .waiting }.count }
    var engineTitle: String { isDetecting ? "正在检测本地语音模型…" : (engineReady ? "本地引擎已就绪" : discovery.summary) }
    private var history: URL { EngineService.support.appendingPathComponent("history.json") }

    init() {
        engineReady = EngineService().isReady
        if let data = try? Data(contentsOf: history), let saved = try? JSONDecoder().decode([Recording].self, from: data) {
            recordings = saved.map { item in
                var copy = item
                if copy.state == .running { copy.state = .cancelled }
                return copy
            }
            selection = recordings.first?.id
        }
    }
    func detectModels() async {
        guard !isDetecting else { return }
        isDetecting = true
        discovery = await Task.detached(priority: .utility) { ModelDiscovery.scan() }.value
        engineReady = EngineService().isReady
        isDetecting = false
    }
    func notify(_ text: String) { message = text; showingMessage = true }
    func add(_ urls: [URL]) {
        var bad: [String] = []
        for url in urls {
            let ext = url.pathExtension.lowercased()
            guard ["m4a", "mp3", "wav", "aif", "aiff", "aac", "caf", "mp4", "mov", "flac"].contains(ext),
                  (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { bad.append(url.lastPathComponent); continue }
            if let existing = recordings.first(where: { $0.source.standardizedFileURL == url.standardizedFileURL && $0.state != .completed }) { selection = existing.id; continue }
            let item = Recording(source: url)
            recordings.append(item); selection = item.id
            Task { [weak self] in
                if let duration = try? await AVURLAsset(url: url).load(.duration), duration.seconds.isFinite, duration.seconds > 0 {
                    self?.update(item.id) { $0.duration = duration.seconds }; self?.save()
                }
            }
        }
        save()
        if !bad.isEmpty { notify("以下文件不是支持的录音格式：\n" + bad.joined(separator: "\n")) }
    }
    func chooseFiles() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.audio, .movie]; panel.allowsMultipleSelection = true
        panel.message = "选择要转写的本地录音"
        if panel.runModal() == .OK { add(panel.urls) }
    }
    func start() {
        guard !isRunning else { return }
        if let item = selected, [.failed, .cancelled].contains(item.state) { update(item.id) { $0.state = .waiting } }
        guard waitingCount > 0 else { return }
        queueStopped = false
        work = Task { [weak self] in await self?.runQueue() }
    }
    private func runQueue() async {
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "正在本地转写录音")
        defer { ProcessInfo.processInfo.endActivity(activity); activeID = nil; service = nil; work = nil; save() }
        while !queueStopped, let next = recordings.first(where: { $0.state == .waiting }) {
            activeID = next.id; selection = next.id
            update(next.id) { $0.state = .running; $0.segments = []; $0.progress = 0; $0.processed = 0; $0.error = nil }
            save()
            let runner = EngineService(); service = runner
            var accumulator = TranscriptAccumulator()
            do {
                let access = next.source.startAccessingSecurityScopedResource()
                defer { if access { next.source.stopAccessingSecurityScopedResource() } }
                for try await event in runner.transcribe(next.source, in: next.directory) {
                    switch event {
                    case .status(let text): status = text
                    case .progress(let seconds):
                        engineReady = true; status = "正在本地转写…"
                        update(next.id) { $0.processed = seconds; $0.progress = $0.duration > 0 ? min(0.99, seconds / $0.duration) : 0 }
                    case .segments(let segments):
                        accumulator.append(segments)
                        update(next.id) { $0.segments = accumulator.segments }
                        save()
                    }
                }
                guard !accumulator.segments.isEmpty else { throw AppFailure("未识别到可转写的语音。请检查录音内容和音量。") }
                try writeOutputs(next.id)
                update(next.id) { $0.state = .completed; $0.progress = 1; $0.processed = $0.duration }
                engineReady = true; status = "转写完成，两份 TXT 已自动保存"
            } catch is CancellationError {
                update(next.id) { $0.state = .cancelled }
                status = "转写已停止，已识别的内容仍可预览和导出"
            } catch {
                update(next.id) { $0.state = .failed; $0.error = error.localizedDescription }
                status = "转写失败，可重试或查看详情"
                queueStopped = true
            }
            save()
        }
    }
    func stop() { queueStopped = true; service?.cancel() }
    func removeSelected() {
        guard let item = selected, item.id != activeID else { return }
        recordings.removeAll { $0.id == item.id }; selection = recordings.first?.id; save()
    }
    private func update(_ id: UUID, _ operation: (inout Recording) -> Void) {
        if let index = recordings.firstIndex(where: { $0.id == id }) { operation(&recordings[index]) }
    }
    private func save() {
        do {
            try FileManager.default.createDirectory(at: EngineService.support, withIntermediateDirectories: true)
            try JSONEncoder().encode(recordings).write(to: history, options: .atomic)
        } catch { status = "历史记录保存失败：\(error.localizedDescription)" }
    }
    private func writeOutputs(_ id: UUID) throws {
        guard let item = recordings.first(where: { $0.id == id }) else { return }
        try FileManager.default.createDirectory(at: item.directory, withIntermediateDirectories: true)
        try TranscriptFormat.plain(item.segments).write(to: item.plainFile, atomically: true, encoding: .utf8)
        try TranscriptFormat.timed(item.segments).write(to: item.timedFile, atomically: true, encoding: .utf8)
    }
    func export(timeline: Bool) {
        guard let item = selected, !item.segments.isEmpty else { return }
        let panel = NSSavePanel(); panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = item.name + (timeline ? "-带时间轴.txt" : "-文字稿.txt")
        if panel.runModal() == .OK, let url = panel.url {
            do { try (timeline ? TranscriptFormat.timed(item.segments) : TranscriptFormat.plain(item.segments)).write(to: url, atomically: true, encoding: .utf8) }
            catch { notify("导出失败：\(error.localizedDescription)") }
        }
    }
    func exportBoth() {
        guard let item = selected, !item.segments.isEmpty else { return }
        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true; panel.prompt = "导出两份 TXT"
        if panel.runModal() == .OK, let folder = panel.url {
            do {
                var dest = folder.appendingPathComponent(item.name + "-转写结果", isDirectory: true)
                if dest.exists { dest = folder.appendingPathComponent(item.name + "-转写结果-" + String(UUID().uuidString.prefix(8)), isDirectory: true) }
                try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
                try TranscriptFormat.plain(item.segments).write(to: dest.appendingPathComponent(item.plainFile.lastPathComponent), atomically: true, encoding: .utf8)
                try TranscriptFormat.timed(item.segments).write(to: dest.appendingPathComponent(item.timedFile.lastPathComponent), atomically: true, encoding: .utf8)
                NSWorkspace.shared.activateFileViewerSelecting([dest])
            } catch { notify("导出失败：\(error.localizedDescription)") }
        }
    }
    func copyText() {
        guard let item = selected else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(showTimeline ? TranscriptFormat.timed(item.segments) : TranscriptFormat.plain(item.segments), forType: .string)
    }
    func reveal() {
        guard let item = selected else { return }
        do { try writeOutputs(item.id); NSWorkspace.shared.activateFileViewerSelecting([item.plainFile, item.timedFile]) }
        catch { notify(error.localizedDescription) }
    }
}
