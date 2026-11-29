import ApplicationServices
import Foundation
import MeemoCore

/// Reads focus on invocation and observes changes between invocations, so a
/// blur/refocus with no intervening typing still ends the dismissed session.
/// Only element identities are retained; no text values are read or logged.
@MainActor
final class InputFocusTracker {
    private struct InputID: Equatable, @unchecked Sendable {
        let element: AXUIElement

        static func == (lhs: Self, rhs: Self) -> Bool {
            CFEqual(lhs.element, rhs.element)
        }
    }

    private var session = InputFocusSession<InputID>()
    private var observer: AXObserver?
    private var application: AXUIElement?
    private var observedPID: pid_t?

    func allowsInvocation() -> Bool {
        // Unknown/temporarily unresponsive AX focus is not proof of blur.
        guard let focused = TriggerCaretContext.focusedElement() else { return !session.isSuppressed }
        var pid: pid_t = 0
        if AXUIElementGetPid(focused, &pid) == .success { observe(pid: pid) }
        session.focusChanged(to: InputID(element: focused))
        return !session.isSuppressed
    }

    func dismissCurrentInput() {
        session.dismiss()
    }

    func endSession() {
        session.end()
        stopObserving()
    }

    private func observe(pid: pid_t) {
        guard observedPID != pid else { return }
        stopObserving()
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, 0.02)
        var observer: AXObserver?
        guard AXObserverCreate(pid, { _, element, notification, context in
            guard let context else { return }
            let tracker = Unmanaged<InputFocusTracker>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated {
                tracker.focusDidChange(element: element, notification: notification)
            }
        }, &observer) == .success, let observer else { return }

        self.application = application
        self.observer = observer
        observedPID = pid
        let context = Unmanaged.passUnretained(self).toOpaque()
        for notification in [kAXFocusedUIElementChangedNotification, kAXFocusedWindowChangedNotification] {
            AXObserverAddNotification(observer, application, notification as CFString, context)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    private func focusDidChange(element: AXUIElement, notification: CFString) {
        if notification as String == kAXFocusedUIElementChangedNotification,
           let application, !CFEqual(element, application) {
            // Preserve the event's identity. Querying only "what's focused now"
            // loses A→B→A when both notifications arrive after A is focused again.
            session.focusChanged(to: InputID(element: element))
            return
        }
        refreshFocus()
    }

    private func refreshFocus() {
        guard let application else { return }
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(
            application, kAXFocusedUIElementAttribute as CFString, &value
        )
        // A timeout is not evidence of blur; preserve dismissal until a real
        // focus transition is observed or the next trigger resolves the field.
        guard result == .success || result == .noValue else { return }
        let focused = value.flatMap { value -> AXUIElement? in
            guard CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
            return unsafeDowncast(value, to: AXUIElement.self)
        }
        session.focusChanged(to: focused.map { InputID(element: $0) })
    }

    private func stopObserving() {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
        application = nil
        observedPID = nil
    }

    isolated deinit {
        stopObserving()
    }
}
