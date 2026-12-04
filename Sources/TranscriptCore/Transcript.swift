import Foundation

public struct TranscriptSegment: Codable, Identifiable, Equatable, Sendable {
    public var start: Double
    public var end: Double
    public var text: String
    public var id: String { "\(start)-\(end)" }
    public init(start: Double, end: Double, text: String) {
        self.start = start; self.end = end; self.text = text
    }
}

public enum TranscriptFormat {
    public static func timestamp(_ seconds: Double) -> String {
        let ms = Int((max(0, seconds) * 1000).rounded())
        return String(format: "%02d:%02d:%02d.%03d", ms / 3_600_000, (ms / 60_000) % 60, (ms / 1000) % 60, ms % 1000)
    }
    public static func duration(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "—" }
        let s = Int(seconds)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
    public static func plain(_ segments: [TranscriptSegment]) -> String {
        segments.map(\.text).joined(separator: "\n\n") + (segments.isEmpty ? "" : "\n")
    }
    public static func timed(_ segments: [TranscriptSegment]) -> String {
        segments.map { "[\(timestamp($0.start)) → \(timestamp($0.end))]\n\($0.text)" }.joined(separator: "\n\n") + (segments.isEmpty ? "" : "\n")
    }
}

public enum EngineEvent: Sendable {
    case ready
    case interim(TranscriptSegment)
    case progress(Double)
    case segments([TranscriptSegment])
    public static func parse(_ line: String) -> EngineEvent? {
        if line == "READY" { return .ready }
        if line.hasPrefix("PROGRESS "), let seconds = Double(line.dropFirst(9)), seconds.isFinite, seconds >= 0 { return .progress(seconds) }
        guard line.hasPrefix("RESULT ") || line.hasPrefix("FINAL "), let space = line.firstIndex(of: " "),
              let data = String(line[line.index(after: space)...]).data(using: .utf8),
              let envelope = try? JSONDecoder().decode(Envelope.self, from: data) else { return nil }
        if !envelope.results.contains(where: { !$0.is_interim }), let partial = envelope.results.last(where: { $0.is_interim }),
           partial.start_time.isFinite, partial.end_time.isFinite, partial.start_time >= 0, partial.end_time >= partial.start_time,
           !partial.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .interim(.init(start: partial.start_time, end: partial.end_time, text: partial.text))
        }
        let segments = envelope.results.compactMap { result -> TranscriptSegment? in
            let text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !result.is_interim, result.start_time.isFinite, result.end_time.isFinite,
                  result.start_time >= 0, result.end_time >= result.start_time, !text.isEmpty else { return nil }
            return .init(start: result.start_time, end: result.end_time, text: text)
        }
        return segments.isEmpty ? nil : .segments(segments)
    }
    private struct Envelope: Decodable { let results: [Result] }
    private struct Result: Decodable {
        let is_interim: Bool; let start_time: Double; let end_time: Double; let text: String
    }
}

public struct TranscriptAccumulator: Sendable {
    private var records: [String: TranscriptSegment] = [:]
    public init() {}
    public mutating func append(_ segments: [TranscriptSegment]) { for s in segments { records[s.id] = s } }
    public var segments: [TranscriptSegment] { records.values.sorted { ($0.start, $0.end) < ($1.start, $1.end) } }
}
