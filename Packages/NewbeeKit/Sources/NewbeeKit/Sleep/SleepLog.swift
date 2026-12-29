import Foundation
import Observation

/// The single owner of the sleep timer: starts it, ends it when the baby wakes, and edits or
/// deletes finished sleep.
///
/// Every command saves first and then publishes `running` and `latest`; a failed save throws and
/// changes nothing. Like the feeding timer, only timestamps are stored, so the timer keeps the
/// right time while the app is closed. The app moves the Live Activity and the wake-up reminder
/// after each change (`AppDependencies.sleepDidChange`).
@MainActor
@Observable
public final class SleepLog {
    /// The result of a save, with what's needed to undo it.
    public struct SaveResult: Sendable, Hashable {
        public var saved: SleepEntry
        /// The entry as it was before; `nil` when the save created a new one.
        public var previous: SleepEntry?
    }

    /// The sleep in progress, or `nil` while the baby is awake.
    public private(set) var running: SleepEntry?
    /// The finished sleep the baby woke from last.
    public private(set) var latest: SleepEntry?

    @ObservationIgnored public let clock: any AppClock
    @ObservationIgnored public let rules: SleepRules
    @ObservationIgnored private let repository: any SleepRepository

    public init(repository: any SleepRepository, clock: any AppClock, rules: SleepRules = SleepRules()) {
        self.repository = repository
        self.clock = clock
        self.rules = rules
        reload()
    }

    /// Re-reads the store, after another phone's changes arrive or everything was deleted.
    public func reload() {
        running = (try? repository.runningSleeps())?.first
        latest = try? repository.latestFinishedSleep()
    }

    // MARK: - Timer

    /// Starts the timer now. Returns `nil` and changes nothing if the baby is already asleep, so
    /// a double tap can't start a second one.
    @discardableResult
    public func start() throws -> SaveResult? {
        guard try repository.runningSleeps().isEmpty else {
            reload()
            return nil
        }
        let entry = SleepEntry(startedAt: clock.now)
        try repository.save(entry, modifiedAt: clock.now)
        reload()
        return SaveResult(saved: entry)
    }

    /// The baby woke up: ends the running sleep now. `id` names the sleep a Lock Screen button was
    /// drawn for; `nil` is returned and nothing changes when that one isn't running any more.
    ///
    /// If the other parent's phone also started the timer before the two synced, the one that
    /// started first is kept and the duplicate removed.
    @discardableResult
    public func wake(id: UUID? = nil) throws -> SaveResult? {
        let running = try repository.runningSleeps()
        guard let first = running.first, id == nil || running.contains(where: { $0.id == id }) else {
            reload()
            return nil
        }
        var ended = first
        ended.endedAt = max(clock.now, first.startedAt)
        try repository.save(ended, modifiedAt: clock.now)
        if running.count > 1 {
            try repository.deleteSleeps(ids: running.dropFirst().map(\.id))
        }
        reload()
        return SaveResult(saved: ended, previous: first)
    }

    // MARK: - Editing

    /// How long a new past sleep lasts until the parent changes it.
    public static let defaultDuration: TimeInterval = 3600

    /// A past sleep that wasn't timed, ending at `time` (default: now, and never later).
    public func newDraft(endingAt time: Date? = nil) -> SleepDraft {
        let end = min(time ?? clock.now, clock.now)
        return SleepDraft(startedAt: end.addingTimeInterval(-Self.defaultDuration), endedAt: end)
    }

    /// `nil` if the entry no longer exists.
    public func editDraft(id: UUID) throws -> SleepDraft? {
        try repository.sleep(id: id).map(SleepDraft.init(editing:))
    }

    public func problems(with draft: SleepDraft) -> [SleepValidationError] {
        var problems = rules.problems(with: draft, now: clock.now)
        if draft.endedAt == nil, let running, running.id != draft.id { problems.append(.alreadyAsleep) }
        return problems
    }

    /// Validates and saves `draft` as a new entry, or over the entry it edits.
    @discardableResult
    public func save(_ draft: SleepDraft) throws -> SaveResult {
        if let problem = problems(with: draft).first { throw problem }
        let previous = try draft.id.flatMap { try repository.sleep(id: $0) }
        let entry = SleepEntry(
            id: draft.id ?? UUID(),
            startedAt: draft.startedAt,
            endedAt: draft.endedAt,
            notes: draft.notes.trimmingCharacters(in: .whitespacesAndNewlines),
            timeZoneID: draft.timeZoneID
        )
        try repository.save(entry, modifiedAt: clock.now)
        reload()
        return SaveResult(saved: entry, previous: previous)
    }

    /// Deletes the entry and returns it, so it can be restored for undo.
    @discardableResult
    public func delete(id: UUID) throws -> SleepEntry? {
        guard let entry = try repository.sleep(id: id) else { return nil }
        try repository.deleteSleeps(ids: [id])
        reload()
        return entry
    }

    /// Writes an entry back exactly as it was (undo of a delete, an edit or "Woke up").
    public func restore(_ entry: SleepEntry) throws {
        try repository.save(entry, modifiedAt: clock.now)
        reload()
    }

    /// Reverses a save: deletes a new entry, or puts back the version before it.
    public func undo(_ result: SaveResult) throws {
        if let previous = result.previous {
            try restore(previous)
        } else {
            _ = try delete(id: result.saved.id)
        }
    }
}
