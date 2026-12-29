import Foundation

/// Storage for sleep, in terms of `SleepEntry` values. The app implements it with SwiftData
/// (`SwiftDataSleepRepository`); `InMemorySleepRepository` serves tests and previews.
@MainActor
public protocol SleepRepository: AnyObject {
    func sleep(id: UUID) throws -> SleepEntry?

    /// Every running sleep, the one that started first in front. More than one only when two
    /// phones on a shared log each started the timer before they synced.
    func runningSleeps() throws -> [SleepEntry]

    /// The finished sleep the baby woke from last.
    func latestFinishedSleep() throws -> SleepEntry?

    /// Inserts or replaces the entry and commits.
    func save(_ entry: SleepEntry, modifiedAt: Date) throws

    /// Deletes the entries and commits, all or nothing. Missing ones are not an error.
    func deleteSleeps(ids: [UUID]) throws
}

/// A dictionary-backed repository for tests and SwiftUI previews.
@MainActor
public final class InMemorySleepRepository: SleepRepository {
    public private(set) var entries: [UUID: SleepEntry]
    /// When set, every save and delete throws this error and changes nothing.
    public var simulatedFailure: (any Error)?

    public init(entries: [SleepEntry] = []) {
        self.entries = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
    }

    public func sleep(id: UUID) throws -> SleepEntry? {
        entries[id]
    }

    public func runningSleeps() throws -> [SleepEntry] {
        entries.values.filter(\.isRunning).sorted(by: SleepEntry.startedFirst)
    }

    public func latestFinishedSleep() throws -> SleepEntry? {
        entries.values.filter { !$0.isRunning }.max { $0.endedAt! < $1.endedAt! }
    }

    public func save(_ entry: SleepEntry, modifiedAt: Date) throws {
        if let simulatedFailure { throw simulatedFailure }
        entries[entry.id] = entry
    }

    public func deleteSleeps(ids: [UUID]) throws {
        if let simulatedFailure { throw simulatedFailure }
        for id in ids { entries[id] = nil }
    }
}

extension SleepEntry {
    /// Earliest start first. The ID breaks ties, so two phones agree on the order.
    public static func startedFirst(_ lhs: SleepEntry, _ rhs: SleepEntry) -> Bool {
        (lhs.startedAt, lhs.id.uuidString) < (rhs.startedAt, rhs.id.uuidString)
    }
}
