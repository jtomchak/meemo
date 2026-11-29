/// Escape dismissal belongs to one continuous focus session, not to an app
/// or a permanent blacklist of input fields.
public struct InputFocusSession<InputID: Equatable & Sendable>: Sendable {
    private var input: InputID?
    public private(set) var isSuppressed = false

    public init() {}

    public mutating func focusChanged(to next: InputID?) {
        guard next != input else { return }
        input = next
        isSuppressed = false
    }

    public mutating func dismiss() {
        guard input != nil else { return }
        isSuppressed = true
    }

    public mutating func end() {
        input = nil
        isSuppressed = false
    }
}
