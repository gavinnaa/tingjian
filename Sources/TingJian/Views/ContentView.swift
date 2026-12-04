import SwiftUI

struct ContentView: View {
    @Bindable var store: TranscriptionStore
    @State private var isTargeted = false
    var body: some View {
        NavigationSplitView {
            SidebarView(store: store)
                .navigationSplitViewColumnWidth(min: 230, ideal: 260, max: 320)
        } detail: {
            VStack(spacing: 0) {
                if let recording = store.selected { RecordingDetailView(store: store, recording: recording) }
                else { DropZoneView(action: store.chooseFiles) }
                StatusBarView(store: store)
            }
            .overlay {
                if isTargeted {
                    RoundedRectangle(cornerRadius: 18).fill(.tint.opacity(0.08))
                        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.tint, style: StrokeStyle(lineWidth: 2, dash: [8])) }
                        .overlay { Label("松开以添加录音", systemImage: "arrow.down.doc.fill").font(.title2).padding(28).background(.regularMaterial, in: .rect(cornerRadius: 20)) }
                        .padding(12).allowsHitTesting(false)
                }
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            store.add(urls); return !urls.isEmpty
        } isTargeted: { isTargeted = $0 }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("添加录音", systemImage: "plus") { store.chooseFiles() }.help("添加本地录音（⌘O）")
            }
        }
        .alert("听笺", isPresented: $store.showingMessage) {
            Button("好", role: .cancel) { }
        } message: { Text(store.message ?? "") }
    }
}

struct StatusBarView: View {
    let store: TranscriptionStore
    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 7) {
                Image(systemName: "lock.shield").foregroundStyle(.secondary)
                Text(store.isRunning ? store.status : "本地处理 · 录音不会上传")
                    .lineLimit(1)
                Spacer()
                Text("豆包端侧大模型").foregroundStyle(.secondary)
            }
            .font(.caption).padding(.horizontal, 22).frame(height: 34)
        }
    }
}
