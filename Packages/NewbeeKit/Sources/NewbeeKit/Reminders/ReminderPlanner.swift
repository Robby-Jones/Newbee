import Foundation

/// Hours during which "feed due" reminders wait until morning (docs/UX_SPEC.md §3.10).
///
/// Stored as minutes after local midnight. `start > end` wraps past midnight (22:00–06:00);
/// `start == end` means no quiet time.
public struct QuietHours: Codable, Sendable, Hashable {
    public var startMinute: Int
    public var endMinute: Int

    public init(startMinute: Int, endMinute: Int) {
        self.startMinute = Self.clamp(startMinute)
        self.endMinute = Self.clamp(endMinute)
    }

    /// 22:00 to 06:00.
    public static let overnight = QuietHours(startMinute: 22 * 60, endMinute: 6 * 60)

    public func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        guard startMinute != endMinute else { return false }
        let minute = Self.minuteOfDay(date, calendar: calendar)
        if startMinute < endMinute {
            return minute >= startMinute && minute < endMinute
        }
        return minute >= startMinute || minute < endMinute
    }

    /// When the quiet time containing `date` ends, or `date` itself if it isn't quiet.
    public func end(after date: Date, calendar: Calendar = .current) -> Date {
        guard contains(date, calendar: calendar) else { return date }
        let dayStart = calendar.startOfDay(for: date)
        let minute = Self.minuteOfDay(date, calendar: calendar)
        // Before `endMinute` today: it ends today. Otherwise (the evening part of a wrapping
        // window) it ends tomorrow.
        let dayOffset = minute < endMinute ? 0 : 1
        guard let day = calendar.date(byAdding: .day, value: dayOffset, to: dayStart),
              let end = calendar.date(bySettingHour: endMinute / 60, minute: endMinute % 60, second: 0, of: day)
        else { return date }
        return end
    }

    static func minuteOfDay(_ date: Date, calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    private static func clamp(_ minute: Int) -> Int {
        ((minute % 1440) + 1440) % 1440
    }
}

/// What the parent chose in Settings → Reminders. Reminders are opt-in and non-prescriptive.
public struct ReminderSettings: Codable, Sendable, Hashable {
    /// Which moment of the last feed the "feed due" interval counts from.
    public enum Basis: String, Codable, Sendable, CaseIterable, Hashable {
        /// Start to start, the interval clinicians usually mean.
        case start
        /// From when the last feed ended.
        case end
    }

    /// "Feed due" reminder on or off.
    public var isEnabled: Bool
    /// How long after the last feed to remind.
    public var interval: TimeInterval
    public var basis: Basis
    /// `nil` when quiet hours are off.
    public var quietHours: QuietHours?
    /// The "Still feeding?" safety notice for a timer that may have been forgotten.
    public var stillFeedingEnabled: Bool
    /// How long one side (or a pause) runs before "Still feeding?".
    public var stillFeedingThreshold: TimeInterval

    public init(
        isEnabled: Bool = false,
        interval: TimeInterval = 3 * 3600,
        basis: Basis = .start,
        quietHours: QuietHours? = nil,
        stillFeedingEnabled: Bool = true,
        stillFeedingThreshold: TimeInterval = 45 * 60
    ) {
        self.isEnabled = isEnabled
        self.interval = interval
        self.basis = basis
        self.quietHours = quietHours
        self.stillFeedingEnabled = stillFeedingEnabled
        self.stillFeedingThreshold = stillFeedingThreshold
    }

    /// Choices offered for the reminder interval: 1 h 30 min to 5 h in half hours.
    public static let intervalChoices: [TimeInterval] = stride(from: 90, through: 300, by: 30).map { TimeInterval($0 * 60) }
    /// Choices offered for "Still feeding?": 20 min to 1 h 30 min.
    public static let stillFeedingChoices: [TimeInterval] = [20, 30, 45, 60, 90].map { TimeInterval($0 * 60) }

    /// Anything that needs notification permission is on.
    public var needsNotifications: Bool { isEnabled || stillFeedingEnabled }
}

/// The most recent finished feed of any kind, as reminders need it.
public struct LastFeed: Sendable, Hashable {
    public var start: Date
    /// `nil` for a bottle with no duration (it ended when it started).
    public var end: Date?
    public var kind: FeedingKind

    public init(start: Date, end: Date?, kind: FeedingKind) {
        self.start = start
        self.end = end
        self.kind = kind
    }

    /// The newer of the last breastfeed and the last bottle.
    public static func latest(breast: SessionSnapshot?, bottle: BottleEntry?) -> LastFeed? {
        switch LatestFinishedFeed.of(breast: breast, bottle: bottle) {
        case .breast(let session)?:
            LastFeed(start: session.startedAt, end: session.endedAt ?? session.segments.compactMap(\.end).max(), kind: .breast)
        case .bottle(let bottle)?:
            LastFeed(start: bottle.startedAt, end: bottle.durationSeconds.map(bottle.startedAt.addingTimeInterval), kind: .bottle)
        case nil:
            nil
        }
    }
}

/// One local notification to schedule.
public struct PlannedReminder: Sendable, Hashable {
    public enum Kind: String, Sendable, CaseIterable, Hashable {
        /// "It's been 3 h since the last feed."
        case feedDue
        /// "Still feeding? The timer has been on the left side for 45 min."
        case stillFeeding
        /// "Time to wake up. Ella has been asleep for 2 h."
        case wakeUp
    }

    public var kind: Kind
    public var fireDate: Date
    /// What the interval was counted from (the last feed's start or end, the segment's start, or
    /// when the baby fell asleep).
    public var anchor: Date
    /// The side running for `stillFeeding`; `nil` while paused or for `feedDue`.
    public var side: Side?
    /// `true` when a `feedDue` reminder was moved to the end of quiet hours.
    public var deferredByQuietHours: Bool
    /// `true` for a `feedDue` reminder that falls in this parent's night shift. It may ring as an
    /// alarm (Settings → Night Shift).
    public var duringNightShift: Bool

    public init(
        kind: Kind,
        fireDate: Date,
        anchor: Date,
        side: Side? = nil,
        deferredByQuietHours: Bool = false,
        duringNightShift: Bool = false
    ) {
        self.kind = kind
        self.fireDate = fireDate
        self.anchor = anchor
        self.side = side
        self.deferredByQuietHours = deferredByQuietHours
        self.duringNightShift = duringNightShift
    }

    /// Notification identifier. One per kind, so rescheduling replaces rather than piles up.
    public var identifier: String { Self.identifier(for: kind) }

    public static func identifier(for kind: Kind) -> String { "newbee.reminder.\(kind.rawValue)" }

    /// The kind a notification identifier stands for, or `nil` if it isn't a reminder's.
    public static func kind(forIdentifier identifier: String) -> Kind? {
        Kind.allCases.first { Self.identifier(for: $0) == identifier }
    }
}

/// Decides which reminders should be pending right now. Pure, so it is tested on Linux.
///
/// Rules:
/// - **Feed due** fires `interval` after the last feed's start (or end), only when reminders are
///   on, no breastfeed is running, and the time is still ahead. In quiet hours it waits until
///   they end. Overdue reminders are not sent late.
/// - **Night Shift** (docs/NIGHT_SHIFT.md) changes "feed due" while a shift runs: the parent on
///   duty is reminded even in quiet hours, and the other parent's phone isn't reminded at all.
///   A reminder that falls after the shift follows the usual rules on both phones.
/// - **Still feeding?** fires `stillFeedingThreshold` after the running side started (or the
///   pause began). It ignores quiet hours: a timer left running overnight is what it's for. Only
///   the phone the feed was started on asks: on a shared log the other parent's phone stays quiet.
public struct ReminderPlanner: Sendable {
    public var calendar: Calendar

    public init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    /// - Parameter activeStartedHere: `false` when the running feed arrived through sync from
    ///   another phone.
    public func plan(
        settings: ReminderSettings,
        lastFeed: LastFeed?,
        active: SessionSnapshot?,
        activeStartedHere: Bool = true,
        duty: NightDuty = .none,
        now: Date
    ) -> [PlannedReminder] {
        var reminders: [PlannedReminder] = []
        if let active, active.status != .completed {
            if settings.stillFeedingEnabled, activeStartedHere, let still = stillFeeding(active, threshold: settings.stillFeedingThreshold, now: now) {
                reminders.append(still)
            }
        } else if settings.isEnabled, let lastFeed, let due = feedDue(settings: settings, lastFeed: lastFeed, duty: duty, now: now) {
            reminders.append(due)
        }
        return reminders
    }

    func feedDue(settings: ReminderSettings, lastFeed: LastFeed, duty: NightDuty = .none, now: Date) -> PlannedReminder? {
        let anchor: Date = switch settings.basis {
        case .start: lastFeed.start
        case .end: lastFeed.end ?? lastFeed.start
        }
        var fire = anchor.addingTimeInterval(settings.interval)
        switch duty {
        case .onDuty(let until) where fire < until:
            // On duty: this is the phone that rings tonight, quiet hours or not.
            guard fire > now else { return nil }
            return PlannedReminder(kind: .feedDue, fireDate: fire, anchor: anchor, duringNightShift: true)
        case .offDuty(let until) where fire < until:
            // The other parent has the night.
            return nil
        default:
            break
        }
        var deferred = false
        if let quiet = settings.quietHours, quiet.contains(fire, calendar: calendar) {
            fire = quiet.end(after: fire, calendar: calendar)
            deferred = true
        }
        guard fire > now else { return nil }
        return PlannedReminder(kind: .feedDue, fireDate: fire, anchor: anchor, deferredByQuietHours: deferred)
    }

    func stillFeeding(_ session: SessionSnapshot, threshold: TimeInterval, now: Date) -> PlannedReminder? {
        var anchor: Date
        let side: Side?
        if session.status == .active, let open = session.openSegment {
            anchor = open.start
            side = open.side
        } else {
            // Paused: the pause began when the last segment closed.
            anchor = session.segments.compactMap(\.end).max() ?? session.startedAt
            side = nil
        }
        // After "Keep going" on the recovery sheet, count again from that answer.
        if let acknowledged = session.recoveryAcknowledgedAt, acknowledged > anchor {
            anchor = acknowledged
        }
        let fire = anchor.addingTimeInterval(threshold)
        guard fire > now else { return nil }
        return PlannedReminder(kind: .stillFeeding, fireDate: fire, anchor: anchor, side: side)
    }
}

extension ReminderPlanner {
    /// Whether a reminder that already fired, and still shows on the Lock Screen or in
    /// Notification Center, is out of date and should be cleared. Rescheduling only replaces
    /// reminders that haven't fired yet, so this covers the ones that have:
    /// - **Feed due**, counted from `anchor`, once a newer feed started: a bottle logged after
    ///   the reminder with its time set back to before it, a feed that arrived from the other
    ///   parent's phone, or a breastfeed now running.
    /// - **Still feeding?** once no breastfeed is running.
    /// - **Time to wake up** once the baby is awake (`deliveredWakeUpIsOutdated`).
    public static func deliveredReminderIsOutdated(
        _ kind: PlannedReminder.Kind,
        anchor: Date,
        lastFeed: LastFeed?,
        active: SessionSnapshot?,
        sleeping: SleepEntry? = nil
    ) -> Bool {
        let running = active.flatMap { $0.status == .completed ? nil : $0 }
        switch kind {
        case .feedDue:
            let starts = [lastFeed?.start, running?.startedAt].compactMap { $0 }
            guard let newest = starts.max() else { return false }
            return newest > anchor
        case .stillFeeding:
            return running == nil
        case .wakeUp:
            return deliveredWakeUpIsOutdated(anchor: anchor, running: sleeping)
        }
    }
}
