import XCTest
@testable import TranscriptCore

final class LiveMeetingTests: XCTestCase {
    func testStreamingRevisionsAndFinalArchive() {
        if case .ready = EngineEvent.parse("READY") {} else { XCTFail("Missing readiness") }
        let first = #"RESULT {"results":[{"is_interim":true,"start_time":0,"end_time":1,"text":"会"}]}"#
        let revision = #"RESULT {"results":[{"is_interim":true,"start_time":0,"end_time":2,"text":"会议开始"}]}"#
        for (line,text) in [(first,"会"),(revision,"会议开始")] {
            guard case .interim(let partial) = EngineEvent.parse(line) else { return XCTFail("Missing interim") }
            XCTAssertEqual(partial.text,text)
        }
        let final = #"RESULT {"results":[{"is_interim":false,"start_time":0,"end_time":2.1,"text":"会议开始。"}]}"#
        guard case .segments(let values)=EngineEvent.parse(final) else{return XCTFail("Missing final")}
        var accumulator=TranscriptAccumulator();accumulator.append(values);accumulator.append(values)
        XCTAssertEqual(accumulator.segments.count,1)
        XCTAssertEqual(TranscriptFormat.plain(accumulator.segments),"会议开始。\n")
    }
    func testFinalWinsWhenEnvelopeAlsoContainsInterim() {
        let line = #"RESULT {"results":[{"is_interim":false,"start_time":0,"end_time":1,"text":"已确认"},{"is_interim":true,"start_time":1,"end_time":2,"text":"临时"}]}"#
        guard case .segments(let values) = EngineEvent.parse(line) else { return XCTFail("Final must not be lost") }
        XCTAssertEqual(values.first?.text, "已确认")
    }
    func testRecordingHeaderRemainsReadableBeforeClose() throws {
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".wav")
        defer{try? FileManager.default.removeItem(at:url)}
        let archive=try PCMArchive(url:url)
        try archive.append(Data(repeating:0,count:3200))
        try archive.append(Data(repeating:1,count:1600))
        let data=try Data(contentsOf:url)
        XCTAssertEqual(String(decoding:data[0..<4],as:UTF8.self),"RIFF")
        XCTAssertEqual(String(decoding:data[8..<12],as:UTF8.self),"WAVE")
        func u32(_ offset:Int)->UInt32{data[offset..<offset+4].enumerated().reduce(0){$0|UInt32($1.element)<<($1.offset*8)}}
        XCTAssertEqual(u32(4),4836);XCTAssertEqual(u32(40),4800);XCTAssertEqual(data.count,4844)
        try archive.close();try archive.close()
    }
}
