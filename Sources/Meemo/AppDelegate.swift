import AppKit
import MeemoCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static var shared: AppDelegate?

    let store = EmojiStore()
    private(set) var updates: Updates?
    private var panel: PanelController?
    private let monitor = TriggerMonitor()
    private var frontmostObservation: Any?
    private var selfTest: SelfTest?
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.shared = self
        updates = Updates()

        let panel = PanelController(store: store)
        self.panel = panel
        self.selfTest = SelfTest(panel: panel, monitor: monitor, store: store)
        panel.onVisibilityChange = { [weak monitor] visible in
            monitor?.setPanelVisible(visible)
        }
        panel.onEscape = { [weak monitor] in monitor?.dismissCurrentInput() }
        monitor.onTrigger = { [weak panel] in panel?.presentNearCaret() }
        // A shortcut trigger pressed again while the picker is open closes it.
        monitor.onToggleOff = { [weak panel] in panel?.close() }
        monitor.onKey = { [weak panel] code, chars in
            panel?.handleKeyEvent(keyCode: code, characters: chars)
        }
        monitor.setTrigger(store.trigger)
        store.onTriggerChange = { [weak monitor] trigger in monitor?.setTrigger(trigger) }
        store.onSuppressionChange = { [weak monitor] bundleIDs in
            monitor?.setSuppressedBundleIDs(bundleIDs)
        }
        monitor.setSuppressedBundleIDs(Set(store.suppressedApps.keys))
        if let frontmost = NSWorkspace.shared.frontmostApplication {
            monitor.setFrontmostBundleID(frontmost.bundleIdentifier)
        }
        monitor.start()

        trackFrontmostApplication()
    }

    private func trackFrontmostApplication() {
        frontmostObservation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let bundleIdentifier = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?
                .bundleIdentifier
            MainActor.assumeIsolated {
                guard let self else { return }
                let isSelf = bundleIdentifier == Bundle.main.bundleIdentifier
                self.monitor.setFrontmostIsSelf(isSelf)
                self.monitor.setFrontmostBundleID(bundleIdentifier)
                if !isSelf { self.panel?.closeIfVisible() }
            }
        }
    }

    func showPickerAtMouse() {
        panel?.presentNearMouse()
    }

    /// Settings in a plain NSWindow: the SwiftUI `Settings` scene's
    /// openSettings action doesn't fire reliably from MenuBarExtra menus.
    func showSettings() {
        let window: NSWindow
        if let existing = settingsWindow {
            window = existing
        } else {
            let new = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(store: store)))
            new.title = "Meemo Settings"
            new.styleMask = [.titled, .closable, .miniaturizable]
            new.isReleasedWhenClosed = false
            new.center()
            settingsWindow = new
            window = new
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Scripting/test hook: `open meemo://open` shows the picker.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme?.lowercased() == "meemo" {
            if url.host?.lowercased() == "status" {
                monitor.logStatus()
            }
            if url.host?.lowercased() == "selftest" {
                selfTest?.run()
            }
            if url.host?.lowercased() == "messages-test", let panel {
                Task { await MessagesInsertionTest.run(panel: panel, store: store) }
            }
            if url.host?.lowercased() == "check-for-updates" {
                updates?.checkForUpdates()
            }
            if url.host?.lowercased() == "settings" {
                showSettings()
            }
            if url.host?.lowercased() == "open" || url.host == nil {
                showPickerAtMouse()
            }
        }
    }

    func openAccessibilityPane() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }
}
