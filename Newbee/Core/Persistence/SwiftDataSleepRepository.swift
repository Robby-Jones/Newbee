import Foundation
import NewbeeKit
import SwiftData

/// `SleepRepository` backed by SwiftData, one `SleepSession` per sleep (docs/DATA_MODEL.md).
///
/// Every write commits before returning and rolls the context back if the commit fails.
@MainActor
final class SwiftDataSleepRepository: SleepRepository {
    /// Held so the container outlives the context (see `SwiftDataFeedingRepository`).
    private let container: ModelContainer
    private let context: ModelContext

    init(container: ModelContainer) {
        self.container = container
        self.context = container.mainContext
    }

    func sleep(id: UUID) throws -> SleepEntry? {
        try SleepSession.find(id, in: context)?.sleepEntry
    }

    func runningSleeps() throws -> [SleepEntry] {
        let descriptor = FetchDescriptor<SleepSession>(predicate: #Predicate { $0.endedAt == nil })
        return try context.fetch(descriptor).map(\.sleepEntry).sorted(by: SleepEntry.startedFirst)
    }

    func latestFinishedSleep() throws -> SleepEntry? {
        var descriptor = FetchDescriptor<SleepSession>(
            predicate: #Predicate { $0.endedAt != nil },
            sortBy: [SortDescriptor(\.endedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first?.sleepEntry
    }

    func save(_ entry: SleepEntry, modifiedAt: Date) throws {
        try commit {
            let model: SleepSession
            if let existing = try SleepSession.find(entry.id, in: context) {
                model = existing
            } else {
                model = SleepSession(id: entry.id, startedAt: entry.startedAt)
                model.createdAt = modifiedAt
                context.insert(model)
            }
            model.startedAt = entry.startedAt
            model.endedAt = entry.endedAt
            model.notes = entry.notes
            model.timeZoneID = entry.timeZoneID
            model.modifiedAt = modifiedAt
        }
    }

    func deleteSleeps(ids: [UUID]) throws {
        try commit {
            for id in ids {
                guard let model = try SleepSession.find(id, in: context) else { continue }
                context.delete(model)
            }
        }
    }

    private func commit(_ changes: () throws -> Void) throws {
        do {
            try changes()
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}

/// Stands in when the store could not be opened: every call fails instead of pretending to save.
@MainActor
final class UnavailableSleepRepository: SleepRepository {
    private let reason: String

    init(reason: String) {
        self.reason = reason
    }

    func sleep(id: UUID) throws -> SleepEntry? { throw PersistenceError.storeUnavailable(reason) }
    func runningSleeps() throws -> [SleepEntry] { throw PersistenceError.storeUnavailable(reason) }
    func latestFinishedSleep() throws -> SleepEntry? { throw PersistenceError.storeUnavailable(reason) }
    func save(_ entry: SleepEntry, modifiedAt: Date) throws { throw PersistenceError.storeUnavailable(reason) }
    func deleteSleeps(ids: [UUID]) throws { throw PersistenceError.storeUnavailable(reason) }
}

extension SleepSession {
    var sleepEntry: SleepEntry {
        SleepEntry(id: id, startedAt: startedAt, endedAt: endedAt, notes: notes, timeZoneID: timeZoneID)
    }

    static func find(_ id: UUID, in context: ModelContext) throws -> SleepSession? {
        var descriptor = FetchDescriptor<SleepSession>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    /// Finished sleeps, newest first, at most `limit` of them.
    static func finished(limit: Int? = nil) -> FetchDescriptor<SleepSession> {
        var descriptor = FetchDescriptor<SleepSession>(
            predicate: #Predicate { $0.endedAt != nil },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        descriptor.fetchLimit = limit
        return descriptor
    }
}
