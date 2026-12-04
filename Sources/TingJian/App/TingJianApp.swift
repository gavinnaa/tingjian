import SwiftUI
import AppKit

@main
struct TingJianApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var store = TranscriptionStore()
    var body: some Scene {
        WindowGroup("听笺", id: "main") {
            ContentView(store: store)
                .tint(Color(red: 0.08, green: 0.49, blue: 0.52))
                .frame(minWidth: 900, minHeight: 620)
                .onOpenURL { store.add([$0]) }
                .task { await store.detectModels(); await SmokeCheck.runIfRequested(store) }
                .onAppear { delegate.store = store }
        }
        .defaultSize(width: 1120, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("添加录音…", systemImage: "plus") { store.chooseFiles() }.keyboardShortcut("o")
            }
            CommandMenu("转写") {
                Button("开始转写") { store.start() }.keyboardShortcut(.return, modifiers: [.command])
                    .disabled(store.isRunning || store.waitingCount == 0)
                Button("停止转写") { store.stop() }.disabled(!store.isRunning)
                Divider()
                Button("导出文字稿…") { store.export(timeline: false) }.disabled(store.selected?.segments.isEmpty != false)
                Button("导出带时间轴 TXT…") { store.export(timeline: true) }.disabled(store.selected?.segments.isEmpty != false)
                Button("导出两份 TXT…") { store.exportBoth() }.keyboardShortcut("e").disabled(store.selected?.segments.isEmpty != false)
            }
        }
        Settings { SettingsView(store: store) }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var store: TranscriptionStore?
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let store, store.isRunning else { return .terminateNow }
        let alert = NSAlert(); alert.messageText = "停止转写并退出？"
        alert.informativeText = "已识别的内容会保存在历史记录中。"
        alert.addButton(withTitle: "停止并退出"); alert.addButton(withTitle: "继续转写")
        if alert.runModal() == .alertFirstButtonReturn { store.stop(); return .terminateNow }
        return .terminateCancel
    }
}
