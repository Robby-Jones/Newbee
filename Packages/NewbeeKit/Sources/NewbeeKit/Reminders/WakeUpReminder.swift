import Foundation

/// Settings → Notifications → "Wake-up reminder": how long the baby may sleep before Newbee says
/// it's time to wake up. Off until the parent turns it on.
public struct WakeUpReminderSettings: Codable, Sendable, Hashable {
    public var isEnabled: Bool
    /// How long after the baby fell asleep to remind.
    public var interval: TimeInterval

    public init(isEnabled: Bool = false, interval: TimeInterval = 2 * 3600) {
        self.isEnabled = isEnabled
        self.interval = interval
    }

    /// When `sleep`'s reminder is due, in the past or future; `nil` with the reminder off.
    public func fireDate(for sleep: SleepEntry) -> Date? {
        isEnabled ? sleep.startedAt.addingTimeInterval(interval) : nil
    }

    /// 30 min to 5 h in half hours.
    public static let intervalChoices: [TimeInterval] = stride(from: 30, through: 300, by: 30).map { TimeInterval($0 * 60) }
}

extension ReminderPlanner {
    /// "Time to wake up", `interval` after the running sleep started, if that is still ahead.
    ///
    /// Quiet hours don't hold it: one that waited until morning would come hours too late to be
    /// any use, and night sleep is when a newborn most often has to be woken for a feed. During an
    /// on-call shift the parent who is off duty isn't woken by it.
    public func wakeUp(
        settings: WakeUpReminderSettings,
        running: SleepEntry?,
        duty: NightDuty = .none,
        now: Date
    ) -> PlannedReminder? {
        guard let running, running.isRunning, let fire = settings.fireDate(for: running), fire > now else { return nil }
        if case .offDuty(let until) = duty, fire < until { return nil }
        return PlannedReminder(kind: .wakeUp, fireDate: fire, anchor: running.startedAt)
    }

    /// Whether a "Time to wake up" that already fired, counted from `anchor`, should come off the
    /// Lock Screen: the baby woke up, or the start time was changed.
    public static func deliveredWakeUpIsOutdated(anchor: Date, running: SleepEntry?) -> Bool {
        guard let running else { return true }
        // The anchor went through the notification as seconds, so allow for rounding.
        return abs(running.startedAt.timeIntervalSince(anchor)) > 1
    }
}
