import Foundation
import NewbeeKit
#if canImport(ActivityKit)
import ActivityKit
#endif

/// Live Activity model shared by the app (which starts and updates activities) and the widget
/// extension (which renders them). See docs/LIVE_ACTIVITIES.md §2.
///
/// Static properties identify the session; `ContentState` carries only timestamps and
/// accumulated durations, so the system can render a ticking timer with no updates from the app.
///
/// The struct itself is platform-independent so the mapping and planning logic can be unit tested
/// on Linux; the `ActivityAttributes` conformance is added below where ActivityKit exists.
public struct FeedingActivityAttributes: Codable, Hashable, Sendable {
    public var sessionID: UUID
    public var babyName: String
    public var schemaVersion: Int

    public init(sessionID: UUID, babyName: String, schemaVersion: Int = 1) {
        self.sessionID = sessionID
        self.babyName = babyName
        self.schemaVersion = schemaVersion
    }

    public struct ContentState: Codable, Hashable, Sendable {
        public enum Status: String, Codable, Hashable, Sendable {
            case active
            case paused
            /// No feed is running. The activity counts up the time since the latest feed ended
            /// (`pausedAt`). For a breastfeed it still carries the side times; for a bottle,
            /// `lastBottle` is set and the side times are zero.
            case ended
        }

        public var status: Status
        /// The running side, or the last side used while paused or ended.
        public var currentSide: Side
        public var sessionStart: Date
        /// Start of the running segment; `nil` when paused or ended.
        public var currentSegmentStart: Date?
        /// Time on each side from closed segments only.
        public var leftAccumulated: TimeInterval
        public var rightAccumulated: TimeInterval
        public var pausedAt: Date?
        /// Mirrors `SessionSnapshot.revision`.
        public var revision: Int
        /// The session this content describes. Set by `init(snapshot:)`; it differs from
        /// `FeedingActivityAttributes.sessionID` when an activity is carried over to another feed
        /// (since-last-feed after the newest feed was deleted, or a feed started from the Lock
        /// Screen when a new activity couldn't be requested). `nil` in content from older builds.
        public var sessionID: UUID?
        /// The amount, while counting from a bottle (then `sessionID` is the bottle's id).
        /// `nil` otherwise, and in content from older builds.
        public var lastBottle: BottleAmount?
        /// Settings' "Count from": the since-last-feed count runs from the last feed's start
        /// (`.start`) or end. `nil` means the end (and is what older builds sent).
        public var countFrom: ReminderSettings.Basis?
        /// The app's color theme: the Lock Screen card is tinted in the theme's color unless the
        /// parent picked another (`cardColor`). `nil` means
        /// the standard theme (and is what older builds sent).
        public var theme: NBTheme?
        /// Settings → Appearance → Live Activity, when the parent picked a card apart from the
        /// theme. `nil` means "Match app theme" (`theme` decides), and is what older builds sent.
        public var cardColor: LiveActivityColor?
        /// Settings' "Suggested starting side", while no feed is running. `nil` means the other
        /// side from `currentSide` (the default, and what older builds sent).
        public var suggestedSide: Side?
        /// Settings' island icon, beside the count in the minimized Dynamic Island once a feed has
        /// ended. `nil` means the bee (the default, and what older builds sent).
        public var islandIcon: IslandIcon?

        public init(
            status: Status,
            currentSide: Side,
            sessionStart: Date,
            currentSegmentStart: Date?,
            leftAccumulated: TimeInterval,
            rightAccumulated: TimeInterval,
            pausedAt: Date?,
            revision: Int,
            sessionID: UUID? = nil,
            lastBottle: BottleAmount? = nil,
            countFrom: ReminderSettings.Basis? = nil,
            theme: NBTheme? = nil,
            cardColor: LiveActivityColor? = nil,
            suggestedSide: Side? = nil,
            islandIcon: IslandIcon? = nil
        ) {
            self.status = status
            self.currentSide = currentSide
            self.sessionStart = sessionStart
            self.currentSegmentStart = currentSegmentStart
            self.leftAccumulated = leftAccumulated
            self.rightAccumulated = rightAccumulated
            self.pausedAt = pausedAt
            self.revision = revision
            self.sessionID = sessionID
            self.lastBottle = lastBottle
            self.countFrom = countFrom
            self.theme = theme
            self.cardColor = cardColor
            self.suggestedSide = suggestedSide
            self.islandIcon = islandIcon
        }

        /// The side to offer for the next feed, as the app suggests it.
        public var suggestedNextSide: Side {
            suggestedSide ?? currentSide.opposite
        }

        public func accumulated(on side: Side) -> TimeInterval {
            side == .left ? leftAccumulated : rightAccumulated
        }

        /// A start date that, fed to a counting-up `Text(timerInterval:)`, shows the running
        /// side's total time including its earlier segments.
        public var runningSideTimerStart: Date? {
            currentSegmentStart?.addingTimeInterval(-accumulated(on: currentSide))
        }

        /// When the last feed ended, while no feed is running: the start of the since-last-feed count.
        public var lastFeedEndedAt: Date? {
            status == .ended ? pausedAt : nil
        }

        /// What the since-last-feed count runs from, while no feed is running: the last feed's
        /// start or end, per `countFrom`.
        public var sinceLastFeedStart: Date? {
            guard status == .ended else { return nil }
            return countFrom == .start ? sessionStart : pausedAt
        }

        /// A start date that shows the session's total feeding time when counting up.
        public var runningTotalTimerStart: Date? {
            currentSegmentStart?.addingTimeInterval(-(leftAccumulated + rightAccumulated))
        }
    }
}

/// Links into the app from the Live Activity and the Home Screen widget.
public enum NewbeeLink {
    /// Opens the app on Home.
    public static let home = URL(string: "newbee://home")!
    /// Opens the app on the feeding timer (the widget while a feed is running).
    public static let timer = URL(string: "newbee://timer")!
    /// Opens the app on the Log Bottle sheet (the widget's Bottle button).
    public static let logBottle = URL(string: "newbee://bottle")!

    /// Opens the app with a breastfeed timing on `side` (the widget's Left and Right buttons).
    /// During a feed it switches to that side, or just shows the timer if it's already running.
    public static func startFeed(on side: Side) -> URL {
        URL(string: "newbee://start?side=\(side.rawValue)")!
    }

    /// Opens the app on the timer and pauses the feed `sessionID` (the widget's running side).
    public static func pauseFeed(_ sessionID: UUID) -> URL {
        URL(string: "newbee://pause?session=\(sessionID.uuidString)")!
    }

    /// Opens the app on the timer and ends the feed `sessionID`, showing its summary (the
    /// widget's End).
    public static func endFeed(_ sessionID: UUID) -> URL {
        URL(string: "newbee://end?session=\(sessionID.uuidString)")!
    }

    /// Where a link leads.
    public enum Destination: Hashable, Sendable {
        case home
        case timer
        case logBottle
        case startFeed(Side)
        case pauseFeed(UUID)
        case endFeed(UUID)
    }

    /// The destination of a `newbee://` link, or `nil` for any other URL.
    public static func destination(of url: URL) -> Destination? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme == "newbee" else { return nil }
        switch components.host {
        case "home": return .home
        case "timer": return .timer
        case "bottle": return .logBottle
        case "start":
            let value = components.queryItems?.first(where: { $0.name == "side" })?.value
            guard let value, let side = Side(rawValue: value) else { return .timer }
            return .startFeed(side)
        case "pause", "end":
            // A link that names no feed only shows the timer, so it can't touch another feed.
            let value = components.queryItems?.first(where: { $0.name == "session" })?.value
            guard let value, let id = UUID(uuidString: value) else { return .timer }
            return components.host == "pause" ? .pauseFeed(id) : .endFeed(id)
        default: return nil
        }
    }
}

#if canImport(ActivityKit)
extension FeedingActivityAttributes: ActivityAttributes {}
#endif
