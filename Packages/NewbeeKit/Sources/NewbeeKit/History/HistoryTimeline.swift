import Foundation

/// One row in History: a feed (with its gap to the previous feed), a pumping session or a sleep.
public enum HistoryItem: Sendable, Hashable, Identifiable {
    case feed(TimelineRow)
    case pump(PumpEntry)
    case sleep(SleepEntry)

    public var id: UUID {
        switch self {
        case .feed(let row): row.id
        case .pump(let entry): entry.id
        case .sleep(let entry): entry.id
        }
    }

    public var start: Date {
        switch self {
        case .feed(let row): row.entry.start
        case .pump(let entry): entry.startedAt
        case .sleep(let entry): entry.startedAt
        }
    }
}

/// One day of History, newest item first.
public struct HistoryDay: Sendable, Hashable, Identifiable {
    /// Midnight at the start of the day, in the calendar's time zone.
    public var day: Date
    public var items: [HistoryItem]

    public var id: Date { day }
}

/// Merges feeds, pumping sessions and finished sleep into History's day-grouped list.
///
/// Feed gaps ("2 h after the previous feed") come from `FeedTimeline`, so they are measured
/// between feeds only: pumping or sleep in between doesn't shorten them.
public enum HistoryTimeline {
    public static func days(
        feeds: [FeedEntry],
        pumps: [PumpEntry],
        sleeps: [SleepEntry] = [],
        filter: FeedFilter = .all,
        calendar: Calendar = .current
    ) -> [HistoryDay] {
        var items = FeedTimeline.days(from: feeds, filter: filter, calendar: calendar)
            .flatMap(\.rows)
            .map(HistoryItem.feed)
        if filter.includesPumping {
            items += pumps.map(HistoryItem.pump)
        }
        if filter.contains(.sleep) {
            items += sleeps.filter { !$0.isRunning }.map(HistoryItem.sleep)
        }
        items.sort { ($0.start, $0.id.uuidString) > ($1.start, $1.id.uuidString) }

        var days: [HistoryDay] = []
        for item in items {
            let day = calendar.startOfDay(for: item.start)
            if days.last?.day == day {
                days[days.count - 1].items.append(item)
            } else {
                days.append(HistoryDay(day: day, items: [item]))
            }
        }
        return days
    }

    /// How many entries Home's Recent list shows.
    public static let recentLimit = 5

    /// Home's Recent list: the latest `limit` feeds, pumping sessions and sleeps, newest first,
    /// leaving out anything that starts after `now`. Every feed passed counts for the gaps, so
    /// the oldest feed shown still says how long after the one before it came.
    public static func recent(
        feeds: [FeedEntry],
        pumps: [PumpEntry],
        sleeps: [SleepEntry] = [],
        now: Date,
        limit: Int = recentLimit
    ) -> [HistoryItem] {
        let items = days(
            feeds: feeds.filter { $0.start <= now },
            pumps: pumps.filter { $0.startedAt <= now },
            sleeps: sleeps.filter { $0.startedAt <= now }
        ).flatMap(\.items)
        return Array(items.prefix(max(limit, 0)))
    }
}
