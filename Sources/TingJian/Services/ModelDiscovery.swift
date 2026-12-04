import Foundation
import CryptoKit

struct LocalModel: Identifiable, Sendable {
    let url: URL
    let name: String
    let bytes: Int64
    let isSelected: Bool
    var id: String { url.path }
    var size: String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
    var isSupportedCandidate: Bool { name == "acllm_pro_model_mac" && bytes == 1_487_023_817 }
}
struct ModelDiscovery: Sendable {
    var appURL: URL?
    var appVersion = "未安装"
    var appSupported = false
    var models: [LocalModel] = []
    var selectedModel: LocalModel? {
        models.first { $0.isSupportedCandidate && $0.isSelected } ?? models.first { $0.isSupportedCandidate }
    }
    var canPrepare: Bool { appSupported && selectedModel != nil }
    var summary: String {
        if canPrepare { return "已找到兼容的豆包离线大模型" }
        if appURL == nil { return "未找到豆包输入法" }
        if !appSupported { return "豆包 \(appVersion) 需要版本适配" }
        return models.isEmpty ? "请先下载豆包离线大模型" : "已发现模型，但版本尚未适配"
    }
    static func scan() -> ModelDiscovery {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        var result = ModelDiscovery()
        let appLocations = [
            URL(fileURLWithPath: "/Library/Input Methods/DoubaoIme.app"),
            home.appendingPathComponent("Library/Input Methods/DoubaoIme.app"),
            URL(fileURLWithPath: "/Applications/DoubaoIme.app"),
            home.appendingPathComponent("Applications/DoubaoIme.app")
        ]
        if let app = appLocations.first(where: { $0.appendingPathComponent("Contents/MacOS/DoubaoIme").exists }) {
            result.appURL = app
            if let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
               let version = info["CFBundleShortVersionString"] as? String { result.appVersion = version }
            if let binary = try? Data(contentsOf: app.appendingPathComponent("Contents/MacOS/DoubaoIme"), options: .mappedIfSafe) {
                let digest = SHA256.hash(data: binary).map { String(format: "%02x", $0) }.joined()
                result.appSupported = digest == "1debadcc0d34b97363d92f52a1389ddef170c72d75c501d256057f821a334a78"
            }
        }
        let base = home.appendingPathComponent("Library/Application Support/DoubaoIme", isDirectory: true)
        var found: [String: (URL, String, Bool)] = [:]
        var selectedName: String?
        var activePaths: Set<String> = []
        if let data = try? Data(contentsOf: base.appendingPathComponent("ASRContext/offline_model_active_layout.json")),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            selectedName = json["selectedMainModelName"] as? String
            if let paths = json["mainModelPaths"] as? [String: String] {
                for (name, relative) in paths {
                    let url = base.appendingPathComponent(relative).standardizedFileURL
                    guard url.path.hasPrefix(base.path + "/"), url.exists else { continue }
                    activePaths.insert(url.path)
                    found[url.path] = (url, name, name == selectedName)
                }
            }
        }
        // Scan versioned directories as well, including downloaded models not selected in the input method.
        let versions = base.appendingPathComponent("ASRModel/versions", isDirectory: true)
        if let enumerator = fm.enumerator(at: versions, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) {
            for case let url as URL in enumerator where url.lastPathComponent == "asr_model.model" {
                guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                if found[url.path] != nil { continue }
                let components = url.pathComponents
                let inferred = components.first(where: { $0.hasPrefix("acllm_") }) ?? "未知离线模型"
                found[url.path] = (url, inferred, activePaths.contains(url.path) && inferred == selectedName)
            }
        }
        result.models = found.values.compactMap { url, name, selected in
            guard let bytes = (try? fm.attributesOfItem(atPath: url.path)[.size]) as? NSNumber else { return nil }
            return LocalModel(url: url, name: name, bytes: bytes.int64Value, isSelected: selected)
        }.sorted { lhs, rhs in
            if lhs.isSelected != rhs.isSelected { return lhs.isSelected }
            return lhs.url.path < rhs.url.path
        }
        return result
    }
}
