import SwiftUI

struct DropZoneView: View {
    let action: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 30)
            Image(systemName: "waveform.badge.mic")
                .font(.system(size: 56, weight: .light)).foregroundStyle(.tint)
                .frame(width: 112, height: 112)
                .background(.tint.opacity(0.07), in: .rect(cornerRadius: 30))
            Text("让每一句，都有迹可循").font(.system(size: 29, weight: .semibold)).padding(.top, 27)
            Text("拖入一份录音，交给本地大模型。")
                .font(.title3).foregroundStyle(.secondary).padding(.top, 10)
            Button(action: action) {
                VStack(spacing: 15) {
                    Image(systemName: "arrow.down.doc").font(.system(size: 29, weight: .light)).foregroundStyle(.tint)
                    Text("拖放录音到此处").font(.headline)
                    Text("或点击选择文件").font(.subheadline).foregroundStyle(.secondary)
                    Text("M4A · MP3 · WAV · AAC · FLAC").font(.caption).foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 33)
                .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 19))
                .overlay { RoundedRectangle(cornerRadius: 19).strokeBorder(.secondary.opacity(0.28), style: StrokeStyle(lineWidth: 1.4, dash: [6, 5])) }
                .contentShape(.rect)
            }
            .buttonStyle(.plain).frame(maxWidth: 490).padding(.top, 32)
            HStack(spacing: 28) {
                Label("完全本地", systemImage: "lock.shield")
                Label("时间轴 TXT", systemImage: "clock")
                Label("支持长录音", systemImage: "waveform")
            }.font(.caption).foregroundStyle(.secondary).padding(.top, 25)
            Spacer(minLength: 40)
            Text("首次转写会自动准备已安装的豆包离线大模型")
                .font(.caption).foregroundStyle(.tertiary).padding(.bottom, 24)
        }.padding(.horizontal, 32).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
