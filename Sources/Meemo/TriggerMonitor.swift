@preconcurrency import ApplicationServices
import CoreGraphics
import Foundation
import MeemoCore
import os

private let log = Logger(subsystem: "com.meemo.emoji", category: "monitor")

/// Global key listener built on a CGEventTap — the same mechanism Rocket uses.
///
/// - While the picker is hidden: swallows the trigger character (default ":")
///   and opens the panel.
/// - While the picker is visible: routes every unmodified keyDown to the panel
///   and swallows it, so the target app never receives stray keystrokes and its
///   AX text focus stays intact for direct insertion.
final class TriggerMonitor: @unchecked Sendable {
    final class Box: @unchecked Sendable {
        let inputFocus: InputFocusTracker
        let lock = NSLock()
        var trigger: String = ":"
        var panelVisible = false
        var frontmostIsSelf = false
        var frontmostBundleID: String?
        var suppressedBundleIDs: Set<String> = []
        var selfTest = false
        // One character only, used when the app exposes no AX caret context.
        var lastTypedCharacter: String?
        var tap: CFMachPort?
        var onTrigger: (@Sendable @MainActor () -> Void)?
        var onKey: (@Sendable @MainActor (CGKeyCode, String) -> Void)?

        init(inputFocus: InputFocusTracker) {
            self.inputFocus = inputFocus
        }
    }

    private let box: Box

    @MainActor
    init() {
        box = Box(inputFocus: InputFocusTracker())
    }

    @MainActor
    func dismissCurrentInput() {
        box.inputFocus.dismissCurrentInput()
    }

    func setTrigger(_ string: String) {
        box.lock.lock(); box.trigger = string; box.lock.unlock()
    }

    func setPanelVisible(_ visible: Bool) {
        box.lock.lock()
        box.panelVisible = visible
        box.lastTypedCharacter = nil
        box.lock.unlock()
    }

    func setFrontmostIsSelf(_ isSelf: Bool) {
        box.lock.lock(); box.frontmostIsSelf = isSelf; box.lock.unlock()
    }

    /// Frontmost app bundle ID, used to decide whether the trigger is suppressed.
    func setFrontmostBundleID(_ bundleID: String?) {
        box.lock.lock()
        let changed = box.frontmostBundleID != bundleID
        if changed { box.lastTypedCharacter = nil }
        box.frontmostBundleID = bundleID
        box.lock.unlock()
        if changed {
            MainActor.assumeIsolated { box.inputFocus.endSession() }
        }
    }

    func setSuppressedBundleIDs(_ bundleIDs: Set<String>) {
        box.lock.lock(); box.suppressedBundleIDs = bundleIDs; box.lock.unlock()
    }

    /// Bypasses the "don't trigger in our own app" guard during self-test.
    func setSelfTest(_ enabled: Bool) {
        box.lock.lock(); box.selfTest = enabled; box.lock.unlock()
    }

    var onTrigger: (@Sendable @MainActor () -> Void)? {
        didSet { box.lock.lock(); box.onTrigger = onTrigger; box.lock.unlock() }
    }

    var onKey: (@Sendable @MainActor (CGKeyCode, String) -> Void)? {
        didSet { box.lock.lock(); box.onKey = onKey; box.lock.unlock() }
    }

    /// Prompts for Accessibility permission if needed, then installs the tap.
    /// Retries every few seconds until permission is granted.
    func start() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        installTapOrPoll()
    }

    private func installTapOrPoll() {
        if installTap() { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            self?.installTapOrPoll()
        }
    }

    /// Current state, surfaced via the `meemo://status` hook for verification.
    var isTapInstalled: Bool {
        box.lock.lock(); defer { box.lock.unlock() }
        return box.tap != nil
    }

    func logStatus() {
        let trusted = AXIsProcessTrusted()
        let installed = isTapInstalled
        box.lock.lock()
        let trigger = box.trigger
        let frontmost = box.frontmostBundleID ?? "(none)"
        let suppressedCount = box.suppressedBundleIDs.count
        box.lock.unlock()
        log.info("status: accessibility trusted=\(trusted, privacy: .public), tap installed=\(installed, privacy: .public), trigger=\(trigger, privacy: .public), frontmost=\(frontmost, privacy: .public), suppressed apps=\(suppressedCount, privacy: .public)")
        if trusted && !installed {
            log.error("trusted but tap missing — CGEvent.tapCreate failed")
        }
    }

    private func installTap() -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let types: [CGEventType] = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { proxy, type, event, userInfo in
                TriggerMonitor.handle(proxy, type, event, userInfo)
            },
            userInfo: Unmanaged.passUnretained(box).toOpaque()
        ) else { return false }

        box.lock.lock(); box.tap = tap; box.lock.unlock()
        if let source = CFMachPortCreateRunLoopSource(nil, tap, 0) {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
        CGEvent.tapEnable(tap: tap, enable: true)
        log.info("event tap installed")
        return true
    }

    private static func handle(
        _ proxy: CGEventTapProxy,
        _ type: CGEventType,
        _ event: CGEvent,
        _ userInfo: UnsafeMutableRawPointer?
    ) -> Unmanaged<CGEvent>? {
        let box = Unmanaged<Box>.fromOpaque(userInfo!).takeUnretainedValue()

        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            box.lock.lock(); let tap = box.tap; box.lock.unlock()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return nil
        }
        guard type == .keyDown else {
            box.lock.lock()
            box.lastTypedCharacter = nil
            box.lock.unlock()
            return Unmanaged.passUnretained(event)
        }

        box.lock.lock()
        let panelVisible = box.panelVisible
        let frontmostIsSelf = box.frontmostIsSelf
        let frontmostSuppressed = box.suppressedBundleIDs.contains(box.frontmostBundleID ?? "")
        let selfTest = box.selfTest
        let trigger = box.trigger
        let onTrigger = box.onTrigger
        let onKey = box.onKey
        box.lock.unlock()

        let flags = event.flags
        let hasModifiers = flags.contains(.maskCommand)
            || flags.contains(.maskControl)
            || flags.contains(.maskAlternate)

        var chars = [UniChar](repeating: 0, count: 8)
        var length = 0
        event.keyboardGetUnicodeString(
            maxStringLength: chars.count, actualStringLength: &length, unicodeString: &chars
        )
        let string = length > 0 ? String(decoding: chars.prefix(length), as: UTF16.self) : ""
        let code = CGKeyCode(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))

        box.lock.lock()
        let precedingTypedCharacter = box.lastTypedCharacter
        if !panelVisible {
            // Editing, navigation, and shortcuts invalidate the typing fallback;
            // AX will supply the actual prefix on the next candidate colon.
            let editingKeys: Set<CGKeyCode> = [51, 53, 115, 116, 117, 119, 121, 123, 124, 125, 126]
            if hasModifiers || editingKeys.contains(code) {
                box.lastTypedCharacter = nil
            } else if let last = string.last {
                box.lastTypedCharacter = String(last)
            }
        }
        box.lock.unlock()

        if selfTest {
            log.info("selftest: tap saw keydown chars='\(string, privacy: .public)' visible=\(panelVisible, privacy: .public) frontSelf=\(frontmostIsSelf, privacy: .public)")
        }

        if panelVisible {
            // Pass through shortcuts (cmd-tab, cmd-v, ...) but swallow plain keys.
            if hasModifiers { return Unmanaged.passUnretained(event) }
            guard let onKey else { return Unmanaged.passUnretained(event) }
            if selfTest {
                log.info("selftest: routed key code=\(code, privacy: .public) chars='\(string, privacy: .public)'")
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { onKey(code, string) } }
            return nil
        }

        guard !frontmostIsSelf || selfTest,
              !frontmostSuppressed,
              !hasModifiers,
              !trigger.isEmpty,
              string == trigger,
              let onTrigger else {
            if selfTest && string == trigger {
                log.error("selftest: trigger seen but NOT swallowed (frontSelf=\(frontmostIsSelf, privacy: .public), suppressed=\(frontmostSuppressed, privacy: .public), hasModifiers=\(hasModifiers, privacy: .public), onTrigger=\(onTrigger != nil, privacy: .public))")
            }
            return Unmanaged.passUnretained(event)
        }
        guard MainActor.assumeIsolated({ box.inputFocus.allowsInvocation() }) else {
            return Unmanaged.passUnretained(event)
        }
        if trigger == ":" {
            let prefix = TriggerCaretContext.prefixBeforeSelection() ?? precedingTypedCharacter
            guard TriggerBoundary.allowsInvocation(after: prefix) else {
                // Pass the original event through, without injecting/replaying
                // anything. Times and word-ending colons remain ordinary text.
                return Unmanaged.passUnretained(event)
            }
        }
        if selfTest {
            log.info("selftest: trigger ':' swallowed")
        }
        DispatchQueue.main.async { MainActor.assumeIsolated { onTrigger() } }
        return nil  // swallow the trigger character
    }
}
