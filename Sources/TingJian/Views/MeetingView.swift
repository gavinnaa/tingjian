import SwiftUI
import AppKit
import TranscriptCore

struct MeetingView: View {
    @Bindable var meeting: MeetingStore
    let store: TranscriptionStore
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Image(systemName: "captions.bubble").font(.title2).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 4) {
                    Text("会议实时字幕").font(.title2.weight(.semibold))
                    Text("听的同时，留下录音和文字").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            if !meeting.isBusy {
                VStack(alignment: .leading, spacing: 12) {
                    Text("会议音源").font(.headline)
                    Picker("会议音源", selection: $meeting.source) {
                        ForEach(MeetingAudioCapture.Source.allCases) { Text($0.title).tag($0) }
                    }.labelsHidden()
                    Text(meeting.source == .microphone ? "适用于线下会议，使用系统默认麦克风。" : "适用于线上会议；电脑声音通过系统音频权限采集，不保存屏幕画面。")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(16).frame(maxWidth: .infinity,alignment: .leading).background(.quaternary.opacity(0.4),in: .rect(cornerRadius: 13))
            }
            if let error = meeting.error {
                VStack(alignment: .leading, spacing: 8) {
                    Text(error).font(.callout).foregroundStyle(.orange).textSelection(.enabled).lineLimit(4)
                    Button("打开系统隐私设置", systemImage: "gearshape") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security") { NSWorkspace.shared.open(url) }
                    }.font(.caption)
                }
            }
            if meeting.state == .completed || meeting.state == .failed {
                Label(meeting.status, systemImage: "folder.badge.checkmark").font(.callout)
                Text(meeting.elapsed > 0 ? "已保存 \(TranscriptFormat.duration(meeting.elapsed)) 录音、文字稿和时间轴 TXT。" : "没有采集到录音，可检查权限后重试。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("开始后只保留一个可拖动的小悬浮窗。字幕会随语音更新，句尾会修订；结束后自动保存完整录音和两种 TXT。")
                    .font(.callout).foregroundStyle(.secondary).lineSpacing(4)
            }
            Spacer(minLength: 0)
            HStack {
                Button("会议记录", systemImage: "folder") { meeting.revealHistory() }
                Spacer()
                if meeting.isBusy {
                    Button("显示悬浮字幕") { WindowCoordinator.shared.showCaptions(meeting) }
                    Button("结束会议") { meeting.stop() }.disabled(meeting.state == .finishing)
                } else {
                    if meeting.canReveal { Button("查看文件") { meeting.reveal() } }
                    Button("开始会议", systemImage: "record.circle") {
                        meeting.start(); WindowCoordinator.shared.showCaptions(meeting)
                    }.buttonStyle(.borderedProminent).disabled(store.isRunning)
                }
            }
            if store.isRunning { Text("录音转写结束后即可开始实时会议。").font(.caption).foregroundStyle(.secondary) }
        }.padding(24).frame(width: 460, height: 390)
    }
}

struct CaptionPanelView: View {
    @Bindable var meeting: MeetingStore
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle().fill(meeting.state == .recording ? Color.red : Color.accentColor).frame(width: 6,height: 6)
                Text(meeting.isBusy ? (meeting.state == .recording ? "会议录音中" : meeting.status) : (meeting.state == .failed ? "会议未完整完成" : "会议已保存"))
                    .font(.caption.weight(.medium)).lineLimit(1)
                Text(TranscriptFormat.duration(meeting.elapsed)).font(.system(.caption,design: .monospaced)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button { meeting.compact.toggle(); WindowCoordinator.shared.setCompact(meeting.compact) } label: {
                    Image(systemName: meeting.compact ? "chevron.down" : "minus")
                }.help(meeting.compact ? "展开字幕" : "收起字幕")
                if meeting.isBusy {
                    Button { meeting.stop() } label: { Image(systemName: "stop.fill") }.help("结束并保存会议").disabled(meeting.state == .finishing)
                } else {
                    Button { meeting.reveal() } label: { Image(systemName: "folder") }.help("打开会议文件")
                    Button { WindowCoordinator.shared.hideCaptions(); WindowCoordinator.shared.showLauncher() } label: { Image(systemName: "xmark") }.help("关闭字幕窗")
                }
            }.buttonStyle(.plain)
            if !meeting.compact {
                Text(meeting.isBusy ? (meeting.state == .preparing ? "正在准备，音源尚未开始录制…" : meeting.caption) : (meeting.error ?? meeting.caption))
                    .font(.system(size: 15,weight: .medium)).lineSpacing(4).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 0)
                HStack(spacing: 7) {
                    Image(systemName: "waveform").foregroundStyle(meeting.level > 0.02 ? Color.accentColor : Color.secondary)
                    Text(meeting.isBusy ? "\(meeting.source.title) · 本地保存" : "录音 + 文字稿 + 时间轴 TXT")
                    Spacer()
                    if !meeting.isBusy { Button("导出") { meeting.export() }.buttonStyle(.plain) }
                }.font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }.padding(.horizontal, 16).padding(.vertical, 13)
            .frame(width: 440, height: meeting.compact ? 48 : 156)
            .background(.regularMaterial,in: .rect(cornerRadius: 15))
            .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(.primary.opacity(0.1)) }
    }
}
