import Foundation

/// A nap or a night's sleep. Which one follows from when it started, so it is never stored.
public enum SleepPeriod: String, Sendable, Hashable {
    case nap
    case night

    /// Sleep that starts from 7:00 PM up to 6:00 AM counts as the night's; the rest are naps.
    public static func of(start: Date, calendar: Calendar = .current) -> SleepPeriod {
        let hour = calendar.component(.hour, from: start)
        return hour >= 19 || hour < 6 ? .night : .nap
    }
}

/// One stretch of the baby's sleep. Running until `endedAt` is set.
///
/// Sleep isn't a feed: it never counts toward feed totals, gaps or the feeding reminder, and a
/// feed can start while it runs.
public struct SleepEntry: Sendable, Hashable, Identifiable, Codable {
    public var id: UUID
    public var startedAt: Date
    /// `nil` while the baby is still asleep.
    public var endedAt: Date?
    public var notes: String
    public var timeZoneID: String

    public init(
        id: UUID = UUID(),
        startedAt: Date,
        endedAt: Date? = nil,
        notes: String = "",
        timeZoneID: String = TimeZone.current.identifier
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.notes = notes
        self.timeZoneID = timeZoneID
    }

    public var isRunning: Bool { endedAt == nil }

    /// How long the baby slept, or has been asleep at `now`. Never negative.
    public func duration(at now: Date) -> TimeInterval {
        max(0, (endedAt ?? now).timeIntervalSince(startedAt))
    }

    public func period(calendar: Calendar = .current) -> SleepPeriod {
        .of(start: startedAt, calendar: calendar)
    }
}

/// What the sleep sheet edits: a new past sleep, or the entry with `id`.
public struct SleepDraft: Sendable, Hashable {
    /// The entry being edited; `nil` for a new one.
    public var id: UUID?
    public var startedAt: Date
    /// `nil` while the baby is still asleep.
    public var endedAt: Date?
    public var notes: String
    public var timeZoneID: String

    public init(
        id: UUID? = nil,
        startedAt: Date,
        endedAt: Date?,
        notes: String = "",
        timeZoneID: String = TimeZone.current.identifier
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.notes = notes
        self.timeZoneID = timeZoneID
    }

    public init(editing entry: SleepEntry) {
        self.init(
            id: entry.id, startedAt: entry.startedAt, endedAt: entry.endedAt,
            notes: entry.notes, timeZoneID: entry.timeZoneID
        )
    }

    public var isEditing: Bool { id != nil }
}

public enum SleepValidationError: Error, Sendable, Hashable {
    case startInFuture
    case endInFuture
    case endNotAfterStart
    case tooLong(maximumSeconds: TimeInterval)
    /// Saving it as still asleep would run a second timer.
    case alreadyAsleep
}

/// Limits for sleep entered or edited by hand. The timer itself is never refused: a sleep left
/// running too long is saved as it is, and can be corrected afterwards.
public struct SleepRules: Sendable, Hashable {
    public var maximumDuration: TimeInterval

    public init(maximumDuration: TimeInterval = 24 * 3600) {
        self.maximumDuration = maximumDuration
    }

    public func problems(with draft: SleepDraft, now: Date) -> [SleepValidationError] {
        var problems: [SleepValidationError] = []
        if draft.startedAt > now { problems.append(.startInFuture) }
        if let end = draft.endedAt {
            if end > now { problems.append(.endInFuture) }
            if end <= draft.startedAt { problems.append(.endNotAfterStart) }
        }
        let length = (draft.endedAt ?? now).timeIntervalSince(draft.startedAt)
        if length > maximumDuration { problems.append(.tooLong(maximumSeconds: maximumDuration)) }
        return problems
    }
}
