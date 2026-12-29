import AppIntents
import Foundation
import NewbeeShared
import os

/// "Woke up" on the sleep Live Activity: ends the sleep and saves it. Like the feeding intents it
/// is compiled into both targets and always performs in the app's process.
struct WakeUpIntent: LiveActivityIntent {
    static var title: LocalizedStringResource { "Woke Up" }
    static var isDiscoverable: Bool { false }
    /// Runs from a locked Lock Screen without asking for Face ID or the passcode.
    static var authenticationPolicy: IntentAuthenticationPolicy { .alwaysAllowed }

    @Parameter(title: "Sleep") var sleepID: String

    private static let logger = Logger(subsystem: "Newbee", category: "LiveActivityIntent")

    init() {}

    init(sleepID: UUID) {
        self.sleepID = sleepID.uuidString
    }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: sleepID) {
            if await !SleepActivityIntentRouter.wakeUp(sleepID: id) {
                Self.logger.fault("No SleepActivityCommandHandling registered; wake-up dropped")
            }
        } else {
            Self.logger.error("Ignoring a wake-up with a malformed sleep id")
        }
        return .result()
    }
}
