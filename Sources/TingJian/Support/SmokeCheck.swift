import Foundation
import AppKit
import TranscriptCore

@MainActor enum SmokeCheck {
    static var didRun = false
    static func runIfRequested(_ store: TranscriptionStore) async {
        let args = ProcessInfo.processInfo.arguments
        guard !didRun, let i = args.firstIndex(of: "--smoke-test"), args.count > i + 2 else { return }
        didRun = true
        let source = URL(fileURLWithPath: args[i+1]); let output = URL(fileURLWithPath: args[i+2], isDirectory: true)
        store.add([source]); store.start()
        while store.workIsPending { try? await Task.sleep(for: .milliseconds(200)) }
        do {
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            guard let item = store.selected, item.state == .completed else { throw AppFailure(store.selected?.error ?? "转写没有完成") }
            try TranscriptFormat.plain(item.segments).write(to: output.appendingPathComponent("文字稿.txt"), atomically: true, encoding: .utf8)
            try TranscriptFormat.timed(item.segments).write(to: output.appendingPathComponent("带时间轴.txt"), atomically: true, encoding: .utf8)
            try JSONEncoder().encode(item.segments).write(to: output.appendingPathComponent("segments.json"))
            try "PASS\n".write(to: output.appendingPathComponent("result.txt"), atomically: true, encoding: .utf8)
        } catch {
            try? error.localizedDescription.write(to: output.appendingPathComponent("result.txt"), atomically: true, encoding: .utf8)
        }
    }
}
extension TranscriptionStore { var workIsPending: Bool { isRunning || waitingCount > 0 } }
