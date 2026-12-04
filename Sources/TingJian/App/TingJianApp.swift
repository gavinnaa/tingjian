import SwiftUI
import AppKit

@main struct TingJianApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private var store: TranscriptionStore { delegate.store }
    private var meeting: MeetingStore { delegate.meeting }
    private let accent = Color(red: 0.08,green: 0.49,blue: 0.52)
    var body: some Scene {
        WindowGroup("听笺", id: "launcher") {
            LauncherView(store: store, meeting: meeting).tint(accent)
                .modifier(AppBootstrap(store: store, meeting: meeting, delegate: delegate))
        }.defaultSize(width: 390,height: 420).windowResizability(.contentSize).restorationBehavior(.disabled).defaultLaunchBehavior(.presented)
        .commands { TingJianCommands(store: store, meeting: meeting) }
        Window("录音转写",id: "workspace") {
            ContentView(store: store).tint(accent).frame(minWidth: 740,minHeight: 520)
                .modifier(AppBootstrap(store: store, meeting: meeting, delegate: delegate))
                .disabled(meeting.isBusy)
                .toolbar { ToolbarItem(placement: .navigation) { Button("功能入口",systemImage: "square.grid.2x2") { WindowCoordinator.shared.showLauncher() } } }
        }.defaultSize(width: 900,height: 640).restorationBehavior(.disabled).defaultLaunchBehavior(.suppressed)
        Window("会议实时字幕",id: "meeting") { MeetingView(meeting: meeting,store: store).tint(accent).modifier(AppBootstrap(store: store, meeting: meeting, delegate: delegate)) }
            .windowResizability(.contentSize).restorationBehavior(.disabled).defaultLaunchBehavior(.suppressed)
        MenuBarExtra("听笺",systemImage: meeting.state == .recording ? "record.circle" : "waveform") {
            MenuBarContent(store: store,meeting: meeting)
        }
        Settings { SettingsView(store: store) }
    }
}

struct MenuBarContent: View {
    let store: TranscriptionStore
    let meeting: MeetingStore
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("打开听笺") { WindowCoordinator.shared.showLauncher() }
        Button("录音转写") { openWindow(id: "workspace") }
        Button(meeting.isBusy ? "显示会议字幕" : "会议实时字幕") {
            if meeting.isBusy { WindowCoordinator.shared.showCaptions(meeting) } else { openWindow(id: "meeting") }
        }
        if meeting.isBusy { Button("结束并保存会议") { meeting.stop() }.disabled(meeting.state == .finishing) }
        Button("会议记录") { meeting.revealHistory() }
        Divider()
        SettingsLink { Text("模型设置…") }
        Button("退出听笺") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = TranscriptionStore()
    let meeting = MeetingStore()
    var didRoute = false
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true); bootstrap()
    }
    var didBootstrap = false
    func bootstrap() {
        guard !didBootstrap else { return }; didBootstrap = true
        Task {
            await store.detectModels()
            await SmokeCheck.runIfRequested(store)
            await MeetingSmokeCheck.runIfRequested(meeting)
        }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        WindowCoordinator.shared.showLauncher(); return true
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if meeting.isBusy {
            let alert=NSAlert();alert.messageText="结束会议并保存后退出？";alert.informativeText="将等待录音和字幕完成保存。";alert.addButton(withTitle:"保存并退出");alert.addButton(withTitle:"继续会议")
            guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
            meeting.stop()
            Task {
                while meeting.isBusy { try? await Task.sleep(for:.milliseconds(200)) }
                NSApp.reply(toApplicationShouldTerminate:true)
            }
            return .terminateLater
        }
        guard store.isRunning else { return .terminateNow }
        let alert=NSAlert();alert.messageText="停止转写并退出？";alert.informativeText="已识别的内容会保存在历史记录中。";alert.addButton(withTitle:"停止并退出");alert.addButton(withTitle:"继续转写")
        if alert.runModal() == .alertFirstButtonReturn { store.stop();return .terminateNow };return .terminateCancel
    }
}

struct TingJianCommands: Commands {
    let store: TranscriptionStore
    let meeting: MeetingStore
    @Environment(\.openWindow) private var openWindow
    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("功能入口") { openWindow(id: "launcher") }.keyboardShortcut("1")
            Button("添加录音…") { openWindow(id: "workspace"); store.chooseFiles() }.keyboardShortcut("o").disabled(meeting.isBusy)
        }
        CommandMenu("转写") {
            Button("开始转写") { store.start() }.keyboardShortcut(.return, modifiers: [.command]).disabled(store.isRunning || meeting.isBusy || store.waitingCount == 0)
            Button("停止转写") { store.stop() }.disabled(!store.isRunning)
            Divider()
            Button("导出文字稿…") { store.export(timeline: false) }.disabled(store.selected?.segments.isEmpty != false)
            Button("导出带时间轴 TXT…") { store.export(timeline: true) }.disabled(store.selected?.segments.isEmpty != false)
            Button("导出两份 TXT…") { store.exportBoth() }.keyboardShortcut("e").disabled(store.selected?.segments.isEmpty != false)
        }
    }
}
