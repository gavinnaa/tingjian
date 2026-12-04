import Foundation
import TranscriptCore
import Darwin

enum WorkerEvent: Sendable {
    case status(String)
    case progress(Double)
    case segments([TranscriptSegment])
}
struct AppFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}

final class EngineService: @unchecked Sendable {
    static let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("TingJian", isDirectory: true)
    static let cache = support.appendingPathComponent("Engine-v1", isDirectory: true)
    static let app = URL(fileURLWithPath: "/Library/Input Methods/DoubaoIme.app", isDirectory: true)
    private let lock = NSLock()
    private var process: Process?
    private var stopped = false
    var isReady: Bool { Self.cache.appendingPathComponent("ready.txt").exists && Self.cache.appendingPathComponent("plain.model").exists }
    static var hasInstallation: Bool { app.exists }

    func cancel() {
        lock.lock(); stopped = true; let current = process; lock.unlock()
        if let current, current.isRunning {
            current.terminate()
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                if current.isRunning { kill(current.processIdentifier, SIGKILL) }
            }
        }
    }
    private func checkCancelled() throws {
        lock.lock(); let value = stopped; lock.unlock()
        if value { throw CancellationError() }
    }
    func transcribe(_ audio: URL, in directory: URL) -> AsyncThrowingStream<WorkerEvent, Error> {
        lock.lock(); stopped = false; lock.unlock()
        return AsyncThrowingStream { continuation in
            DispatchQueue.global(qos: .userInitiated).async { [self] in
                do {
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    let engine = try prepare(directory: directory) { continuation.yield(.status($0)) }
                    try checkCancelled()
                    continuation.yield(.status("正在读取录音…"))
                    let wav = directory.appendingPathComponent("audio.wav")
                    defer { try? FileManager.default.removeItem(at: wav) }
                    _ = try run(URL(fileURLWithPath: "/usr/bin/afconvert"), ["-f", "WAVE", "-d", "LEI16@16000", "-c", "1", audio.path, wav.path], log: directory.appendingPathComponent("conversion.log")) { _ in }
                    continuation.yield(.status("正在加载豆包本地大模型…"))
                    let runner = try helper("recognize")
                    let profile = "(version 1)(allow default)(deny network*)"
                    _ = try run(URL(fileURLWithPath: "/usr/bin/sandbox-exec"), ["-p", profile, runner.path, engine.appendingPathComponent("runtime.bundle").path, engine.appendingPathComponent("plain.model").path, wav.path], log: directory.appendingPathComponent("engine.log")) { line in
                        switch EngineEvent.parse(line) {
                        case .progress(let seconds): continuation.yield(.progress(seconds))
                        case .segments(let segments): continuation.yield(.segments(segments))
                        case .ready, .interim, nil: break
                        }
                    }
                    try checkCancelled()
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { [weak self] reason in
                if case .cancelled = reason { self?.cancel() }
            }
        }
    }
    func helper(_ name: String) throws -> URL {
        guard let folder = Bundle.main.resourceURL else { throw AppFailure("应用资源缺失，请重新构建应用。") }
        let url = folder.appendingPathComponent("Engine/\(name)")
        guard url.exists else { throw AppFailure("找不到本地识别组件 \(name)。请使用打包后的听笺.app。") }
        return url
    }
    func prepare(directory: URL, status: (String) -> Void) throws -> URL {
        if isReady { return Self.cache }
        let discovery = ModelDiscovery.scan()
        guard discovery.canPrepare, let app = discovery.appURL, let model = discovery.selectedModel?.url else {
            throw AppFailure(discovery.summary + "。请打开设置查看自动检测结果；当前支持豆包输入法 1.1.2 和 pro 1.5 大模型。")
        }
        let setup = try helper("setup")
        try FileManager.default.createDirectory(at: Self.support, withIntermediateDirectories: true)
        let staging = Self.support.appendingPathComponent("Preparing-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: staging) }
        status("首次使用：正在准备本地引擎…")
        _ = try run(setup, [app.path, model.path, staging.path], log: directory.appendingPathComponent("setup.log")) { line in
            if line.hasPrefix("STATUS ") { status(String(line.dropFirst(7))) }
        }
        try checkCancelled()
        if Self.cache.exists { try FileManager.default.removeItem(at: Self.cache) }
        try FileManager.default.moveItem(at: staging, to: Self.cache)
        return Self.cache
    }
    @discardableResult
    private func run(_ executable: URL, _ arguments: [String], log: URL, onLine: (String) -> Void) throws -> Int32 {
        try checkCancelled()
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let diagnostic = try FileHandle(forWritingTo: log)
        defer { try? diagnostic.close() }
        let pipe = Pipe(); let child = Process()
        child.executableURL = executable; child.arguments = arguments
        child.standardOutput = pipe; child.standardError = diagnostic
        lock.lock()
        if stopped { lock.unlock(); throw CancellationError() }
        do { try child.run(); process = child; lock.unlock() }
        catch { lock.unlock(); throw error }
        defer { lock.lock(); process = nil; lock.unlock() }
        var buffer = Data()
        while true {
            let data = pipe.fileHandleForReading.availableData
            if data.isEmpty { break }
            buffer.append(data)
            while let newline = buffer.firstIndex(of: 10) {
                onLine(String(decoding: buffer[..<newline], as: UTF8.self))
                buffer.removeSubrange(...newline)
            }
        }
        if !buffer.isEmpty { onLine(String(decoding: buffer, as: UTF8.self)) }
        child.waitUntilExit()
        try checkCancelled()
        guard child.terminationStatus == 0 else {
            let details = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            let last = details.split(separator: "\n").suffix(5).joined(separator: "\n")
            throw AppFailure(executable.lastPathComponent == "afconvert" ? "无法读取这份录音，请确认文件完整且格式受系统支持。\n\(last)" : "本地引擎运行失败（\(child.terminationStatus)）。\n\(last)")
        }
        return child.terminationStatus
    }
}
extension URL { var exists: Bool { FileManager.default.fileExists(atPath: path) } }
