import AppKit
import MeemoCore
import os
import SwiftUI

private let log = Logger(subsystem: "com.meemo.emoji", category: "selftest")

/// Full-pipeline self-test, triggered via `open meemo://selftest`.
///
/// Meemo is trusted once Accessibility is granted, so it can post its own
/// synthetic keystrokes through the HID system — the same events a real
/// keystroke produces. The test drives the entire production path:
///
///   1. Opens a test window with a text field and focuses it.
///   2. Types ":"  → the event tap must swallow it and show the panel
///      positioned at the caret (no ":" may land in the field).
///   3. Types "grin" → the tap routes the letters into the query.
///   4. Presses Return → the picker must insert 😀 into the focused
///      field via AX.
///   5. Reads the field back and reports PASS/FAIL.
///   6. Suppression, then a key-combination trigger (⌘:) end to end.
///
/// The colon phases run against ":" whatever the user's trigger is; the
/// user's setting is restored afterwards and never written.
@MainActor
final class SelfTest {
    private let panel: PanelController
    private let monitor: TriggerMonitor
    private let store: EmojiStore

    private var window: NSWindow?
    private var model = SelfTestModel()

    init(panel: PanelController, monitor: TriggerMonitor, store: EmojiStore) {
        self.panel = panel
        self.monitor = monitor
        self.store = store
    }

    func run() {
        Task { @MainActor in
            await execute()
        }
    }

    private func execute() async {
        log.info("selftest: begin")
        panel.close()
        store.resetPickerState()

        // 1. Test window with a focused text field.
        model.text = ""
        let window = NSWindow(contentViewController: NSHostingController(rootView: SelfTestView(model: model)))
        window.styleMask = [.titled, .closable]
        window.title = "Meemo Self-Test"
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        self.window = window
        try? await Task.sleep(for: .milliseconds(500))
        guard window.isKeyWindow, model.focused else {
            log.error("selftest: BLOCKED — test editor did not acquire focus")
            cleanup()
            return
        }

        monitor.setSelfTest(true)
        monitor.setTrigger(.character(":"))
        defer {
            monitor.setSelfTest(false)
            monitor.setTrigger(store.trigger)
        }

        guard await verifyColonBoundaries() else {
            cleanup()
            return
        }
        guard await verifyEscapeFocusSession() else {
            cleanup()
            return
        }

        // 2. Type ":" — must be swallowed, panel must appear.
        //    Posted as an explicit unicode string so the test is independent of
        //    the active keyboard layout (keycode 47 taught us that lesson).
        postUnicode(":")
        try? await Task.sleep(for: .milliseconds(700))
        let panelShown = panel.isPanelVisible
        log.info("selftest: panel shown = \(panelShown, privacy: .public)")
        guard panelShown else {
            log.error("selftest: FAIL — panel did not open on ':' trigger")
            cleanup()
            return
        }
        if model.text.contains(":") {
            log.error("selftest: FAIL — trigger character leaked into the text field")
            cleanup()
            return
        }
        log.info("selftest: trigger swallowed (no ':' in field)")

        // 3. Type "grin" — letters must be routed to the query, not the field.
        for ch in ["g", "r", "i", "n"] {
            postUnicode(ch)
            try? await Task.sleep(for: .milliseconds(40))
        }
        try? await Task.sleep(for: .milliseconds(400))
        let query = store.query
        log.info("selftest: query = '\(query, privacy: .public)'")
        if query != "grin" {
            log.error("selftest: FAIL — expected query 'grin', got '\(query, privacy: .public)'")
            panel.close()
            cleanup()
            return
        }
        if !model.text.isEmpty {
            log.error("selftest: FAIL — typed letters leaked into the field")
            panel.close()
            cleanup()
            return
        }

        // 4. Press Return — must insert 😀 via AX.
        postKey(36)
        try? await Task.sleep(for: .milliseconds(900))

        // 5. Read back.
        var pass = false
        var clipboardPassed = false
        let inserted = model.text
        if inserted.contains("😀") && !inserted.contains("grin") {
            log.info("selftest: insertion PASS — field contains '\(inserted, privacy: .public)'")
            pass = true
        } else {
            log.error("selftest: insertion FAIL — field contains '\(inserted, privacy: .public)'")
        }
        let clipboard = NSPasteboard.general.string(forType: .string)
        if clipboard == "😀" {
            clipboardPassed = true
            log.info("selftest: clipboard copy PASS — clipboard contains the emoji")
        } else {
            log.error("selftest: clipboard copy FAIL — clipboard contains '\(clipboard ?? "nil", privacy: .public)'")
        }
        pass = pass && clipboardPassed

        // 6. Suppression (Rocket's deactivated-apps): while this app is in
        //    the suppressed list, ':' must pass through untouched.
        let ownBundleID = Bundle.main.bundleIdentifier ?? "com.meemo.emoji"
        store.setSuppressed(ownBundleID, name: "Meemo Self-Test", suppressed: true)
        postUnicode(":")
        try? await Task.sleep(for: .milliseconds(600))
        if panel.isPanelVisible {
            log.error("selftest: suppression FAIL — panel opened in a suppressed app")
            panel.close()
        } else if model.text.contains(":") {
            log.info("selftest: suppression PASS — ':' passed through to the app")
        } else {
            log.info("selftest: suppression PASS — panel stayed closed")
        }
        pass = pass && !panel.isPanelVisible
        store.setSuppressed(ownBundleID, name: "Meemo Self-Test", suppressed: false)

        pass = await verifyShortcutTrigger() && pass

        if pass {
            log.info("selftest: PASS — trigger, routing, insertion, clipboard, suppression, and shortcut trigger all verified")
        } else {
            log.error("selftest: FAIL — see phase results above")
        }
        cleanup()
    }

    private func cleanup() {
        window?.close()
        window = nil
        panel.close()
    }

    /// Regression cases: colons within ordinary text must reach the editor.
    private func verifyColonBoundaries() async -> Bool {
        for sample in ["10:45", "end:", "café:"] {
            model.text = ""
            try? await Task.sleep(for: .milliseconds(150))
            for character in sample {
                postUnicode(String(character))
                try? await Task.sleep(for: .milliseconds(40))
            }
            try? await Task.sleep(for: .milliseconds(400))
            guard !panel.isPanelVisible, model.text == sample else {
                log.error("selftest: boundary FAIL — picker interrupted '\(sample, privacy: .public)'")
                return false
            }
        }
        log.info("selftest: boundary PASS — 10:45, end:, café: passed through unchanged")

        // No preceding keystroke: the editor already contains text (as after
        // restoring/pasting a draft), so the actual caret prefix must win.
        model.text = "existing"
        try? await Task.sleep(for: .milliseconds(150))
        guard let editor = window?.firstResponder as? NSTextView else {
            log.error("selftest: boundary BLOCKED — test editor lost focus")
            return false
        }
        editor.setSelectedRange(NSRange(location: 8, length: 0))
        postUnicode(":")
        try? await Task.sleep(for: .milliseconds(400))
        guard !panel.isPanelVisible, model.text == "existing:" else {
            log.error("selftest: boundary FAIL — colon after existing draft opened picker")
            return false
        }
        log.info("selftest: boundary PASS — colon after existing draft passed through")

        model.text = "word "
        try? await Task.sleep(for: .milliseconds(150))
        editor.setSelectedRange(NSRange(location: 5, length: 0))
        postUnicode(":")
        try? await Task.sleep(for: .milliseconds(500))
        guard panel.isPanelVisible, model.text == "word " else {
            log.error("selftest: boundary FAIL — colon after whitespace did not invoke")
            return false
        }
        log.info("selftest: boundary PASS — colon after whitespace opened picker")
        panel.close()
        model.text = ""
        try? await Task.sleep(for: .milliseconds(150))
        return true
    }

    /// ⌘: (Shift-Command-Semicolon, key code 41) as the trigger: it must open
    /// the picker anywhere — even right after a word and after Escape — never
    /// leak into the field, close the picker when pressed again, and leave a
    /// plain ":" as ordinary text.
    private func verifyShortcutTrigger() async -> Bool {
        let shortcut = TriggerKey.shortcut(keyCode: 41, modifiers: [.command, .shift], label: "⌘:")
        monitor.setTrigger(shortcut)
        defer { monitor.setTrigger(.character(":")) }
        model.text = "word"
        try? await Task.sleep(for: .milliseconds(150))
        guard let editor = window?.firstResponder as? NSTextView else {
            log.error("selftest: shortcut BLOCKED — test editor lost focus")
            return false
        }
        editor.setSelectedRange(NSRange(location: 4, length: 0))

        postKey(41, flags: [.maskCommand, .maskShift])
        try? await Task.sleep(for: .milliseconds(600))
        guard panel.isPanelVisible, model.text == "word" else {
            log.error("selftest: shortcut FAIL — ⌘: did not open the picker after a word (text='\(self.model.text, privacy: .public)')")
            panel.close()
            return false
        }
        postKey(41, flags: [.maskCommand, .maskShift])
        try? await Task.sleep(for: .milliseconds(400))
        guard !panel.isPanelVisible, model.text == "word" else {
            log.error("selftest: shortcut FAIL — pressing ⌘: again did not close the picker")
            panel.close()
            return false
        }
        // Escape dismissal does not disarm a deliberate shortcut.
        postKey(41, flags: [.maskCommand, .maskShift])
        try? await Task.sleep(for: .milliseconds(600))
        postKey(53)
        try? await Task.sleep(for: .milliseconds(200))
        postKey(41, flags: [.maskCommand, .maskShift])
        try? await Task.sleep(for: .milliseconds(600))
        guard panel.isPanelVisible else {
            log.error("selftest: shortcut FAIL — ⌘: did not reopen after Escape")
            return false
        }
        postKey(53)
        try? await Task.sleep(for: .milliseconds(200))

        postUnicode(" ")
        postUnicode(":")
        try? await Task.sleep(for: .milliseconds(400))
        guard !panel.isPanelVisible, model.text == "word :" else {
            log.error("selftest: shortcut FAIL — plain ':' was captured while ⌘: is the trigger (text='\(self.model.text, privacy: .public)')")
            panel.close()
            return false
        }
        log.info("selftest: shortcut PASS — ⌘: opens after a word, toggles closed, survives Escape; plain ':' types normally")
        return true
    }

    /// Posts a synthetic key event through the HID session. Only works while
    /// this process is Accessibility-trusted, which is exactly the point.
    private func postKey(_ keyCode: UInt16, flags: CGEventFlags = []) {
        let source = CGEventSource(stateID: .privateState)
        func fire(_ down: Bool) {
            let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(keyCode), keyDown: down)
            if let event {
                event.flags = flags
                event.post(tap: .cghidEventTap)
            }
        }
        fire(true)
        fire(false)
    }

    private func verifyEscapeFocusSession() async -> Bool {
        postUnicode(":")
        try? await Task.sleep(for: .milliseconds(500))
        guard panel.isPanelVisible else {
            log.error("selftest: Escape focus FAIL — initial colon did not open")
            return false
        }
        postKey(53)
        try? await Task.sleep(for: .milliseconds(200))
        postUnicode(":")
        try? await Task.sleep(for: .milliseconds(500))
        guard !panel.isPanelVisible, model.text == ":" else {
            log.error("selftest: Escape focus FAIL — repeated colon reopened in same input")
            return false
        }
        // Whitespace/caret edits must not be mistaken for a fresh focus event.
        postUnicode(" ")
        postUnicode(":")
        try? await Task.sleep(for: .milliseconds(400))
        guard !panel.isPanelVisible, model.text == ": :" else {
            log.error("selftest: Escape focus FAIL — whitespace reset dismissal")
            return false
        }
        log.info("selftest: Escape focus PASS — later colons type normally in same input")

        guard let window, let editor = window.firstResponder as? NSTextView else { return false }
        let otherInput = NSTextView(frame: NSRect(x: 0, y: 0, width: 100, height: 30))
        window.contentView?.addSubview(otherInput)
        defer { otherInput.removeFromSuperview() }
        window.makeFirstResponder(otherInput)
        try? await Task.sleep(for: .milliseconds(200))
        postUnicode(":")
        try? await Task.sleep(for: .milliseconds(500))
        guard panel.isPanelVisible else {
            log.error("selftest: Escape focus FAIL — different input inherited dismissal")
            return false
        }
        postKey(53)
        try? await Task.sleep(for: .milliseconds(200))
        window.makeFirstResponder(editor)
        model.text = ""
        try? await Task.sleep(for: .milliseconds(200))
        postUnicode(":")
        try? await Task.sleep(for: .milliseconds(500))
        guard panel.isPanelVisible else {
            log.error("selftest: Escape focus FAIL — original input kept old dismissal")
            return false
        }
        log.info("selftest: Escape focus PASS — different input and return to original work")
        postKey(53)
        try? await Task.sleep(for: .milliseconds(200))

        // Both focus transitions happen before the next run-loop turn.
        window.makeFirstResponder(otherInput)
        window.makeFirstResponder(editor)
        model.text = ""
        try? await Task.sleep(for: .milliseconds(200))
        postUnicode(":")
        try? await Task.sleep(for: .milliseconds(500))
        guard panel.isPanelVisible else {
            log.error("selftest: Escape focus FAIL — rapid blur/refocus lost transition")
            return false
        }
        log.info("selftest: Escape focus PASS — rapid blur/refocus resets dismissal")
        postKey(53)
        try? await Task.sleep(for: .milliseconds(200))
        window.makeFirstResponder(nil)
        try? await Task.sleep(for: .milliseconds(200))
        window.makeFirstResponder(editor)
        model.text = ""
        try? await Task.sleep(for: .milliseconds(200))
        postUnicode(":")
        try? await Task.sleep(for: .milliseconds(500))
        guard panel.isPanelVisible else {
            log.error("selftest: Escape focus FAIL — blur/refocus did not reset dismissal")
            return false
        }
        panel.close()
        log.info("selftest: Escape focus PASS — blur/refocus reenables same input")
        return true
    }

    /// Posts a literal character, independent of keyboard layout.
    private func postUnicode(_ char: String) {
        let source = CGEventSource(stateID: .privateState)
        let units = Array(char.utf16)
        let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true)
        down?.flags = []
        down?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
        down?.post(tap: .cghidEventTap)
        let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false)
        up?.flags = []
        up?.post(tap: .cghidEventTap)
    }
}

@MainActor
@Observable
private final class SelfTestModel {
    var text = ""
    var focused = false
}

private struct SelfTestView: View {
    @Bindable var model: SelfTestModel
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Meemo self-test window — typing goes through the picker pipeline.")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextEditor(text: $model.text)
                .frame(width: 320, height: 120)
                .border(.quaternary)
                .focused($focused)
        }
        .padding(16)
        .onAppear { focused = true }
        .onChange(of: focused) { _, on in model.focused = on }
    }
}
