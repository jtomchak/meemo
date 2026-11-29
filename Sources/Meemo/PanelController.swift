import AppKit
import ApplicationServices
import os
import SwiftUI
import MeemoCore

private let log = Logger(subsystem: "com.meemo.emoji", category: "panel")

/// The non-activating picker panel. It never becomes the key window of the
/// active app; all keyboard input is routed through the global event tap,
/// so the target application keeps focus (which is what makes direct AX
/// insertion work).
@MainActor
final class PanelController: NSObject {
    static let columns = 8

    let store: EmojiStore
    var onVisibilityChange: ((Bool) -> Void)?
    var onEscape: (() -> Void)?

    private var panel: NSPanel!
    private var outsideClickMonitor: Any?

    init(store: EmojiStore) {
        self.store = store
        super.init()

        let actions = PickerActions(
            close: { [weak self] in self?.close() },
            insert: { [weak self] char in self?.insert(char) }
        )
        let view = EmojiPickerView(store: store, actions: actions)

        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.contentView = NSHostingView(rootView: view)
        panel.setContentSize(EmojiPickerView.size)
        self.panel = panel
    }

    // MARK: Presentation

    func presentNearCaret() {
        Task { @MainActor in
            let caret = await CaretFetcher.caretRect()
            show(near: caret)
        }
    }

    func presentNearMouse() {
        show(near: nil)
    }

    private func show(near caretRect: CGRect?) {
        if panel.isVisible { close() }
        store.resetPickerState()
        position(near: caretRect)
        panel.orderFrontRegardless()
        log.info("panel shown at \(self.panel.frame.origin.x, privacy: .public),\(self.panel.frame.origin.y, privacy: .public)")
        onVisibilityChange?(true)
        installOutsideClickMonitor()
    }

    var isPanelVisible: Bool { panel.isVisible }

    func close() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        store.resetPickerState()
        removeOutsideClickMonitor()
        onVisibilityChange?(false)
    }

    func closeIfVisible() {
        close()
    }

    // MARK: Insertion

    func insert(_ baseChar: String) {
        let target = store.applySkinTone(to: baseChar)
        store.bump(baseChar)
        close()
        log.info("inserting \(baseChar, privacy: .public) -> \(target, privacy: .public)")
        Task.detached(priority: .userInitiated) {
            await Insertion.insert(target)
        }
    }

    private func insertSelected() {
        let results = store.currentResults
        guard store.selectedOffset >= 0, store.selectedOffset < results.count else { return }
        insert(results[store.selectedOffset].c)
    }

    // MARK: Keyboard routing (events arrive via the global tap)

    func handleKeyEvent(keyCode: CGKeyCode, characters: String) {
        guard panel.isVisible else { return }
        switch keyCode {
        case 53:   // escape
            onEscape?()
            close()
        case 36, 76:   // return / keypad return
            insertSelected()
        case 123:   // left
            store.moveSelection(-1)
        case 124:   // right
            store.moveSelection(1)
        case 125:   // down
            store.moveSelection(-Self.columns)
        case 126:   // up
            store.moveSelection(Self.columns)
        case 51:   // backspace
            if store.query.isEmpty { close() } else { store.query.removeLast() }
        case 48:   // tab
            if store.query.isEmpty {
                let total = store.dataset.groups.count + 1
                store.categoryIndex = (store.categoryIndex + 1) % total
            }
        default:
            if let first = characters.first, first != "\r", first != "\t", first != "\n" {
                store.query.append(first)
            }
        }
    }

    // MARK: Positioning

    private func position(near caretRect: CGRect?) {
        let size = panel.frame.size
        var anchor = NSEvent.mouseLocation  // bottom-left screen coords
        if let caret = caretRect {
            // AX coordinates are top-left origin; flip for AppKit.
            let screenMaxY = NSScreen.screens.map(\.frame.maxY).max() ?? 2000
            anchor = CGPoint(x: caret.midX, y: screenMaxY - caret.maxY)
        }
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(anchor) })
            ?? NSScreen.main else { return }
        let visible = screen.visibleFrame

        var origin = CGPoint(x: anchor.x - 40, y: anchor.y + 14)
        if origin.y + size.height > visible.maxY {
            origin.y = anchor.y - size.height - 14
        }
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
        origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8)
        panel.setFrameOrigin(origin)
    }

    // MARK: Dismissal on outside click

    private func installOutsideClickMonitor() {
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
            [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.panel.isVisible else { return }
                let location = NSEvent.mouseLocation
                if !self.panel.frame.insetBy(dx: -4, dy: -4).contains(location) {
                    self.close()
                }
            }
        }
    }

    private func removeOutsideClickMonitor() {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
    }
}

/// Locates the text caret via Accessibility so the panel can appear next to it.
/// AX calls can block on a slow app, so we race against a timeout and fall
/// back to the mouse location.
enum CaretFetcher {
    static func caretRect() async -> CGRect? {
        final class ResultBox: @unchecked Sendable { var value: CGRect? }
        let box = ResultBox()
        let task = Task.detached(priority: .userInitiated) { box.value = axCaretRect() }
        let deadline = Date().addingTimeInterval(0.3)
        while Date() < deadline {
            if let value = box.value {
                task.cancel()
                return value
            }
            try? await Task.sleep(for: .milliseconds(10))
        }
        task.cancel()
        return box.value
    }

    static func axCaretRect() -> CGRect? {
        let systemWide = AXUIElementCreateSystemWide()

        var focusedValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            systemWide, kAXFocusedUIElementAttribute as CFString, &focusedValue
        ) == .success, let focusedRef = focusedValue else { return nil }
        let focused = focusedRef as! AXUIElement

        var rangeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            focused, kAXSelectedTextRangeAttribute as CFString, &rangeValue
        ) == .success, let rangeRef = rangeValue else { return nil }

        let rangeAXValue = unsafeDowncast(rangeRef, to: AXValue.self)
        var range = CFRange(location: 0, length: 0)
        guard AXValueGetValue(rangeAXValue, .cfRange, &range) else { return nil }

        var axRange = range
        guard let axRangeValue = AXValueCreate(.cfRange, &axRange) else { return nil }

        var boundsValue: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            focused, kAXBoundsForRangeParameterizedAttribute as CFString, axRangeValue, &boundsValue
        ) == .success, let boundsRef = boundsValue else { return nil }
        let bounds = unsafeDowncast(boundsRef, to: AXValue.self)

        var rect = CGRect.zero
        guard AXValueGetValue(bounds, .cgRect, &rect) else { return nil }
        return rect
    }
}
