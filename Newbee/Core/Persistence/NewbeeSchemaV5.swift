import Foundation
import NewbeeKit
import SwiftData

/// Schema version 5: V4 plus `SleepSession`, for naps and night sleep. See docs/DATA_MODEL.md.
///
/// The V4 models are unchanged and used as they are. To change one of them, first copy it into
/// the next version. Keep the rules from V3 (every property has a default or is optional).
enum NewbeeSchemaV5: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(5, 0, 0) }

    static var models: [any PersistentModel.Type] {
        NewbeeSchemaV4.models + [SleepSession.self]
    }

    /// One stretch of sleep: running until `endedAt` is set. Not tied to `Baby`: there is one
    /// profile, and a sleep that syncs in before it needs nothing to attach to.
    @Model
    final class SleepSession {
        var id: UUID = UUID()
        var startedAt: Date = Date()
        /// `nil` while the baby is asleep.
        var endedAt: Date?
        var notes: String = ""
        var timeZoneID: String = TimeZone.current.identifier
        var createdAt: Date = Date()
        var modifiedAt: Date = Date()

        init(id: UUID = UUID(), startedAt: Date) {
            self.id = id
            self.startedAt = startedAt
            createdAt = startedAt
            modifiedAt = startedAt
        }
    }
}

typealias SleepSession = NewbeeSchemaV5.SleepSession
