import AppKit
import ApplicationServices
import os

/// Emoji delivery, mirroring Rocket's two tiers plus an always-on clipboard copy:
///   1. AX: set kAXSelectedText on the focused element (no clipboard involved).
///   2. Clipboard + synthetic Cmd-V when AX is not writable.
/// Either way, the emoji ends up on the clipboard for manual reuse.
enum Insertion {
    private static let log = Logger(subsystem: "com.meemo.emoji", category: "insertion")

    static func insert(_ text: String) async {
        // Every pick is copied as well as inserted — even if both insertion
        // tiers fail, the emoji is on the clipboard for a manual paste.
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                copy(text, to: .general)
                continuation.resume()
            }
        }

        // AX writes into OTHER apps are IPC delivered on their main thread, so a
        // background queue is safe (and avoids hanging ours on a busy app).
        // AX writes into OUR OWN views execute synchronously on the calling
        // thread — NSTextView is main-thread-only, so those must go through the
        // main queue or AppKit traps (verified by the self-test crash).
        let focusedIsOwnProcess: Bool = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: focusedElementBelongsToSelf())
            }
        }
        let axSucceeded: Bool = await withCheckedContinuation { continuation in
            let queue = focusedIsOwnProcess ? DispatchQueue.main : DispatchQueue.global(qos: .userInitiated)
            queue.async {
                continuation.resume(returning: insertViaAX(text))
            }
        }
        if axSucceeded {
            log.info("inserted via accessibility; emoji copied to clipboard")
            return
        }
        log.info("AX insertion unavailable, falling back to clipboard paste")
        await pasteViaKeyboard(text)
    }

    // MARK: Clipboard

    /// Replaces the pasteboard contents with the emoji.
    static func copy(_ text: String, to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    // MARK: Tier 1 — Accessibility

    private static func focusedElement() -> AXUIElement? {
        var focusedValue: CFTypeRef?
        let systemWide = AXUIElementCreateSystemWide()
        guard AXUIElementCopyAttributeValue(
            systemWide, kAXFocusedUIElementAttribute as CFString, &focusedValue
        ) == .success, let focusedRef = focusedValue else { return nil }
        return unsafeDowncast(focusedRef, to: AXUIElement.self)
    }

    private static func focusedElementBelongsToSelf() -> Bool {
        guard let focused = focusedElement() else { return false }
        var pid: pid_t = 0
        guard AXUIElementGetPid(focused, &pid) == .success else { return false }
        return pid == getpid()
    }

    static func insertViaAX(_ text: String) -> Bool {
        guard let focused = focusedElement() else { return false }

        // Messages reports .success for AXSelectedText writes even though the
        // attribute is read-only and the composer remains unchanged.
        // Respect the advertised capability instead of treating that no-op as
        // insertion; use the native paste path for read-only AX implementations.
        var settable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(
            focused, kAXSelectedTextAttribute as CFString, &settable
        ) == .success, settable.boolValue else {
            log.info("focused selected-text attribute is not writable; using native paste")
            return false
        }

        // String attributes take a raw CFString (AXValueCreate is only for
        // geometric types: CGPoint/Size/Rect/CFRange).
        let error = AXUIElementSetAttributeValue(
            focused, kAXSelectedTextAttribute as CFString, text as CFString
        )
        return error == .success
    }

    // MARK: Tier 2 — Clipboard + Cmd-V

    static func pasteViaKeyboard(_ text: String) async {
        // insert() already copied the emoji; write again so this entry point
        // stays self-contained, then paste. The emoji stays on the clipboard.
        copy(text, to: .general)

        let source = CGEventSource(stateID: .combinedSessionState)
        let key: CGKeyCode = 9  // V
        let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
        down?.flags.insert(.maskCommand)
        up?.flags.insert(.maskCommand)
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }
}
