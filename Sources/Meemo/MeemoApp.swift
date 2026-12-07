import ApplicationServices
import SwiftUI

@main
struct MeemoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MeemoMenuView()
        } label: {
            Image(systemName: "face.smiling")
        }
        .menuBarExtraStyle(.menu)
    }
}

struct MeemoMenuView: View {
    private var store: EmojiStore? { AppDelegate.shared?.store }

    var body: some View {
        let store = store
        let frontmost = NSWorkspace.shared.frontmostApplication
        let frontmostBundleID = frontmost?.bundleIdentifier
        let frontmostName = frontmost?.localizedName ?? frontmostBundleID ?? "This App"
        let frontmostIsSelf = frontmostBundleID == Bundle.main.bundleIdentifier

        Button("Open Emoji Picker") {
            AppDelegate.shared?.showPickerAtMouse()
        }
        Divider()

        // Rocket's deactivated-apps: suppress the trigger per app.
        if let store, let bundleID = frontmostBundleID, !frontmostIsSelf {
            if store.isSuppressed(bundleID: bundleID) {
                Button("Enable in “\(frontmostName)”") {
                    store.setSuppressed(bundleID, name: frontmostName, suppressed: false)
                }
            } else {
                Button("Suppress in “\(frontmostName)”") {
                    store.setSuppressed(bundleID, name: frontmostName, suppressed: true)
                }
            }
        }
        if let store, !store.suppressedApps.isEmpty {
            Menu("Suppressed Apps") {
                ForEach(store.suppressedApps.sorted(by: { $0.value < $1.value }), id: \.key) { bundleID, name in
                    Button {
                        store.setSuppressed(bundleID, name: name, suppressed: false)
                    } label: {
                        HStack {
                            Image(systemName: "checkmark")
                            Text(name)
                        }
                    }
                }
            }
        }
        Divider()

        if !AXIsProcessTrusted() {
            Button("Grant Accessibility Permission…") {
                AppDelegate.shared?.openAccessibilityPane()
            }
            Divider()
        }
        if let updates = AppDelegate.shared?.updates {
            Button(updates.pendingVersion.map { "Install Update \($0)…" } ?? "Check for Updates…") {
                updates.checkForUpdates()
            }
            .disabled(!updates.canCheckForUpdates)
        }
        Button("Settings…") {
            AppDelegate.shared?.showSettings()
        }
        Divider()
        Button("Quit Meemo") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}
