import ApplicationServices
import Foundation

enum TriggerCaretContext {
    static func focusedElement() -> AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.02)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            system, kAXFocusedUIElementAttribute as CFString, &value
        ) == .success, let value,
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    /// Read only the small prefix before the selection, not the full document.
    /// This covers mouse navigation, pasted text and an already-existing draft.
    /// Each of the three IPC reads is capped at 20ms: the event tap must never
    /// wait indefinitely for an unresponsive application.
    static func prefixBeforeSelection() -> String? {
        guard let focused = focusedElement() else { return nil }
        AXUIElementSetMessagingTimeout(focused, 0.02)

        var selected: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            focused, kAXSelectedTextRangeAttribute as CFString, &selected
        ) == .success, let selected,
              CFGetTypeID(selected) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        guard AXValueGetValue(unsafeDowncast(selected, to: AXValue.self), .cfRange, &range),
              range.location >= 0 else { return nil }
        guard range.location > 0 else { return "" }

        let length = min(8, range.location)
        var preceding = CFRange(location: range.location - length, length: length)
        guard let parameter = AXValueCreate(.cfRange, &preceding) else { return nil }
        var prefix: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            focused, kAXStringForRangeParameterizedAttribute as CFString, parameter, &prefix
        ) == .success else { return nil }
        return prefix as? String
    }
}
