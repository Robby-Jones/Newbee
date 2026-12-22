import Foundation

/// How far the baby is into their usual gap between feeds, for the bar on Home.
///
/// Day and night count separately (Robby, 2026-12-22): a gap belongs to the night when the feed
/// that begins it started at night, so a longer night stretch doesn't move the daytime mark. It
/// only describes this baby's own last week ("usually around 10:30 PM") and isn't advice on when
/// to feed.
public struct FeedingRhythm: Sendable, Hashable {
    /// Gaps between feeds from this far back count.
    public static let window: TimeInterval = 7 * 24 * 3_600
    /// Night hours, the same as the reminders' default quiet hours (10 PM to 6 AM).
    static let night = QuietHours.overnight
    /// Fewer day (or night) gaps than this say too little to call one usual.
    public static let minimumGaps = 5
    /// A longer gap means feeds weren't logged, so it doesn't count, and neither does a last
    /// feed longer ago than this.
    public static let longestGap: TimeInterval = 12 * 3_600

    /// Where the count since the last feed begins: its start or its end, per "Count from".
    public let anchor: Date
    /// The start of the last feed plus the usual gap.
    public let expected: Date

    /// `nil` when there is too little to go on.
    public init?(entries: [FeedEntry], now: Date, countingFrom basis: ReminderSettings.Basis = .start, calendar: Calendar = .current) {
        let past = entries.filter { $0.start <= now }
        guard let last = past.max(by: { $0.start < $1.start }),
              now.timeIntervalSince(last.start) <= Self.longestGap,
              let gap = Self.usualGap(past.map(\.start), after: last.start, now: now, calendar: calendar)
        else { return nil }
        anchor = basis == .end ? (last.end ?? last.start) : last.start
        expected = last.start.addingTimeInterval(gap)
        guard expected > anchor else { return nil }
    }

    /// The median start-to-start gap in the window, among gaps that began in the same part of the
    /// day as `feed`. A median, so one long stretch or a feed logged twice doesn't move it.
    static func usualGap(_ starts: [Date], after feed: Date, now: Date, calendar: Calendar) -> TimeInterval? {
        let atNight = night.contains(feed, calendar: calendar)
        let recent = starts.filter { $0 > now.addingTimeInterval(-window) && $0 <= now }.sorted()
        let gaps = zip(recent, recent.dropFirst())
            .filter { night.contains($0.0, calendar: calendar) == atNight }
            .map { $0.1.timeIntervalSince($0.0) }
            .filter { $0 <= longestGap }
            .sorted()
        guard gaps.count >= minimumGaps else { return nil }
        let middle = gaps.count / 2
        return gaps.count.isMultiple(of: 2) ? (gaps[middle - 1] + gaps[middle]) / 2 : gaps[middle]
    }

    /// Time since the last feed as a share of the usual gap: 0 at the anchor, 1 at `expected`,
    /// more after it.
    public func progress(at now: Date) -> Double {
        max(0, now.timeIntervalSince(anchor) / expected.timeIntervalSince(anchor))
    }

    /// `expected` to the nearest 10 minutes on the clock, because it is an estimate.
    public func roundedExpected(calendar: Calendar = .current) -> Date {
        let parts = calendar.dateComponents([.minute, .second], from: expected)
        let seconds = Double((parts.minute ?? 0) * 60 + (parts.second ?? 0))
        return expected.addingTimeInterval((seconds / 600).rounded() * 600 - seconds)
    }
}
