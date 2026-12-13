/// Invalidates delayed animation completions when a newer open or close
/// request takes over the panel.
struct PanelTransitionGate {
    private(set) var currentToken: UInt64 = 0

    @discardableResult
    mutating func begin() -> UInt64 {
        currentToken &+= 1
        return currentToken
    }

    func isCurrent(_ token: UInt64) -> Bool {
        token == currentToken
    }
}
