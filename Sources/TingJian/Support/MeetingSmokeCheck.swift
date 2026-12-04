import Foundation

@MainActor enum MeetingSmokeCheck {
    static var didRun = false
    static func runIfRequested(_ meeting: MeetingStore) async {
        let args=ProcessInfo.processInfo.arguments
        guard !didRun, let i=args.firstIndex(of:"--meeting-test"), args.count>i+2 else{return};didRun=true
        let input=URL(fileURLWithPath:args[i+1]),output=URL(fileURLWithPath:args[i+2],isDirectory:true)
        try? FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        meeting.start(replay:input);WindowCoordinator.shared.showCaptions(meeting)
        var sawInterim=false, sawFinalBeforeEnd=false
        while meeting.isBusy {
            if !meeting.interim.isEmpty { sawInterim=true }
            if !meeting.segments.isEmpty, meeting.state == .recording { sawFinalBeforeEnd=true }
            try? await Task.sleep(for:.milliseconds(100))
        }
        let result:[String:Any]=["state":meeting.state.rawValue,"error":meeting.error ?? "","sawInterim":sawInterim,"sawFinalBeforeEnd":sawFinalBeforeEnd,"segments":meeting.segments.count,"duration":meeting.elapsed,"directory":meeting.directory?.path ?? ""]
        if let data=try? JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]){try? data.write(to:output.appendingPathComponent("result.json"))}
    }
}
