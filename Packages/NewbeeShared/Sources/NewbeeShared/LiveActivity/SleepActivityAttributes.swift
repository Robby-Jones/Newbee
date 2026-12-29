import Foundation
import NewbeeKit
#if canImport(ActivityKit)
import ActivityKit
#endif

/// The sleep timer's own Live Activity, next to the feeding one so the time since the last feed
/// stays visible while the baby sleeps (docs/LIVE_ACTIVITIES.md §11).
///
/// `ContentState` carries only dates, so the system ticks the timer with no updates from the app.
public struct SleepActivityAttributes: Codable, Hashable, Sendable {
    public init() {}

    public struct ContentState: Codable, Hashable, Sendable {
        /// The sleep the "Woke up" button ends.
        public var sleepID: UUID
        public var startedAt: Date
        /// When the wake-up reminder fires; `nil` with the reminder off.
        public var remindAt: Date?
        /// The Lock Screen card's color, as in `FeedingActivityAttributes.ContentState`.
        public var theme: NBTheme?
        public var cardColor: LiveActivityColor?

        public init(
            sleepID: UUID, startedAt: Date, remindAt: Date? = nil, theme: NBTheme? = nil, cardColor: LiveActivityColor? = nil
        ) {
            self.sleepID = sleepID
            self.startedAt = startedAt
            self.remindAt = remindAt
            self.theme = theme
            self.cardColor = cardColor
        }

        /// Whether the card says "Time to wake up". `isStale` counts because the content goes
        /// stale exactly at `remindAt`, which is what makes iOS redraw it then.
        public func isTimeToWakeUp(isStale: Bool, now: Date = .now) -> Bool {
            guard let remindAt else { return false }
            return isStale || now >= remindAt
        }
    }
}

/// `ActivityContent.relevanceScore` for each of Newbee's Live Activities. The highest one gets the
/// Dynamic Island and the top spot on the Lock Screen. Without scores iOS shows whichever started
/// first, so the since-last-feed count would hide a sleep timer started after it.
public enum LiveActivityRelevance {
    public static let feeding: Double = 100
    public static let sleeping: Double = 75
    public static let sinceLastFeed: Double = 50
}

extension FeedingActivityAttributes.ContentState {
    public var relevanceScore: Double {
        status == .ended ? LiveActivityRelevance.sinceLastFeed : LiveActivityRelevance.feeding
    }
}

#if canImport(ActivityKit)
extension SleepActivityAttributes: ActivityAttributes {}
#endif
