import Foundation
import NewbeeKit
import SwiftData
import Testing
@testable import Newbee

/// Guards for the on-disk store. Once v1 is on the App Store, a store that won't open after an
/// update locks parents out of their history, so:
/// - every older schema must still migrate, including a feed that was running when the app
///   was updated, and
/// - the shipped schemas must never change silently. Editing a `NewbeeSchemaV5` model without
///   adding `NewbeeSchemaV6` and a migration stage makes SwiftData refuse the existing store.
@MainActor
@Suite("Schema migration")
struct SchemaMigrationTests {
    /// 2026-11-07 06:00 UTC.
    let now = Date(timeIntervalSince1970: 1_793_944_800)

    func temporaryStoreURL() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "NewbeeMigration-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: "Newbee.store")
    }

    /// Writes a V1 store holding a finished breastfeed with notes and a feed that is still
    /// running (left for 5 minutes, then right since 5 minutes ago), as the last V1 build would.
    func writeVersionOneStore(at url: URL) throws -> (running: SessionSnapshot, finished: SessionSnapshot) {
        let finished = SessionSnapshot(
            status: .completed,
            segments: [
                Segment(side: .right, start: now.addingTimeInterval(-3 * 3_600), end: now.addingTimeInterval(-3 * 3_600 + 720),
                        startMonotonic: 100, startBootID: "boot-1"),
                Segment(side: .left, start: now.addingTimeInterval(-3 * 3_600 + 720), end: now.addingTimeInterval(-3 * 3_600 + 1_260),
                        startMonotonic: 820, startBootID: "boot-1"),
            ],
            startedAt: now.addingTimeInterval(-3 * 3_600),
            endedAt: now.addingTimeInterval(-3 * 3_600 + 1_260),
            revision: 4,
            timeZoneID: "America/New_York",
            source: .timer,
            notes: "Sleepy, good latch"
        )
        let running = SessionSnapshot(
            status: .active,
            segments: [
                Segment(side: .left, start: now.addingTimeInterval(-600), end: now.addingTimeInterval(-300),
                        startMonotonic: 400, startBootID: "boot-1"),
                Segment(side: .right, start: now.addingTimeInterval(-300), startMonotonic: 700, startBootID: "boot-1"),
            ],
            startedAt: now.addingTimeInterval(-600),
            revision: 2,
            timeZoneID: "America/New_York",
            source: .timer,
            needsReview: false,
            recoveryAcknowledgedAt: now.addingTimeInterval(-60)
        )

        let schema = Schema(versionedSchema: NewbeeSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))
        let context = container.mainContext
        let baby = NewbeeSchemaV1.Baby(name: "Millie", birthDate: now.addingTimeInterval(-20 * 86_400))
        context.insert(baby)
        for snapshot in [finished, running] {
            let session = NewbeeSchemaV1.FeedingSession(
                id: snapshot.id, kind: .breast, status: snapshot.status, startedAt: snapshot.startedAt,
                timeZoneID: snapshot.timeZoneID, source: snapshot.source
            )
            session.endedAt = snapshot.endedAt
            session.revision = snapshot.revision
            session.notes = snapshot.notes
            session.needsReview = snapshot.needsReview
            session.recoveryAcknowledgedAt = snapshot.recoveryAcknowledgedAt
            context.insert(session)
            session.baby = baby
            for value in snapshot.segments {
                let segment = NewbeeSchemaV1.FeedingSegment(
                    id: value.id, side: value.side, startedAt: value.start, endedAt: value.end,
                    startMonotonic: value.startMonotonic, startBootID: value.startBootID
                )
                context.insert(segment)
                segment.session = session
            }
        }
        try context.save()
        return (running, finished)
    }

    @Test func breastfeedsMigrateExactly() throws {
        let url = try temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let (running, finished) = try writeVersionOneStore(at: url)

        let container = try PersistenceController.makeContainer(.file(url))
        let repository = SwiftDataFeedingRepository(container: container)
        #expect(try repository.activeSession() == running)
        #expect(try repository.session(id: finished.id) == finished)
        #expect(try repository.recentCompletedSessions(limit: 5) == [finished])
        let babies = try container.mainContext.fetch(FetchDescriptor<Baby>())
        #expect(babies.map(\.name) == ["Millie"])
        #expect(try container.mainContext.fetchCount(FetchDescriptor<FeedingSegment>()) == 4)
        #expect(try container.mainContext.fetch(FetchDescriptor<FeedingSession>()).allSatisfy { $0.pump == nil && $0.baby?.name == "Millie" })
    }

    @Test func aFeedRunningDuringTheUpdateKeepsTicking() async throws {
        let url = try temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let (running, _) = try writeVersionOneStore(at: url)

        // The updated app launches on the same boot: wall and continuous clocks agree.
        let clock = TestClock(wall: now, monotonic: 1_000)
        let container = try PersistenceController.makeContainer(.file(url))
        let manager = FeedingSessionManager(repository: SwiftDataFeedingRepository(container: container), clock: clock)
        await RecoveryCoordinator(manager: manager).reconcile()
        #expect(manager.activeSession == running)
        #expect(manager.recoveryPrompt == nil)
        #expect(abs((manager.activeSession?.feedingDuration(at: clock.now) ?? 0) - 10 * 60) < 0.001)

        clock.advance(by: 4 * 60)
        try manager.switchSide(to: .left)
        clock.advance(by: 3 * 60)
        try manager.end()
        let done = try #require(manager.lastCompletedSession)
        #expect(done.id == running.id)
        #expect(SessionValidator.isValid(done, now: clock.now))
        #expect(abs(done.duration(on: .left, at: clock.now) - 8 * 60) < 0.001)
        #expect(abs(done.duration(on: .right, at: clock.now) - 9 * 60) < 0.001)
    }

    @Test func theAppOpensTheNewestSchemaInThePlan() {
        let schemas = NewbeeMigrationPlan.schemas
        #expect(ObjectIdentifier(schemas.last!) == ObjectIdentifier(NewbeeSchemaV5.self))
        #expect(NewbeeMigrationPlan.stages.count == schemas.count - 1)
        // Each version is new, so SwiftData can tell the stored version from the current one.
        let versions = schemas.map { "\($0.versionIdentifier)" }
        #expect(Set(versions).count == versions.count)
    }

    static func shape(of versionedSchema: any VersionedSchema.Type) -> [String] {
        let schema = Schema(versionedSchema: versionedSchema)
        var shape: [String] = []
        for entity in schema.entities {
            for (name, attribute) in entity.attributesByName {
                shape.append("\(entity.name).\(name)\(attribute.isOptional ? "?" : "")")
            }
            for (name, relationship) in entity.relationshipsByName {
                shape.append("\(entity.name).\(name) -> \(relationship.destination)")
            }
        }
        return shape.sorted()
    }

    static let versionTwoShape = [
        "Baby.birthDate?",
        "Baby.createdAt",
        "Baby.id",
        "Baby.name",
        "Baby.sessions -> FeedingSession",
        "BottleDetails.amountML",
        "BottleDetails.contentsRaw",
        "BottleDetails.durationSeconds?",
        "BottleDetails.enteredUnitRaw",
        "BottleDetails.session -> FeedingSession",
        "FeedingSegment.endedAt?",
        "FeedingSegment.id",
        "FeedingSegment.session -> FeedingSession",
        "FeedingSegment.sideRaw",
        "FeedingSegment.startBootID?",
        "FeedingSegment.startMonotonic?",
        "FeedingSegment.startedAt",
        "FeedingSession.baby -> Baby",
        "FeedingSession.bottle -> BottleDetails",
        "FeedingSession.createdAt",
        "FeedingSession.endedAt?",
        "FeedingSession.id",
        "FeedingSession.kindRaw",
        "FeedingSession.modifiedAt",
        "FeedingSession.needsReview",
        "FeedingSession.notes",
        "FeedingSession.pump -> PumpDetails",
        "FeedingSession.recoveryAcknowledgedAt?",
        "FeedingSession.revision",
        "FeedingSession.segments -> FeedingSegment",
        "FeedingSession.sourceRaw",
        "FeedingSession.startedAt",
        "FeedingSession.statusRaw",
        "FeedingSession.timeZoneID",
        "PumpDetails.durationSeconds?",
        "PumpDetails.enteredUnitRaw",
        "PumpDetails.leftML",
        "PumpDetails.rightML",
        "PumpDetails.session -> FeedingSession",
    ]

    /// The shape of the schema shipped in 1.0. It must never change.
    @Test func versionTwoIsFrozen() {
        #expect(Self.shape(of: NewbeeSchemaV2.self) == Self.versionTwoShape)
    }

    /// V3 shipped and was first mirrored to CloudKit. It must never change.
    @Test func versionThreeIsFrozen() {
        #expect(Self.shape(of: NewbeeSchemaV3.self) == (Self.versionTwoShape + ["Baby.photoData?"]).sorted())
    }

    static let versionFourShape = (versionTwoShape + ["Baby.photoData?", "PumpDetails.isTotalOnly"]).sorted()

    /// V4 shipped, and V5 still uses its models. It must never change.
    @Test func versionFourIsFrozen() {
        #expect(Self.shape(of: NewbeeSchemaV4.self) == Self.versionFourShape)
    }

    /// The current schema. If this fails, don't update the list: copy the model that changes into a
    /// new `NewbeeSchemaV6`, make the change there, point its alias and `PersistenceController` at
    /// V6, and add a V5 → V6 stage to `NewbeeMigrationPlan` (docs/DATA_MODEL.md). New properties
    /// also go into `FeedPayload` or `SleepPayload` so they sync.
    @Test func versionFiveIsFrozen() {
        let sleep = ["createdAt", "endedAt?", "id", "modifiedAt", "notes", "startedAt", "timeZoneID"].map { "SleepSession.\($0)" }
        #expect(Self.shape(of: NewbeeSchemaV5.self) == (Self.versionFourShape + sleep).sorted())
    }

    /// The V4 → V5 update keeps every feed and the baby, and starts with no sleep.
    @Test func versionFourStoresMigrateToVersionFive() throws {
        let url = try temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let sessionID = UUID()
        do {
            let schema = Schema(versionedSchema: NewbeeSchemaV4.self)
            let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))
            let context = container.mainContext
            let baby = NewbeeSchemaV4.Baby(name: "Millie")
            context.insert(baby)
            let session = NewbeeSchemaV4.FeedingSession(id: sessionID, kind: .pump, status: .completed, startedAt: now, source: .manual)
            session.endedAt = now.addingTimeInterval(900)
            context.insert(session)
            session.baby = baby
            let details = NewbeeSchemaV4.PumpDetails(leftML: 120, rightML: 0, enteredUnit: .milliliters)
            details.isTotalOnly = true
            context.insert(details)
            session.pump = details
            try context.save()
        }

        let container = try PersistenceController.makeContainer(.file(url))
        let context = container.mainContext
        let session = try #require(try context.fetch(FetchDescriptor<FeedingSession>()).first)
        #expect(session.id == sessionID)
        #expect(session.baby?.name == "Millie")
        #expect(session.pump?.leftML == 120)
        #expect(session.pump?.isTotalOnly == true)
        #expect(try context.fetchCount(FetchDescriptor<SleepSession>()) == 0)

        // The new entity can be written to the migrated store.
        let repository = SwiftDataSleepRepository(container: container)
        let nap = SleepEntry(startedAt: now, endedAt: now.addingTimeInterval(1_800))
        try repository.save(nap, modifiedAt: now)
        #expect(try repository.latestFinishedSleep() == nap)
    }

    /// The V3 → V4 update keeps every pumping session as it was logged, with sides.
    @Test func versionThreeStoresMigrateToVersionFour() throws {
        let url = try temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let sessionID = UUID()
        do {
            let schema = Schema(versionedSchema: NewbeeSchemaV3.self)
            let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))
            let context = container.mainContext
            let session = NewbeeSchemaV3.FeedingSession(id: sessionID, kind: .pump, status: .completed, startedAt: now, source: .manual)
            session.endedAt = now.addingTimeInterval(900)
            context.insert(session)
            let details = NewbeeSchemaV3.PumpDetails(leftML: 70, rightML: 50, enteredUnit: .fluidOunces)
            context.insert(details)
            session.pump = details
            try context.save()
        }

        let container = try PersistenceController.makeContainer(.file(url))
        let session = try #require(try container.mainContext.fetch(FetchDescriptor<FeedingSession>()).first)
        #expect(session.id == sessionID)
        #expect(session.pump?.leftML == 70)
        #expect(session.pump?.rightML == 50)
        #expect(session.pump?.enteredUnit == .fluidOunces)
        #expect(session.pump?.isTotalOnly == false)
        #expect(session.pumpEntry?.isTotalOnly == false)
    }

    /// The V2 → V3 update (the photo moves into the store) keeps every feed and the baby.
    @Test func versionTwoStoresMigrateToVersionThree() throws {
        let url = try temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let sessionID = UUID()
        do {
            let schema = Schema(versionedSchema: NewbeeSchemaV2.self)
            let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))
            let context = container.mainContext
            let baby = NewbeeSchemaV2.Baby(name: "Millie")
            context.insert(baby)
            let session = NewbeeSchemaV2.FeedingSession(id: sessionID, kind: .pump, status: .completed, startedAt: now, source: .manual)
            session.endedAt = now.addingTimeInterval(900)
            context.insert(session)
            session.baby = baby
            let details = NewbeeSchemaV2.PumpDetails(leftML: 60, rightML: 45, enteredUnit: .milliliters)
            context.insert(details)
            session.pump = details
            try context.save()
        }

        let container = try PersistenceController.makeContainer(.file(url))
        let babies = try container.mainContext.fetch(FetchDescriptor<Baby>())
        #expect(babies.map(\.name) == ["Millie"])
        #expect(babies.first?.photoData == nil)
        let session = try #require(try container.mainContext.fetch(FetchDescriptor<FeedingSession>()).first)
        #expect(session.id == sessionID)
        #expect(session.baby?.name == "Millie")
        #expect(session.pump?.leftML == 60)
        #expect(session.pump?.rightML == 45)
    }
}
