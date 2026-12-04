import AVFoundation
import ScreenCaptureKit
import CoreMedia
import TranscriptCore

// All conversion, mixing and archive writes happen on one serial queue.
final class MeetingAudioCapture: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    enum Source: String, CaseIterable, Identifiable, Codable {
        case microphone, system, both
        var id: String { rawValue }
        var title: String { switch self { case .microphone: "麦克风"; case .system: "电脑声音"; case .both: "电脑声音 + 麦克风" } }
        var needsMic: Bool { self != .system }
        var needsSystem: Bool { self != .microphone }
    }
    private let queue = DispatchQueue(label: "tingjian.audio.capture", qos: .userInitiated)
    private var microphone: AVAudioEngine?
    private var screen: SCStream?
    private var timer: DispatchSourceTimer?
    private var microphoneSamples: [Float] = [], systemSamples: [Float] = []
    private let micConverter = PCMResampler(), systemConverter = PCMResampler()
    private var archive: PCMArchive?
    private var source: Source = .microphone
    private var frameCount: Int64 = 0
    private var active = false
    private var errorDelivered = false
    private var onPCM: ((Data, Double, Float) -> Void)?
    private var onFailure: ((Error) -> Void)?

    func start(source: Source, recording: URL, onPCM: @escaping (Data, Double, Float) -> Void, onFailure: @escaping (Error) -> Void) async throws {
        self.source = source; self.onPCM = onPCM; self.onFailure = onFailure
        if source.needsMic {
            let permission = await AVCaptureDevice.requestAccess(for: .audio)
            guard permission else { throw AppFailure("没有麦克风权限。请在系统设置 → 隐私与安全性 → 麦克风中允许听笺。") }
        }
        // ScreenCaptureKit may display the system's screen/system-audio consent prompt.
        if source.needsSystem {
            let content: SCShareableContent
            do { content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) }
            catch { throw AppFailure("未获得电脑声音采集权限。请在系统设置 → 隐私与安全性 → 屏幕与系统音频录制中允许听笺，然后重新打开应用。\n\(error.localizedDescription)") }
            guard let display = content.displays.first else { throw AppFailure("没有找到可获取电脑声音的显示器。") }
            let configuration = SCStreamConfiguration()
            configuration.width = 2; configuration.height = 2
            configuration.minimumFrameInterval = CMTime(value: 1, timescale: 1)
            configuration.capturesAudio = true; configuration.sampleRate = 16000; configuration.channelCount = 1
            configuration.excludesCurrentProcessAudio = true
            let stream = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: configuration, delegate: self)
            try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
            self.screen = stream
            do { try await stream.startCapture() }
            catch { self.screen = nil; throw AppFailure("无法获取电脑声音。请在系统设置 → 隐私与安全性中允许听笺录制屏幕与系统音频。\n\(error.localizedDescription)") }
        }
        do {
            archive = try PCMArchive(url: recording)
            active = true
            if source.needsMic {
                let engine = AVAudioEngine(); let node = engine.inputNode
                let format = node.outputFormat(forBus: 0)
                guard format.sampleRate > 0, format.channelCount > 0 else { throw AppFailure("麦克风不可用，请连接输入设备后重试。") }
                node.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
                    guard let copy = Self.copy(buffer) else { return }
                    self?.queue.async { [weak self] in
                        guard let self, active else { return }
                        do { microphoneSamples.append(contentsOf: try micConverter.convert(copy)) }
                        catch { fail(error) }
                    }
                }
                microphone = engine; engine.prepare(); try engine.start()
            }
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + .milliseconds(150), repeating: .milliseconds(100))
            timer.setEventHandler { [weak self] in self?.tick() }
            self.timer = timer; timer.resume()
        } catch { await stop(); throw error }
    }
    func stop() async {
        microphone?.inputNode.removeTap(onBus: 0); microphone?.stop(); microphone = nil
        if let stream = screen { try? await stream.stopCapture(); screen = nil }
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                timer?.cancel(); timer = nil
                if active {
                    // Flush audio already delivered by the devices before sealing the WAV header.
                    while (!microphoneSamples.isEmpty || !systemSamples.isEmpty) && !errorDelivered { tick() }
                }
                active = false
                do { try archive?.close() } catch { fail(error) }
                archive = nil
                continuation.resume()
            }
        }
    }
    private func tick() {
        guard active else { return }
        let n = 1600
        var values = [Int16](repeating: 0, count: n); var peak: Float = 0
        let micCount = min(n, microphoneSamples.count), sysCount = min(n, systemSamples.count)
        for i in 0..<n {
            let mic = i < micCount ? microphoneSamples[i] : 0
            let system = i < sysCount ? systemSamples[i] : 0
            let value = max(-1, min(1, mic + system))
            peak = max(peak, abs(value)); values[i] = Int16((value * 32767).rounded())
        }
        microphoneSamples.removeFirst(micCount); systemSamples.removeFirst(sysCount)
        let data = values.withUnsafeBytes { Data($0) }
        do { try archive?.append(data) } catch { fail(error); return }
        frameCount += Int64(n)
        onPCM?(data, Double(frameCount) / 16000, peak)
        if microphoneSamples.count > 16000 * 3 || systemSamples.count > 16000 * 3 { fail(AppFailure("音频采集积压，已停止会议以避免丢失声音。")) }
    }
    private func fail(_ error: Error) {
        guard !errorDelivered else { return }; errorDelivered = true; microphoneSamples.removeAll(); systemSamples.removeAll(); onFailure?(error)
    }
    func stream(_ stream: SCStream, didStopWithError error: Error) { queue.async { [self] in if active { fail(error) } } }
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, active, sampleBuffer.isValid,
              let description = sampleBuffer.formatDescription else { return }
        let format = AVAudioFormat(cmAudioFormatDescription: description)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(sampleBuffer.numSamples)) else { return }
        buffer.frameLength = buffer.frameCapacity
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(sampleBuffer, at: 0, frameCount: Int32(buffer.frameLength), into: buffer.mutableAudioBufferList)
        guard status == noErr else { fail(AppFailure("电脑声音解码失败（\(status)）")); return }
        do { systemSamples.append(contentsOf: try systemConverter.convert(buffer)) } catch { fail(error) }
    }
    private static func copy(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let result = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength) else { return nil }
        result.frameLength = buffer.frameLength
        let input = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: buffer.audioBufferList))
        let output = UnsafeMutableAudioBufferListPointer(result.mutableAudioBufferList)
        for i in 0..<input.count { if let src = input[i].mData, let dst = output[i].mData { memcpy(dst, src, Int(input[i].mDataByteSize)) } }
        return result
    }
}

private final class PCMResampler {
    private var converter: AVAudioConverter?
    private let output = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
    func convert(_ buffer: AVAudioPCMBuffer) throws -> [Float] {
        if converter?.inputFormat != buffer.format { converter = AVAudioConverter(from: buffer.format, to: output); converter?.primeMethod = .none }
        guard let converter, let result = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: AVAudioFrameCount(ceil(Double(buffer.frameLength) * 16000 / buffer.format.sampleRate)) + 128) else { throw AppFailure("音频采样率转换失败") }
        var fed = false; var error: NSError?
        let status = converter.convert(to: result, error: &error) { _, state in
            if fed { state.pointee = .noDataNow; return nil }
            fed = true; state.pointee = .haveData; return buffer
        }
        if let error { throw error }
        guard status != .error, let samples = result.floatChannelData?[0] else { throw AppFailure("无法转换音频样本") }
        return Array(UnsafeBufferPointer(start: samples, count: Int(result.frameLength)))
    }
}
