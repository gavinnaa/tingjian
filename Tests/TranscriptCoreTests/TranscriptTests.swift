import XCTest
@testable import TranscriptCore

final class TranscriptTests: XCTestCase {
    func testFinalOnlyAndStableReplacement() throws {
        let interim = #"RESULT {"results":[{"is_interim":true,"start_time":0,"end_time":2,"text":"临时"}]}"#
        if case .interim(let value) = EngineEvent.parse(interim) { XCTAssertEqual(value.text, "临时") } else { XCTFail("Missing live caption") }
        let final = #"FINAL {"results":[{"is_interim":false,"start_time":2.25,"end_time":6.5,"text":" 中文和 embedding。 "}]}"#
        guard case .segments(let values) = EngineEvent.parse(final) else { return XCTFail("Missing final result") }
        var accumulator = TranscriptAccumulator(); accumulator.append(values); accumulator.append(values)
        XCTAssertEqual(accumulator.segments.count, 1)
        XCTAssertEqual(TranscriptFormat.plain(accumulator.segments), "中文和 embedding。\n")
        XCTAssertEqual(TranscriptFormat.timed(accumulator.segments), "[00:00:02.250 → 00:00:06.500]\n中文和 embedding。\n")
    }
    func testTimestampRoundingAndMalformedResults() {
        XCTAssertEqual(TranscriptFormat.timestamp(3599.9999), "01:00:00.000")
        XCTAssertEqual(TranscriptFormat.timestamp(-1), "00:00:00.000")
        XCTAssertNil(EngineEvent.parse("RESULT broken"))
        XCTAssertNil(EngineEvent.parse("PROGRESS nan"))
        let bad = #"RESULT {"results":[{"is_interim":false,"start_time":5,"end_time":1,"text":"bad"}]}"#
        XCTAssertNil(EngineEvent.parse(bad))
    }
}
