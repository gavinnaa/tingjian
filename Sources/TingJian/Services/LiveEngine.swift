import Foundation
import TranscriptCore
import Darwin

/// One engine process per meeting, fed continuously with mono 16 kHz PCM16.
final class LiveEngine: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var input: FileHandle?
    private var accepting = false
    private var cancelled = false
    private var preparer: EngineService?
    private let writerQueue = DispatchQueue(label: "tingjian.engine.input")
    private var pendingBytes = 0
    private var failedWrite = false

    func start(in directory: URL) -> AsyncThrowingStream<EngineEvent, Error> {
        AsyncThrowingStream { continuation in
            DispatchQueue.global(qos: .userInitiated).async { [self] in
                do {
                    let preparation = EngineService()
                    lock.lock(); preparer = preparation; let wasCancelled = cancelled; lock.unlock()
                    if wasCancelled { throw CancellationError() }
                    let engine = try preparation.prepare(directory: directory) { _ in }
                    let runner = try preparation.helper("recognize")
                    let pipe = Pipe(), output = Pipe(), child = Process()
                    let log = directory.appendingPathComponent("live-engine.log")
                    FileManager.default.createFile(atPath: log.path, contents: nil)
                    let diagnostic = try FileHandle(forWritingTo: log)
                    defer { try? diagnostic.close() }
                    child.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
                    child.arguments = ["-p", "(version 1)(allow default)(deny network*)", runner.path, engine.appendingPathComponent("runtime.bundle").path, engine.appendingPathComponent("plain.model").path, "--stdin"]
                    child.standardInput = pipe; child.standardOutput = output; child.standardError = diagnostic
                    lock.lock()
                    if cancelled { lock.unlock(); throw CancellationError() }
                    do { try child.run(); process = child; input = pipe.fileHandleForWriting; accepting = true; lock.unlock() }
                    catch { lock.unlock(); throw error }
                    defer { lock.lock(); process = nil; input = nil; accepting = false; lock.unlock() }
                    var buffer = Data()
                    while true {
                        let bytes = output.fileHandleForReading.availableData
                        if bytes.isEmpty { break }
                        buffer.append(bytes)
                        while let end = buffer.firstIndex(of: 10) {
                            let line = String(decoding: buffer[..<end], as: UTF8.self); buffer.removeSubrange(...end)
                            if let event = EngineEvent.parse(line) { continuation.yield(event) }
                        }
                    }
                    if let event = EngineEvent.parse(String(decoding: buffer, as: UTF8.self)) { continuation.yield(event) }
                    child.waitUntilExit()
                    lock.lock(); let stopped = cancelled; let writeFailed = failedWrite; lock.unlock()
                    if stopped { throw CancellationError() }
                    guard child.terminationStatus == 0, !writeFailed else { throw AppFailure("实时识别引擎停止（\(child.terminationStatus)）。录音仍已保留，可稍后重新转写。") }
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { [weak self] why in if case .cancelled = why { self?.cancel() } }
        }
    }
    /// Never blocks the audio callback. Bound pending data; fail visibly rather than dropping samples.
    func send(_ data: Data) -> Bool {
        lock.lock()
        guard accepting, !failedWrite, pendingBytes + data.count < 16_000 * 2 * 60 else { lock.unlock(); return false }
        pendingBytes += data.count; lock.unlock()
        writerQueue.async { [self] in
            lock.lock(); let handle = input; lock.unlock()
            do { try handle?.write(contentsOf: data) }
            catch { lock.lock(); failedWrite = true; lock.unlock(); cancelProcess() }
            lock.lock(); pendingBytes -= data.count; lock.unlock()
        }
        return true
    }
    func finish() {
        lock.lock(); accepting = false; lock.unlock()
        writerQueue.async { [self] in
            lock.lock(); let handle = input; input = nil; lock.unlock()
            try? handle?.close()
        }
    }
    func cancel() {
        lock.lock(); cancelled = true; accepting = false; let prep = preparer; lock.unlock()
        prep?.cancel(); cancelProcess()
    }
    private func cancelProcess() {
        lock.lock(); let child = process; lock.unlock()
        guard let child, child.isRunning else { return }
        child.terminate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) { if child.isRunning { kill(child.processIdentifier, SIGKILL) } }
    }
}
