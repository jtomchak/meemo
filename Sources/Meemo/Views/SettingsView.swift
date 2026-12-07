import MeemoCore
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Bindable var store: EmojiStore

    @State private var launchAtLogin = false
    @State private var autoUpdate = true
    private var updates: Updates? { AppDelegate.shared?.updates }
    private var versionString: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    private let toneNames = ["Light", "Medium-Light", "Medium", "Medium-Dark", "Dark"]
    private let toneEmoji = ["🏻", "🏼", "🏽", "🏾", "🏿"]

    private var suppressedRows: [(bundleID: String, name: String)] {
        store.suppressedApps
            .map { (bundleID: $0.key, name: $0.value) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        Form {
            Section("Trigger") {
                LabeledContent("Open picker with") {
                    HStack(spacing: 8) {
                        Menu(store.trigger.displayName) {
                            ForEach(TriggerKey.characterPresets, id: \.self) { char in
                                Button("Type \(char)") { store.trigger = .character(char) }
                            }
                        }
                        .fixedSize()
                        TriggerRecorderButton(trigger: $store.trigger)
                    }
                }
                Text(triggerHelp)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("App Suppression") {
                ForEach(suppressedRows, id: \.bundleID) { row in
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(row.name)
                            Text(row.bundleID)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            store.setSuppressed(row.bundleID, name: row.name, suppressed: false)
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .foregroundStyle(.red.opacity(0.7))
                        }
                        .buttonStyle(.borderless)
                        .help("Remove \(row.name) from the suppression list")
                    }
                }
                .onDelete { offsets in
                    for index in offsets {
                        guard suppressedRows.indices.contains(index) else { continue }
                        let row = suppressedRows[index]
                        store.setSuppressed(row.bundleID, name: row.name, suppressed: false)
                    }
                }
                if store.suppressedApps.isEmpty {
                    Text("No suppressed apps — the trigger works everywhere.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button("Add App…") {
                    pickApplication()
                }
                Text("Or use the menu bar item while inside an app to suppress it instantly.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Insertion") {
                Picker("Preferred skin tone", selection: $store.defaultSkinTone) {
                    Text("Original").tag(-1)
                    ForEach(0..<5, id: \.self) { i in
                        Text("\(toneEmoji[i]) \(toneNames[i])").tag(i)
                    }
                }
                Text("Every pick is inserted at the caret and copied to the clipboard.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("General") {
                Toggle("Launch at login", isOn: $launchAtLogin)
            }
            Section("Updates") {
                Toggle("Automatically check for updates", isOn: $autoUpdate)
                LabeledContent("Meemo \(versionString)") {
                    Button("Check Now") { updates?.checkForUpdates() }
                        .disabled(updates == nil)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 520)
        .onAppear {
            launchAtLogin = SMAppService.mainApp.status == .enabled
            autoUpdate = updates?.automaticallyChecks ?? true
        }
        .onChange(of: autoUpdate) { _, enabled in
            updates?.automaticallyChecks = enabled
        }
        .onChange(of: launchAtLogin) { _, enabled in
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                launchAtLogin.toggle()
            }
        }
    }

    private var triggerHelp: String {
        if store.trigger.isShortcut {
            return "Press the shortcut in any app to open the picker; press it again to close it. Requires Accessibility permission."
        }
        return "Type the trigger character in any app to open the picker, or record any key combination (such as ⌘:). Requires Accessibility permission."
    }

    /// Adds any application via a file picker: resolves its bundle ID and
    /// display name from the app bundle's Info.plist.
    private func pickApplication() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        addApplication(at: url)
    }

    private func addApplication(at url: URL) {
        guard let bundle = Bundle(url: url),
              let bundleID = bundle.bundleIdentifier else { return }
        let info = bundle.infoDictionary
        let name = (info?["CFBundleDisplayName"] as? String)
            ?? (info?["CFBundleName"] as? String)
            ?? url.deletingPathExtension().lastPathComponent
        store.setSuppressed(bundleID, name: name, suppressed: true)
    }
}

/// Records the next keystroke as the trigger. Escape cancels; keystrokes that
/// would hijack typing (a plain letter, digit, space, Return…) are refused.
struct TriggerRecorderButton: View {
    @Binding var trigger: TriggerKey

    @State private var recording = false
    @State private var rejected = false
    @State private var monitor: Any?

    var body: some View {
        Button(recording ? (rejected ? "Add ⌘, ⌃ or ⌥…" : "Press keys…") : "Record Shortcut…") {
            recording ? stop() : start()
        }
        .accessibilityLabel(recording ? "Press the new trigger keys" : "Record trigger shortcut")
        .onDisappear { stop() }
    }

    private func start() {
        rejected = false
        recording = true
        // A local monitor sees key equivalents (⌘-chords) before menus do.
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let code = UInt16(event.keyCode)
            let flags = event.modifierFlags
            if code == 53, flags.isDisjoint(with: [.command, .control, .option, .shift]) {
                stop()
                return nil
            }
            var modifiers: TriggerModifiers = []
            if flags.contains(.control) { modifiers.insert(.control) }
            if flags.contains(.option) { modifiers.insert(.option) }
            if flags.contains(.shift) { modifiers.insert(.shift) }
            if flags.contains(.command) { modifiers.insert(.command) }
            if let recorded = TriggerKey.recorded(
                keyCode: code,
                modifiers: modifiers,
                characters: event.charactersIgnoringModifiers ?? ""
            ) {
                trigger = recorded
                stop()
            } else {
                rejected = true
                NSSound.beep()
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
        rejected = false
    }
}
