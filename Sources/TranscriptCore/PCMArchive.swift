import Foundation

/// PCM16 mono 16 kHz WAV. Updates sizes on every append so interruption retains a readable recording.
public final class PCMArchive {
    private let handle: FileHandle
    private var byteCount: UInt32 = 0
    private var closed = false
    public init(url: URL) throws {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        handle = try FileHandle(forWritingTo: url)
        var header = Data("RIFF".utf8)
        func u32(_ n: UInt32) { var v = n.littleEndian; withUnsafeBytes(of: &v) { header.append(contentsOf: $0) } }
        func u16(_ n: UInt16) { var v = n.littleEndian; withUnsafeBytes(of: &v) { header.append(contentsOf: $0) } }
        u32(36); header.append(Data("WAVEfmt ".utf8)); u32(16); u16(1); u16(1); u32(16000); u32(32000); u16(2); u16(16)
        header.append(Data("data".utf8)); u32(0); try handle.write(contentsOf: header)
    }
    public func append(_ data: Data) throws {
        guard !closed, data.count % 2 == 0, UInt64(byteCount) + UInt64(data.count) < UInt64(UInt32.max) - 36 else { throw CocoaError(.fileWriteOutOfSpace) }
        try handle.seekToEnd(); try handle.write(contentsOf: data); byteCount += UInt32(data.count)
        var riff = (byteCount + 36).littleEndian, payload = byteCount.littleEndian
        try handle.seek(toOffset: 4); try withUnsafeBytes(of: &riff) { try handle.write(contentsOf: Data($0)) }
        try handle.seek(toOffset: 40); try withUnsafeBytes(of: &payload) { try handle.write(contentsOf: Data($0)) }
    }
    public func close() throws { guard !closed else { return }; closed = true; try handle.synchronize(); try handle.close() }
    deinit { try? close() }
}
