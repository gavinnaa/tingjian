import SwiftUI
import TranscriptCore

struct RecordingDetailView: View {
    @Bindable var store: TranscriptionStore
    let recording: Recording
    private var text: String { store.showTimeline ? TranscriptFormat.timed(recording.segments) : TranscriptFormat.plain(recording.segments) }
    private var canStart: Bool { !store.isRunning && (store.waitingCount > 0 || [.cancelled, .failed].contains(recording.state)) }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if recording.state == .running { progressPanel }
            if let error = recording.error {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                    Text(error).font(.callout).textSelection(.enabled)
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.orange.opacity(0.08), in: .rect(cornerRadius: 12))
                    .padding(.horizontal, 28).padding(.bottom, 18)
            }
            Divider()
            previewToolbar
            if recording.segments.isEmpty {
                VStack(spacing: 15) {
                    Image(systemName: recording.state == .running ? "waveform" : "text.alignleft").font(.system(size: 36, weight: .light)).foregroundStyle(.tertiary)
                    Text(recording.state == .running ? "正在聆听，文字很快出现" : "录音已准备好")
                        .font(.title3.weight(.medium))
                    Text(recording.state == .running ? "完成识别的段落会实时显示在这里" : "点击开始转写，生成文字稿与时间轴")
                        .foregroundStyle(.secondary).font(.callout)
                    if recording.state != .running {
                        Button("开始转写", systemImage: "play.fill") { store.start() }.buttonStyle(.borderedProminent).controlSize(.large).disabled(!canStart)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 21) {
                        ForEach(recording.segments) { segment in
                            VStack(alignment: .leading, spacing: 7) {
                                if store.showTimeline {
                                    Text(TranscriptFormat.timestamp(segment.start) + " → " + TranscriptFormat.timestamp(segment.end))
                                        .font(.system(.caption, design: .monospaced)).foregroundStyle(.tint)
                                }
                                Text(segment.text).font(.system(size: 15)).lineSpacing(7).frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }.textSelection(.enabled).padding(28)
                }
            }
            Divider()
            HStack {
                Text(recording.segments.isEmpty ? "转写结果自动保存在本机" : "\(recording.segments.count) 段 · \(recording.segments.reduce(0) { $0 + $1.text.count }) 字")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("在访达中显示", systemImage: "folder") { store.reveal() }.disabled(recording.segments.isEmpty)
                Button("导出两份 TXT", systemImage: "square.and.arrow.up") { store.exportBoth() }
                    .buttonStyle(.borderedProminent).disabled(recording.segments.isEmpty)
            }.padding(.horizontal, 24).padding(.vertical, 14)
        }
    }
    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: "waveform").font(.title2).foregroundStyle(.tint)
                .frame(width: 48, height: 48).background(.tint.opacity(0.08), in: .rect(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 8) {
                Text(recording.name).font(.title2.weight(.semibold)).lineLimit(2)
                HStack(spacing: 12) {
                    Text(recording.source.pathExtension.uppercased())
                    Text(TranscriptFormat.duration(recording.duration))
                    Label(recording.state.title, systemImage: recording.state.icon)
                        .foregroundStyle(recording.state == .completed ? Color.green : Color.secondary)
                }.font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if store.isRunning {
                Button("停止", systemImage: "stop.fill") { store.stop() }.controlSize(.large)
            } else if canStart {
                Button(store.waitingCount > 1 ? "转写队列（\(store.waitingCount)）" : (recording.state == .waiting ? "开始转写" : "重新转写"), systemImage: "play.fill") { store.start() }
                    .buttonStyle(.borderedProminent).controlSize(.large)
            }
        }.padding(28)
    }
    private var progressPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(store.status).font(.callout.weight(.medium))
                Spacer()
                Text("\(Int(recording.progress * 100))%")
                    .font(.system(.callout, design: .monospaced)).foregroundStyle(.secondary)
            }
            ProgressView(value: recording.progress).tint(.accentColor)
            HStack {
                Text("已处理 \(TranscriptFormat.duration(recording.processed)) / \(TranscriptFormat.duration(recording.duration))")
                Spacer()
                Text("你可以继续添加录音")
            }.font(.caption).foregroundStyle(.secondary)
        }.padding(17).background(.tint.opacity(0.05), in: .rect(cornerRadius: 14))
            .padding(.horizontal, 28).padding(.bottom, 22)
    }
    private var previewToolbar: some View {
        HStack {
            Picker("预览格式", selection: $store.showTimeline) {
                Text("文字稿").tag(false)
                Text("时间轴").tag(true)
            }.pickerStyle(.segmented).frame(width: 210)
            Spacer()
            Button("复制", systemImage: "doc.on.doc") { store.copyText() }.disabled(recording.segments.isEmpty)
            Menu {
                Button("文字稿 TXT…") { store.export(timeline: false) }
                Button("带时间轴 TXT…") { store.export(timeline: true) }
            } label: { Label("另存为", systemImage: "arrow.down.doc") }.disabled(recording.segments.isEmpty)
        }.padding(.horizontal, 24).padding(.vertical, 14)
    }
}
