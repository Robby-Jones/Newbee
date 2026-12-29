import Foundation

/// Implemented in the app by `AppDependencies`. Ends the sleep and saves it, then updates the Live
/// Activity and the reminder before returning. A `sleepID` that isn't running any more changes
/// nothing, so a double tap is harmless.
@MainActor
public protocol SleepActivityCommandHandling: AnyObject {
    func wakeUp(sleepID: UUID) async
}

/// Connects the "Woke up" button on the sleep Live Activity to the app, the way
/// `LiveActivityIntentRouter` does for feeding.
@MainActor
public enum SleepActivityIntentRouter {
    private static weak var handler: (any SleepActivityCommandHandling)?

    public static func register(_ handler: any SleepActivityCommandHandling) {
        self.handler = handler
    }

    /// The registered handler, for wiring tests.
    public static var registeredHandler: (any SleepActivityCommandHandling)? { handler }

    /// Returns `false` if no handler was registered (a wiring bug).
    @discardableResult
    public static func wakeUp(sleepID: UUID) async -> Bool {
        guard let handler else { return false }
        await handler.wakeUp(sleepID: sleepID)
        return true
    }
}
