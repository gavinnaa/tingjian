import SwiftUI

struct LauncherView: View {
    let store: TranscriptionStore
    @Bindable var meeting: MeetingStore
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "waveform").font(.title2).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 3) {
                    Text("听笺").font(.title2.weight(.semibold))
                    Text("轻一点，听清每一句").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                SettingsLink { Image(systemName: "gearshape") }.buttonStyle(.plain).help("本地模型设置")
            }.padding(.bottom, 7)
            feature("录音转文字", detail: "拖入录音，导出纯文字 TXT", icon: "text.alignleft") { launch(timeline: false) }
            feature("录音转时间轴", detail: "保留每段起止时间，便于回看", icon: "text.badge.checkmark") { launch(timeline: true) }
            feature("会议实时字幕", detail: "小悬浮窗 · 同步保存录音和文字", icon: "captions.bubble") {
                openWindow(id: "meeting"); WindowCoordinator.shared.launcher?.orderOut(nil)
            }
            HStack {
                Circle().fill((store.engineReady || store.discovery.canPrepare) ? .green : .orange).frame(width: 5,height: 5)
                Text(store.engineTitle).lineLimit(1)
                Spacer(minLength: 0)
                Button("记录", systemImage: "clock.arrow.circlepath") { openWindow(id: "workspace") }.buttonStyle(.plain)
            }.font(.caption).foregroundStyle(.secondary).padding(.top, 6)
        }.padding(24).frame(width: 390,height: 420)
            .background(LauncherWindowAccess())
            .onOpenURL { store.add([$0]); launch(timeline: false) }
            .dropDestination(for: URL.self) { urls, _ in store.add(urls); launch(timeline: false); return !urls.isEmpty }
    }
    private func launch(timeline: Bool) {
        store.showTimeline = timeline; openWindow(id: "workspace"); WindowCoordinator.shared.launcher?.orderOut(nil)
    }
    private func feature(_ title: String, detail: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 13) {
                Image(systemName: icon).font(.title3).foregroundStyle(.tint).frame(width: 32)
                VStack(alignment: .leading, spacing: 5) { Text(title).font(.headline); Text(detail).font(.caption).foregroundStyle(.secondary) }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.medium)).foregroundStyle(.tertiary)
            }.padding(15).frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 13)).contentShape(.rect)
        }.buttonStyle(.plain)
    }
}
