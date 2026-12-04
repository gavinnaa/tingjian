import SwiftUI
import AppKit

/// AppKit is limited to window sizing and a nonactivating floating subtitle panel.
@MainActor final class WindowCoordinator {
    static let shared = WindowCoordinator()
    weak var launcher: NSWindow?
    private var captions: NSPanel?
    func registerLauncher(_ window: NSWindow) {
        guard launcher !== window else { return }
        launcher = window; window.setContentSize(NSSize(width: 390, height: 420)); window.center()
        window.styleMask.remove(.resizable)
        for other in NSApp.windows where other !== window && ["meeting", "workspace"].contains(other.identifier?.rawValue ?? "") { other.orderOut(nil) }
    }
    func hideWorkWindows() {
        for window in NSApp.windows where ["meeting", "workspace"].contains(window.identifier?.rawValue ?? "") || window.identifier?.rawValue.contains("launcher") == true { window.orderOut(nil) }
        launcher?.orderOut(nil)
    }
    func showLauncher() { launcher?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }
    func showCaptions(_ meeting: MeetingStore) {
        if captions == nil {
            let panel = NSPanel(contentRect: NSRect(x: 0,y: 0,width: 440,height: 156), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isFloatingPanel = true; panel.level = .floating; panel.hidesOnDeactivate = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.isMovableByWindowBackground = true; panel.backgroundColor = .clear; panel.isOpaque = false; panel.hasShadow = true
            panel.contentView = NSHostingView(rootView: CaptionPanelView(meeting: meeting))
            if let screen = NSScreen.main { panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX-220, y: screen.visibleFrame.minY+60)) }
            captions = panel
        }
        hideWorkWindows(); captions?.orderFrontRegardless()
    }
    func setCompact(_ compact: Bool) {
        guard let panel = captions else { return }
        var frame = panel.frame; let height: CGFloat = compact ? 48 : 156
        frame.origin.y += frame.height-height; frame.size.height=height
        panel.setFrame(frame, display: true, animate: true)
    }
    func hideCaptions() { captions?.orderOut(nil) }
}
struct LauncherWindowAccess: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Probe() }
    func updateNSView(_ nsView: NSView, context: Context) { }
    private class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { Task { @MainActor in WindowCoordinator.shared.registerLauncher(window) } }
        }
    }
}

struct AppBootstrap: ViewModifier {
    let store: TranscriptionStore
    let meeting: MeetingStore
    let delegate: AppDelegate
    @Environment(\.openWindow) private var openWindow
    func body(content: Content) -> some View {
        content.onAppear {
            guard !delegate.didRoute else { return }
            delegate.didRoute = true
            openWindow(id: "launcher")
            delegate.bootstrap()
        }
    }
}
