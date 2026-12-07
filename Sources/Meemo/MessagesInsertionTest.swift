import MeemoCore
import AppKit
import ApplicationServices
import os

/// Opt-in, local integration check. Never posts Return or clicks Send.
/// Refuses nonempty drafts and removes only the exact emoji it inserted.
@MainActor
enum MessagesInsertionTest {
    private static let log = Logger(subsystem: "com.meemo.emoji", category: "messages-test")

    static func run(panel: PanelController, store: EmojiStore) async {
        guard let app = NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.apple.MobileSMS"
        ).first else {
            log.error("Messages test BLOCKED: Messages is not running")
            return
        }
        app.activate()
        try? await Task.sleep(for: .milliseconds(600))
        let application = AXUIElementCreateApplication(app.processIdentifier)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            application, kAXFocusedUIElementAttribute as CFString, &focused
        ) == .success, let focused else {
            log.error("Messages test BLOCKED: no focused element")
            return
        }
        let editor = unsafeDowncast(focused, to: AXUIElement.self)
        let role = string(editor, kAXRoleAttribute)
        let description = string(editor, kAXDescriptionAttribute)
        log.info("Messages focused role=\(role ?? "nil", privacy: .public) description=\(description ?? "nil", privacy: .public)")
        guard [kAXTextAreaRole, kAXTextFieldRole].contains(role ?? ""),
              description == "Message",
              text(editor) == "" else {
            log.error("Messages test BLOCKED: focus an EMPTY message composer (existing drafts are never overwritten)")
            return
        }
        guard !store.isSuppressed(bundleID: "com.apple.MobileSMS") else {
            log.error("Messages test BLOCKED: Messages is in the disabled-app list")
            return
        }

        // Open and search through the real event tap. Confirm via the picker's
        // production handler, never by posting Return (which could send a chat
        // if the tap were disabled or the panel closed).
        switch store.trigger {
        case .character(let character):
            postCharacter(character)
        case .shortcut(let keyCode, let modifiers, _):
            postShortcut(keyCode: keyCode, modifiers: modifiers)
        }
        try? await Task.sleep(for: .milliseconds(700))
        guard panel.isPanelVisible else {
            log.error("Messages test FAIL: trigger did not open the picker")
            return
        }
        for character in "grinning_face" {
            postCharacter(String(character))
            try? await Task.sleep(for: .milliseconds(40))
        }
        guard panel.isPanelVisible, store.query == "grinning_face",
              store.currentResults.first?.c == "😀",
              NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier,
              text(editor) == "" else {
            panel.close()
            log.error("Messages test FAIL: picker routing or target focus changed")
            return
        }
        log.info("Messages picker: trigger + query routing PASS; target retained focus")
        panel.handleKeyEvent(keyCode: 36, characters: "\r")
        try? await Task.sleep(for: .milliseconds(1000))
        let after = text(editor)
        let passed = after == "😀"
        log.info("Messages insertion read-back: \(passed ? "PASS" : "FAIL", privacy: .public), utf16 count=\(after?.utf16.count ?? -1, privacy: .public)")
        let copied = NSPasteboard.general.string(forType: .string)
        log.info("Messages clipboard copy: \(copied == "😀" ? "PASS" : "FAIL", privacy: .public)")
        guard passed,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else { return }

        // Select only the known test emoji, then delete. Never touches other text.
        var range = CFRange(location: 0, length: 2)
        guard let value = AXValueCreate(.cfRange, &range),
              AXUIElementSetAttributeValue(editor, kAXSelectedTextRangeAttribute as CFString, value) == .success,
              text(editor) == "😀" else {
            log.error("Messages test cleanup BLOCKED: draft changed; leaving it untouched")
            return
        }
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: 51, keyDown: down)
            event?.flags = []
            event?.postToPid(app.processIdentifier)
        }
        try? await Task.sleep(for: .milliseconds(300))
        log.info("Messages test cleanup: \(text(editor) == "" ? "PASS" : "FAIL", privacy: .public); no message sent")
    }

    private static func text(_ element: AXUIElement) -> String? {
        if let value = string(element, kAXValueAttribute) { return value }
        var count: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXNumberOfCharactersAttribute as CFString, &count) == .success,
              let count = count as? NSNumber else { return nil }
        guard count.intValue > 0 else { return "" }
        var range = CFRange(location: 0, length: count.intValue)
        guard let parameter = AXValueCreate(.cfRange, &range) else { return nil }
        var value: CFTypeRef?
        AXUIElementCopyParameterizedAttributeValue(
            element, kAXStringForRangeParameterizedAttribute as CFString, parameter, &value
        )
        return value as? String
    }

    private static func postCharacter(_ character: String) {
        let source = CGEventSource(stateID: .privateState)
        let units = Array(character.utf16)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)
            event?.flags = []
            event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            event?.post(tap: .cghidEventTap)
        }
    }

    private static func postShortcut(keyCode: UInt16, modifiers: TriggerModifiers) {
        var flags: CGEventFlags = []
        if modifiers.contains(.control) { flags.insert(.maskControl) }
        if modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if modifiers.contains(.shift) { flags.insert(.maskShift) }
        if modifiers.contains(.command) { flags.insert(.maskCommand) }
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(keyCode), keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }
}
