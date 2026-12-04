import SwiftUI
import TranscriptCore

struct SidebarView: View {
    @Bindable var store: TranscriptionStore
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                Image(systemName: "waveform").font(.title2.weight(.semibold)).foregroundStyle(.tint)
                    .frame(width: 40, height: 40).background(.tint.opacity(0.1), in: .rect(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text("听笺").font(.title2.weight(.semibold))
                    Text("把声音，留成文字").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }.padding(20)
            List(selection: $store.selection) {
                Section {
                    ForEach(store.recordings) { recording in
                        HStack(spacing: 10) {
                            Image(systemName: recording.state.icon)
                                .foregroundStyle(recording.state == .completed ? Color.green : Color.accentColor)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(recording.name).lineLimit(1)
                                Text(recording.state.title + (recording.duration > 0 ? " · " + TranscriptFormat.duration(recording.duration) : ""))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }.padding(.vertical, 5).tag(recording.id)
                    }
                } header: { Text("录音 \(store.recordings.count)") }
            }
            .listStyle(.sidebar)
            .overlay {
                if store.recordings.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "tray").font(.title).foregroundStyle(.tertiary)
                        Text("录音会保存在这里").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            HStack {
                Button("添加", systemImage: "plus") { store.chooseFiles() }.buttonStyle(.borderless)
                Spacer()
                Button("移除记录", systemImage: "minus") { store.removeSelected() }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
                    .disabled(store.selected == nil || store.selected?.id == store.activeID)
            }.padding(.horizontal, 20).padding(.vertical, 13)
            Divider()
            HStack(spacing: 8) {
                Circle().fill((store.engineReady || store.discovery.canPrepare) ? Color.green : Color.orange).frame(width: 6, height: 6)
                Text(store.engineTitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                SettingsLink { Image(systemName: "gearshape") }.buttonStyle(.borderless).help("引擎与存储设置")
            }.padding(16)
        }
        .navigationTitle("")
    }
}
