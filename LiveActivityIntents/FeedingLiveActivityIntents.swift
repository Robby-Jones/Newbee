// Compiled into BOTH the app and the widget extension (see project.yml):
// - the extension needs the types to build `Button(intent:)` in the Live Activity,
// - the app needs them because `LiveActivityIntent.perform()` runs in the app's process.
// `perform()` only forwards to `LiveActivityIntentRouter`, which the app wires to the single
// `FeedingSessionManager`. There is no timing logic here (docs/LIVE_ACTIVITIES.md §4).
//
// Every intent sets `authenticationPolicy = .alwaysAllowed` so the buttons work without unlocking
// the phone. The app process that performs them can then run while the phone is locked, so the
// store it reads is kept readable after first unlock (`PersistenceController.storeURL()`).

import AppIntents
import Foundation
import NewbeeKit
import NewbeeShared
import os

/// A breast side as an App Intents parameter.
enum IntentSide: String, AppEnum {
    case left
    case right

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Side" }
    static var caseDisplayRepresentations: [IntentSide: DisplayRepresentation] {
        [.left: "Left", .right: "Right"]
    }

    init(_ side: Side) {
        self = side == .left ? .left : .right
    }

    var side: Side { self == .left ? .left : .right }
}

/// "Switch to <side>" from the Lock Screen or Dynamic Island. From paused, it resumes on that side.
/// Carries a target side, not a toggle, so a double tap can't flip it back.
struct SwitchFeedingSideIntent: LiveActivityIntent {
    static var title: LocalizedStringResource { "Switch Feeding Side" }
    static var isDiscoverable: Bool { false }
    /// Runs from a locked Lock Screen without asking for Face ID or the passcode.
    static var authenticationPolicy: IntentAuthenticationPolicy { .alwaysAllowed }

    @Parameter(title: "Session") var sessionID: String
    @Parameter(title: "Side") var side: IntentSide

    init() {}

    init(sessionID: UUID, side: Side) {
        self.sessionID = sessionID.uuidString
        self.side = IntentSide(side)
    }

    func perform() async throws -> some IntentResult {
        await LiveActivityIntentRunner.run(.switchTo(side.side), sessionID: sessionID)
        return .result()
    }
}

/// Pauses the running feed. A no-op if already paused.
struct PauseFeedingIntent: LiveActivityIntent {
    static var title: LocalizedStringResource { "Pause Feeding" }
    static var isDiscoverable: Bool { false }
    /// Runs from a locked Lock Screen without asking for Face ID or the passcode.
    static var authenticationPolicy: IntentAuthenticationPolicy { .alwaysAllowed }

    @Parameter(title: "Session") var sessionID: String

    init() {}

    init(sessionID: UUID) {
        self.sessionID = sessionID.uuidString
    }

    func perform() async throws -> some IntentResult {
        await LiveActivityIntentRunner.run(.pause, sessionID: sessionID)
        return .result()
    }
}

/// Resumes on the last side. A no-op if already running.
struct ResumeFeedingIntent: LiveActivityIntent {
    static var title: LocalizedStringResource { "Resume Feeding" }
    static var isDiscoverable: Bool { false }
    /// Runs from a locked Lock Screen without asking for Face ID or the passcode.
    static var authenticationPolicy: IntentAuthenticationPolicy { .alwaysAllowed }

    @Parameter(title: "Session") var sessionID: String

    init() {}

    init(sessionID: UUID) {
        self.sessionID = sessionID.uuidString
    }

    func perform() async throws -> some IntentResult {
        await LiveActivityIntentRunner.run(.resume, sessionID: sessionID)
        return .result()
    }
}

/// Ends the feed. The same activity then counts the time since this feed ended.
struct EndFeedingIntent: LiveActivityIntent {
    static var title: LocalizedStringResource { "End Feeding" }
    static var isDiscoverable: Bool { false }
    /// Runs from a locked Lock Screen without asking for Face ID or the passcode.
    static var authenticationPolicy: IntentAuthenticationPolicy { .alwaysAllowed }

    @Parameter(title: "Session") var sessionID: String

    init() {}

    init(sessionID: UUID) {
        self.sessionID = sessionID.uuidString
    }

    func perform() async throws -> some IntentResult {
        await LiveActivityIntentRunner.run(.end, sessionID: sessionID)
        return .result()
    }
}

/// What a Home Screen widget button does, as an App Intents parameter (`WidgetFeedingCommand`).
enum WidgetFeedingAction: String, AppEnum {
    /// Left or Right: start a feed on that side, or switch to it (resume on it when paused).
    case feed
    case pause
    case end

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Feeding action" }
    static var caseDisplayRepresentations: [WidgetFeedingAction: DisplayRepresentation] {
        [.feed: "Feed", .pause: "Pause", .end: "End"]
    }
}

/// A Home Screen widget button: Left, Right, pause (the running side) or End. Works without
/// opening the app: a `LiveActivityIntent`, so iOS runs `perform()` in the app's process (in the
/// background), where the session manager lives, and it may start the Live Activity from there.
///
/// Unlike the Live Activity's intents it returns as soon as the change is saved and the widget's
/// summary is written: WidgetKit redraws the widget only after `perform()` returns, so waiting
/// for the reminders and the Live Activity too made a tap take seconds to show. Those finish in
/// the background (`FeedingSessionManager.handleWidgetCommand`).
struct WidgetFeedingIntent: LiveActivityIntent {
    static var title: LocalizedStringResource { "Feeding Widget Button" }
    static var isDiscoverable: Bool { false }
    static var authenticationPolicy: IntentAuthenticationPolicy { .alwaysAllowed }

    @Parameter(title: "Action") var action: WidgetFeedingAction
    @Parameter(title: "Side") var side: IntentSide
    /// The feed the button was drawn for (pause and End); empty for Left and Right.
    @Parameter(title: "Session") var sessionID: String

    init() {}

    /// Left or Right.
    init(feedOn side: Side) {
        self.action = .feed
        self.side = IntentSide(side)
        self.sessionID = ""
    }

    /// Pause or End feed `sessionID`.
    init(_ action: WidgetFeedingAction, sessionID: UUID) {
        self.action = action
        self.side = .left
        self.sessionID = sessionID.uuidString
    }

    var command: WidgetFeedingCommand? {
        switch action {
        case .feed: return .feed(side.side)
        case .pause: return UUID(uuidString: sessionID).map { .pause(sessionID: $0) }
        case .end: return UUID(uuidString: sessionID).map { .end(sessionID: $0) }
        }
    }

    func perform() async throws -> some IntentResult {
        await LiveActivityIntentRunner.runWidget(command)
        return .result()
    }
}

enum LiveActivityIntentRunner {
    private static let logger = Logger(subsystem: "Newbee", category: "LiveActivityIntent")

    /// Never throws: a failed button press should leave the activity as it was, not show an error
    /// on the Lock Screen. The session manager re-syncs the activity in every case.
    @MainActor
    static func run(_ command: LiveActivityCommand, sessionID: String) async {
        guard let id = UUID(uuidString: sessionID) else {
            logger.error("Ignoring \(String(describing: command)) with malformed session id")
            return
        }
        let handled = await LiveActivityIntentRouter.route(command, sessionID: id)
        if !handled {
            logger.fault("No LiveActivityCommandHandling registered; \(String(describing: command)) dropped")
        }
    }

    @MainActor
    static func runWidget(_ command: WidgetFeedingCommand?) async {
        guard let command else {
            logger.error("Ignoring a widget button with a malformed session id")
            return
        }
        if !(await LiveActivityIntentRouter.routeWidget(command)) {
            logger.fault("No LiveActivityCommandHandling registered; widget \(String(describing: command)) dropped")
        }
    }
}
