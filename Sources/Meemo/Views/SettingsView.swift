import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Bindable var store: EmojiStore

    @State private var launchAtLogin = false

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
                Picker("Trigger character", selection: $store.triggerCharacter) {
                    ForEach([":", ";", "=", "-"], id: \.self) { char in
                        Text("Type \(char)").tag(char)
                    }
                }
                Text("Type the trigger character in any app to open the picker. Requires Accessibility permission.")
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
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 430)
        .onAppear {
            launchAtLogin = SMAppService.mainApp.status == .enabled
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
