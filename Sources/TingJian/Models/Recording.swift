import Foundation
import TranscriptCore

enum RecordingState: String, Codable { case waiting, running, completed, cancelled, failed
    var title: String {
        switch self { case .waiting: "等待转写"; case .running: "正在转写"; case .completed: "已完成"; case .cancelled: "已停止"; case .failed: "转写失败" }
    }
    var icon: String {
        switch self { case .waiting: "waveform"; case .running: "waveform.circle.fill"; case .completed: "checkmark.circle.fill"; case .cancelled: "pause.circle"; case .failed: "exclamationmark.circle" }
    }
}
struct Recording: Identifiable, Codable {
    var id = UUID()
    var source: URL
    var duration: Double = 0
    var state: RecordingState = .waiting
    var progress: Double = 0
    var processed: Double = 0
    var segments: [TranscriptSegment] = []
    var error: String?
    var createdAt = Date()
    var name: String { source.deletingPathExtension().lastPathComponent }
    var directory: URL { EngineService.support.appendingPathComponent("Recordings/\(id.uuidString)", isDirectory: true) }
    var plainFile: URL { directory.appendingPathComponent("\(name)-文字稿.txt") }
    var timedFile: URL { directory.appendingPathComponent("\(name)-带时间轴.txt") }
}
