/// Colons in words and numbers are ordinary text, not emoji commands.
public enum TriggerBoundary {
    public static func allowsInvocation(after prefix: String?) -> Bool {
        guard let character = prefix?.last else { return true }
        return !character.isLetter && !character.isNumber
    }
}
