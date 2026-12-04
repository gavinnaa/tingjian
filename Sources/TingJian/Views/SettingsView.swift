import SwiftUI
import AppKit

struct SettingsView: View {
    let store: TranscriptionStore
    var body: some View {
        Form {
            Section {
                HStack {
                    Label(store.engineTitle, systemImage: (store.engineReady || store.discovery.canPrepare) ? "checkmark.circle.fill" : "magnifyingglass")
                        .foregroundStyle((store.engineReady || store.discovery.canPrepare) ? Color.green : Color.secondary)
                    Spacer()
                    Button("重新检测", systemImage: "arrow.clockwise") { Task { await store.detectModels() } }
                        .disabled(store.isDetecting)
                }
                LabeledContent("豆包输入法", value: store.discovery.appVersion)
                if let app = store.discovery.appURL {
                    Text(app.path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
                if store.discovery.models.isEmpty {
                    Text("尚未发现本地语音模型。请在豆包输入法设置中下载离线大模型，下载后点击重新检测。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(store.discovery.models) { model in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(model.name).font(.callout.weight(.medium))
                            Spacer()
                            Text(model.size).font(.caption).foregroundStyle(.secondary)
                        }
                        Text((model.isSelected ? "输入法当前选用 · " : "已下载 · ") + (model.isSupportedCandidate ? "支持准备（首次使用将完整校验）" : "此版本尚未适配"))
                            .font(.caption).foregroundStyle(model.isSupportedCandidate ? Color.green : Color.orange)
                        Text(model.url.path).font(.caption2).foregroundStyle(.secondary).textSelection(.enabled)
                    }.padding(.vertical, 5)
                }
            } header: { Text("自动检测本地模型") }
            Section {
                Text("已适配豆包输入法 1.1.2 和 acllm_pro_model_mac 1.5。首次使用会校验本机安装并准备约 1.7 GB 的缓存。现有缓存可在输入法更新后继续使用。")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("引擎兼容") }
            Section {
                Text("文字稿与时间轴 TXT 自动保存在本机，可在转写页导出。移除列表记录不会删除录音或已保存文件。")
                    .font(.callout)
                Button("打开本地存储位置", systemImage: "folder") {
                    try? FileManager.default.createDirectory(at: EngineService.support, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(EngineService.support)
                }
            } header: { Text("文字稿与存储") }
            Section {
                Text("识别进程禁止联网。音频与文字保留在本机。识别完成或停止后会删除临时音频；诊断日志可能包含转写内容。本工具独立开发，未获豆包官方背书。")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("隐私与说明") }
        }.formStyle(.grouped).frame(width: 620, height: 660)
    }
}
