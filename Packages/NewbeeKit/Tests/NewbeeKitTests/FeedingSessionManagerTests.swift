import Foundation
import Testing
@testable import NewbeeKit

/// Records what the manager asked of the Live Activity and checks it only happens after saving.
@MainActor
final class RecordingLiveActivity: LiveActivitySyncing {
    var synced: [SessionSnapshot?] = []
    /// The latest bottle passed with each sync, parallel to `synced`.
    var syncedBottles: [BottleEntry?] = []
    /// The mode of each sync, parallel to `synced`.
    var syncedModes: [LiveActivitySyncMode] = []
    /// When set, checks at every sync that the store already holds what is being synced.
    var repository: InMemoryFeedingRepository?
    var sawUnsavedState = false

    func sync(_ snapshot: SessionSnapshot?, lastBottle: BottleEntry?, mode: LiveActivitySyncMode) async {
        if let repository, let snapshot, repository.sessions[snapshot.id] != snapshot {
            sawUnsavedState = true
        }
        // Yield so overlapping commands would interleave if effects weren't serialized.
        await Task.yield()
        synced.append(snapshot)
        syncedBottles.append(lastBottle)
        syncedModes.append(mode)
    }
}

@MainActor
final class RecordingReminders: ReminderScheduling {
    var calls = 0
    var lastActive: SessionSnapshot??
    func feedingDataDidChange(activeSession: SessionSnapshot?, lastCompletedSession: SessionSnapshot?) async {
        calls += 1
        lastActive = .some(activeSession)
    }
}

/// Records the order in which the Live Activity and reminders were updated.
@MainActor
final class EffectOrder: LiveActivitySyncing, ReminderScheduling {
    var events: [String] = []

    func sync(_ snapshot: SessionSnapshot?, lastBottle: BottleEntry?, mode: LiveActivitySyncMode) async {
        await Task.yield()
        events.append("liveActivity")
    }

    func feedingDataDidChange(activeSession: SessionSnapshot?, lastCompletedSession: SessionSnapshot?) async {
        await Task.yield()
        events.append("reminders")
    }
}

struct DiskFull: Error {}

/// Simulates a Lock Screen "End" landing while recovery awaits the Live Activity sync.
@MainActor
final class EndingDuringSync: LiveActivitySyncing {
    weak var manager: FeedingSessionManager?
    private var fired = false

    func sync(_ snapshot: SessionSnapshot?, lastBottle: BottleEntry?, mode: LiveActivitySyncMode) async {
        await Task.yield()
        guard !fired, let manager, snapshot?.status == .active else { return }
        fired = true
        _ = try? manager.end()
    }
}

@MainActor
@Suite("FeedingSessionManager")
struct FeedingSessionManagerTests {
    let clock = TestClock()
    let repository = InMemoryFeedingRepository()
    let activity = RecordingLiveActivity()
    let reminders = RecordingReminders()
    let bottles = InMemoryBottleRepository()

    func makeManager() -> FeedingSessionManager {
        activity.repository = repository
        return FeedingSessionManager(
            repository: repository, clock: clock, liveActivity: activity, reminders: reminders, bottles: bottles
        )
    }

    func logBottle(startingIn offset: TimeInterval = 0, minutes: Double? = nil) throws -> BottleEntry {
        let bottle = BottleEntry(
            startedAt: clock.now.addingTimeInterval(offset), contents: .formula, amountML: 90,
            durationSeconds: minutes.map { $0 * 60 }
        )
        try bottles.save(bottle, modifiedAt: clock.now)
        return bottle
    }

    @Test func startPersistsBeforePublishingAndSyncing() async throws {
        let manager = makeManager()
        try manager.start(side: .left)
        let stored = try #require(try repository.activeSession())
        #expect(manager.activeSession == stored)
        await manager.waitForPendingEffects()
        #expect(activity.synced == [stored])
        #expect(!activity.sawUnsavedState)
        #expect(reminders.calls == 1)
    }

    @Test func fullFeedIsStoredAsSegments() async throws {
        let manager = makeManager()
        try manager.start(side: .left)
        clock.advance(by: 12 * 60)
        try manager.switchSide(to: .right)
        clock.advance(by: 9 * 60)
        let before = try manager.end()
        #expect(before.status == .active)
        #expect(manager.activeSession == nil)
        let done = try #require(manager.lastCompletedSession)
        #expect(done.status == .completed)
        #expect(done.duration(on: .left, at: clock.now) == 12 * 60)
        #expect(done.duration(on: .right, at: clock.now) == 9 * 60)
        #expect(try repository.session(id: done.id) == done)
        await manager.waitForPendingEffects()
        #expect(activity.synced.count == 3)
        #expect(activity.synced.last??.status == .completed)
    }

    @Test func secondStartThrowsAlreadyActiveAndCreatesNothing() throws {
        let manager = makeManager()
        try manager.start(side: .left)
        let id = try #require(manager.activeSession?.id)
        #expect(throws: SessionEngineError.alreadyActive(id)) { try manager.start(side: .right) }
        #expect(repository.sessions.count == 1)
    }

    @Test func duplicateTapsAreSilentNoOpsWithNoSideEffects() async throws {
        let manager = makeManager()
        try manager.start(side: .left)
        await manager.waitForPendingEffects()
        let revision = manager.activeSession?.revision
        try manager.switchSide(to: .left)
        try manager.resume()
        await manager.waitForPendingEffects()
        #expect(manager.activeSession?.revision == revision)
        #expect(activity.synced.count == 1)
    }

    @Test func failedSaveChangesNothingAndRunsNoEffects() async throws {
        let manager = makeManager()
        try manager.start(side: .left)
        await manager.waitForPendingEffects()
        let before = manager.activeSession
        repository.simulatedFailure = DiskFull()
        clock.advance(by: 60)
        #expect(throws: FeedingSessionError.self) { try manager.switchSide(to: .right) }
        await manager.waitForPendingEffects()
        #expect(manager.activeSession == before)
        #expect(activity.synced.count == 1)
        repository.simulatedFailure = nil
        #expect(try repository.activeSession() == before)
    }

    @Test func commandsReadTheStoreNotCachedState() throws {
        // Another writer (for example an intent handled by a second manager instance) changed the store.
        let manager = makeManager()
        try manager.start(side: .left)
        let other = FeedingSessionManager(repository: repository, clock: clock)
        clock.advance(by: 60)
        try other.switchSide(to: .right)
        clock.advance(by: 60)
        try manager.switchSide(to: .right)   // the store already says right: a no-op, not a new segment
        #expect(try repository.activeSession()?.segments.count == 2)
    }

    @Test func effectsRunInCommandOrder() async throws {
        let manager = makeManager()
        try manager.start(side: .left)
        clock.advance(by: 5)
        try manager.switchSide(to: .right)
        clock.advance(by: 5)
        try manager.pause()
        clock.advance(by: 5)
        try manager.end()
        await manager.waitForPendingEffects()
        #expect(activity.synced.map { $0?.revision } == [1, 2, 3, 4])
        #expect(activity.synced.map { $0?.status } == [.active, .active, .paused, .completed])
    }

    @Test func suggestedSideIsOppositeOfTheLastSideUsed() throws {
        let manager = makeManager()
        #expect(manager.suggestedNextSide == .left)
        #expect(manager.lastSide == nil)
        try manager.start(side: .left)
        clock.advance(by: 300)
        try manager.switchSide(to: .right)
        clock.advance(by: 300)
        try manager.end()
        #expect(manager.lastSide == .right)
        #expect(manager.suggestedNextSide == .left)

        // A fresh manager (app relaunch) remembers it from the store.
        let relaunched = FeedingSessionManager(repository: repository, clock: clock)
        #expect(relaunched.lastSide == .right)
        #expect(relaunched.suggestedNextSide == .left)
    }

    @Test func suggestedSideFollowsTheStartingSideSetting() throws {
        let manager = makeManager()
        manager.startingSide = StartingSideSuggestion(mode: .alwaysRight)
        #expect(manager.suggestedNextSide == .right)

        try manager.start(side: .left)
        clock.advance(by: 300)
        try manager.switchSide(to: .right)
        clock.advance(by: 300)
        try manager.end()

        manager.startingSide = StartingSideSuggestion()
        #expect(manager.suggestedNextSide == .left) // ended on the right
        manager.startingSide = StartingSideSuggestion(mode: .alternate, switchFrom: .started)
        #expect(manager.suggestedNextSide == .right) // started on the left
        manager.startingSide = StartingSideSuggestion(mode: .alwaysLeft)
        #expect(manager.suggestedNextSide == .left)
    }

    @Test func relaunchRestoresTheActiveSessionFromTheStore() throws {
        let manager = makeManager()
        try manager.start(side: .right)
        clock.advance(by: 25 * 60)
        let relaunched = FeedingSessionManager(repository: repository, clock: clock)
        #expect(relaunched.activeSession == manager.activeSession)
        #expect(approx(relaunched.activeSession?.feedingDuration(at: clock.now), 25 * 60))
    }

    @Test func undoEndRestoresTheRunningSessionWithANewerRevision() async throws {
        let manager = makeManager()
        try manager.start(side: .left)
        clock.advance(by: 300)
        let before = try manager.end()
        clock.advance(by: 4)
        try manager.restore(before)
        let restored = try #require(manager.activeSession)
        #expect(restored.status == .active)
        #expect(restored.segments == before.segments)
        #expect(restored.revision == 3)
        #expect(manager.lastCompletedSession == nil)
        await manager.waitForPendingEffects()
        #expect(activity.synced.last??.status == .active)
    }

    @Test func undoEndFromTheSummaryReopensTheFeedPausedWhereItEnded() async throws {
        let manager = makeManager()
        try manager.start(side: .left)
        clock.advance(by: 5 * 60)
        try manager.switchSide(to: .right)
        clock.advance(by: 3 * 60)
        try manager.end()
        let finished = try #require(manager.lastCompletedSession)
        // Earlier commands' syncs ran after later saves; only the reopen's sync is checked below.
        await manager.waitForPendingEffects()
        activity.sawUnsavedState = false

        clock.advance(by: 40) // on the summary
        let reopened = try manager.reopenPaused(sessionID: finished.id, notes: "Sleepy")

        #expect(reopened.id == finished.id)
        #expect(reopened.status == .paused)
        #expect(reopened.endedAt == nil)
        #expect(reopened.openSegment == nil)
        #expect(reopened.notes == "Sleepy")
        #expect(reopened.revision > finished.revision)
        #expect(approx(reopened.duration(on: .left, at: clock.now), 5 * 60))
        #expect(approx(reopened.duration(on: .right, at: clock.now), 3 * 60))
        #expect(manager.activeSession == reopened)
        #expect(manager.lastCompletedSession == nil)
        #expect(try repository.session(id: finished.id) == reopened)
        #expect(try repository.recentCompletedSessions(limit: 10).isEmpty)

        // The Live Activity goes from the since-last-feed count back to the paused feed.
        await manager.waitForPendingEffects()
        #expect(activity.synced.last == .some(reopened))
        #expect(!activity.sawUnsavedState)

        // Resuming carries on from where it ended.
        clock.advance(by: 60)
        try manager.resume()
        clock.advance(by: 60)
        #expect(approx(manager.activeSession?.duration(on: .right, at: clock.now), 4 * 60))
        #expect(manager.activeSession?.openSegment?.side == .right)
    }

    @Test func undoEndOfAPausedFeedKeepsItsTimes() throws {
        let manager = makeManager()
        try manager.start(side: .left)
        clock.advance(by: 120)
        try manager.pause()
        clock.advance(by: 300)
        try manager.end()
        let finished = try #require(manager.lastCompletedSession)

        let reopened = try manager.reopenPaused(sessionID: finished.id)
        #expect(reopened.segments == finished.segments)
        #expect(reopened.notes == finished.notes)
        #expect(approx(reopened.feedingDuration(at: clock.now), 120))
    }

    @Test func undoEndTwiceLeavesTheReopenedFeedAlone() throws {
        let manager = makeManager()
        try manager.start(side: .left)
        clock.advance(by: 60)
        try manager.end()
        let id = try #require(manager.lastCompletedSession?.id)
        let first = try manager.reopenPaused(sessionID: id)
        let second = try manager.reopenPaused(sessionID: id)
        #expect(second == first)
        #expect(manager.activeSession == first)
    }

    @Test func undoEndIsRefusedOnceAnotherFeedHasStarted() throws {
        let manager = makeManager()
        try manager.start(side: .left)
        clock.advance(by: 60)
        try manager.end()
        let ended = try #require(manager.lastCompletedSession)
        clock.advance(by: 60)
        try manager.start(side: .right)
        let other = try #require(manager.activeSession)
        #expect(throws: FeedingSessionError.conflictingSession(other.id)) {
            _ = try manager.reopenPaused(sessionID: ended.id)
        }
        #expect(try repository.session(id: ended.id) == ended)
        #expect(manager.activeSession == other)
    }

    @Test func undoEndOfADeletedFeedThrows() throws {
        let manager = makeManager()
        try manager.start(side: .left)
        clock.advance(by: 60)
        try manager.end()
        let id = try #require(manager.lastCompletedSession?.id)
        try manager.deleteCompleted(sessionID: id)
        #expect(throws: FeedingSessionError.sessionNotFound(id)) {
            _ = try manager.reopenPaused(sessionID: id)
        }
    }

    @Test func discardAndUndoDiscard() async throws {
        let manager = makeManager()
        try manager.start(side: .left)
        clock.advance(by: 60)
        let discarded = try manager.discardActive()
        #expect(manager.activeSession == nil)
        #expect(repository.sessions.isEmpty)
        await manager.waitForPendingEffects()
        #expect(activity.synced.last == .some(nil))

        try manager.restore(discarded)
        #expect(manager.activeSession?.id == discarded.id)
        #expect(manager.activeSession!.revision > discarded.revision)
    }

    @Test func restoreRefusesToCreateASecondActiveSession() throws {
        let manager = makeManager()
        try manager.start(side: .left)
        clock.advance(by: 60)
        let first = try manager.end()
        clock.advance(by: 60)
        try manager.start(side: .right)
        #expect(throws: FeedingSessionError.conflictingSession(manager.activeSession!.id)) {
            try manager.restore(first)
        }
    }

    @Test func endWithEarlierTimeMarksEstimate() throws {
        let manager = makeManager()
        try manager.start(side: .left)
        let start = clock.now
        clock.advance(by: 2 * 3600)
        try manager.end(at: start.addingTimeInterval(14 * 60))
        #expect(approx(manager.lastCompletedSession?.feedingDuration(at: clock.now), 14 * 60))
        #expect(manager.lastCompletedSession?.source == .recovered)
    }

    @Test func endWithoutSessionThrows() {
        let manager = makeManager()
        #expect(throws: SessionEngineError.noActiveSession) { try manager.end() }
        #expect(throws: SessionEngineError.noActiveSession) { try manager.discardActive() }
    }

    @Test func saveEditValidatesAndMarksManual() throws {
        let manager = makeManager()
        try manager.start(side: .left)
        clock.advance(by: 600)
        try manager.end()
        var edited = try #require(manager.lastCompletedSession)
        edited.segments[0].end = edited.segments[0].start.addingTimeInterval(300)
        edited.endedAt = edited.segments[0].end
        try manager.saveEdit(edited)
        let saved = try #require(try repository.session(id: edited.id))
        #expect(approx(saved.feedingDuration(at: clock.now), 300))
        #expect(saved.source == .manual)
        #expect(saved.revision == edited.revision + 1)

        var broken = saved
        broken.segments[0].end = broken.segments[0].start.addingTimeInterval(-10)
        #expect(throws: FeedingSessionError.self) { try manager.saveEdit(broken) }

        var reopened = saved
        reopened.status = .active
        #expect(throws: FeedingSessionError.statusChangeNotAllowed) { try manager.saveEdit(reopened) }
    }

    // MARK: Live Activity commands

    @Test func remoteCommandForTheActiveSessionApplies() async throws {
        let manager = makeManager()
        try manager.start(side: .left)
        let id = manager.activeSession!.id
        clock.advance(by: 120)
        await manager.applyRemote(.switchTo(.right), sessionID: id)
        #expect(manager.activeSession?.openSegment?.side == .right)
        #expect(activity.synced.last??.openSegment?.side == .right)
    }

    @Test func remoteCommandReplayedTwiceIsIdempotent() async throws {
        let manager = makeManager()
        try manager.start(side: .left)
        let id = manager.activeSession!.id
        clock.advance(by: 120)
        await manager.applyRemote(.pause, sessionID: id)
        await manager.applyRemote(.pause, sessionID: id)
        #expect(manager.activeSession?.status == .paused)
        #expect(manager.activeSession?.revision == 2)
    }

    @Test func remoteCommandForAStaleSessionIsIgnoredButResyncs() async throws {
        let manager = makeManager()
        try manager.start(side: .left)
        let current = manager.activeSession!
        await manager.waitForPendingEffects()
        await manager.applyRemote(.end, sessionID: UUID())
        #expect(manager.activeSession == current)
        #expect(activity.synced.last == .some(current))
    }

    @Test func remoteEndAfterCompletionIsIgnored() async throws {
        let manager = makeManager()
        try manager.start(side: .left)
        let id = manager.activeSession!.id
        clock.advance(by: 60)
        try manager.end()
        await manager.applyRemote(.end, sessionID: id)
        #expect(repository.sessions.count == 1)
        #expect(activity.synced.last == .some(manager.lastCompletedSession))
    }

    // MARK: Home Screen widget Left / Right

    @Test func remoteStartBeginsAFeedWhenNoneIsOpen() async throws {
        let manager = makeManager()
        await manager.startRemote(side: .right)
        #expect(manager.activeSession?.status == .active)
        #expect(manager.activeSession?.openSegment?.side == .right)
        #expect(activity.synced.last??.openSegment?.side == .right)
    }

    @Test func remoteStartSwitchesSidesAndNeverPauses() async throws {
        let manager = makeManager()
        await manager.startRemote(side: .left)
        let id = try #require(manager.activeSession?.id)
        let revision = manager.activeSession?.revision
        clock.advance(by: 120)
        // The running side again: nothing changes.
        await manager.startRemote(side: .left)
        #expect(manager.activeSession?.status == .active)
        #expect(manager.activeSession?.revision == revision)
        // The other side switches, in the same feed.
        await manager.startRemote(side: .right)
        #expect(manager.activeSession?.id == id)
        #expect(manager.activeSession?.openSegment?.side == .right)
    }

    @Test func remoteStartResumesAPausedFeedOnThatSide() async throws {
        let manager = makeManager()
        try manager.start(side: .left)
        clock.advance(by: 120)
        try manager.pause()
        clock.advance(by: 60)
        await manager.startRemote(side: .right)
        #expect(manager.activeSession?.status == .active)
        #expect(manager.activeSession?.openSegment?.side == .right)
        #expect(repository.sessions.count == 1)
    }

    @Test func feedsWillSyncRunsBeforeTheSideEffectsAndWithoutWaiting() async throws {
        let manager = makeManager()
        let seen = SnapshotRecorder()
        manager.feedsWillSync = { snapshot, _ in seen.snapshots.append(snapshot) }
        await manager.startRemote(side: .left, waitForEffects: false)
        // Reported as soon as it was saved, in order.
        #expect(seen.snapshots.count == 1)
        #expect(seen.snapshots.last??.openSegment?.side == .left)
        let id = try #require(manager.activeSession?.id)
        clock.advance(by: 60)
        await manager.applyRemote(.end, sessionID: id, waitForEffects: false)
        #expect(seen.snapshots.last??.status == .completed)
        await manager.waitForPendingEffects()
        #expect(activity.synced.last??.status == .completed)
    }

    // MARK: Since last feed

    @Test func endingKeepsSyncingTheFinishedFeedForTheSinceLastFeedCount() async throws {
        let manager = makeManager()
        try manager.start(side: .left)
        let id = manager.activeSession!.id
        clock.advance(by: 5 * 60)
        await manager.applyRemote(.end, sessionID: id)
        let finished = try #require(manager.lastCompletedSession)
        #expect(activity.synced.last == .some(finished))

        // Every foreground re-syncs it, rather than clearing the activity.
        await manager.reload()
        #expect(activity.synced.last == .some(finished))
    }

    @Test func discardingTheRunningFeedGoesBackToThePreviousFeed() async throws {
        let manager = makeManager()
        try manager.start(side: .left)
        clock.advance(by: 60)
        try manager.end()
        let previous = try #require(manager.lastCompletedSession)
        clock.advance(by: 3600)
        try manager.start(side: .right)
        _ = try manager.discardActive()
        await manager.waitForPendingEffects()
        #expect(activity.synced.last == .some(previous))
    }

    @Test func deletingTheLatestFeedCountsFromTheOneBefore() async throws {
        let manager = makeManager()
        try manager.start(side: .left)
        clock.advance(by: 60)
        try manager.end()
        let earlier = try #require(manager.lastCompletedSession)
        clock.advance(by: 3600)
        try manager.start(side: .right)
        clock.advance(by: 60)
        try manager.end()
        let latest = try #require(manager.lastCompletedSession)
        _ = try manager.deleteCompleted(sessionID: latest.id)
        await manager.waitForPendingEffects()
        #expect(activity.synced.last == .some(earlier))
    }

    // MARK: Bottles in the since-last-feed count

    @Test func everyIdleSyncCarriesTheLatestBottle() async throws {
        let manager = makeManager()
        try manager.start(side: .left)
        clock.advance(by: 60)
        try manager.end()
        clock.advance(by: 3600)
        let bottle = try logBottle(minutes: 10)
        await manager.bottlesDidChange()
        #expect(activity.synced.last == .some(manager.lastCompletedSession))
        #expect(activity.syncedBottles.last == .some(bottle))

        // Foreground re-syncs keep it.
        await manager.reload()
        #expect(activity.syncedBottles.last == .some(bottle))

        // Deleted: the sync no longer has a bottle, so the count goes back to the breastfeed.
        try bottles.deleteBottle(id: bottle.id)
        await manager.bottlesDidChange()
        #expect(activity.syncedBottles.last == .some(nil))
    }

    @Test func aNewlyLoggedBottleShowsTheActivityOnlyIfItIsTheLatestFeed() async throws {
        let manager = makeManager()
        try manager.start(side: .left)
        clock.advance(by: 60)
        try manager.end()
        clock.advance(by: 3600)

        let latest = try logBottle()
        await manager.bottlesDidChange(logged: latest.id)
        #expect(activity.syncedModes.last == .show)

        // Edits, deletes and foreground syncs only update what's showing.
        await manager.bottlesDidChange()
        #expect(activity.syncedModes.last == .update)
        await manager.reload()
        #expect(activity.syncedModes.last == .update)

        // A bottle entered for earlier than the latest feed doesn't bring the activity back.
        let older = try logBottle(startingIn: -1800)
        await manager.bottlesDidChange(logged: older.id)
        #expect(activity.syncedModes.last == .update)
        try bottles.deleteBottle(id: latest.id)
        let olderThanBreast = try logBottle(startingIn: -7200)
        await manager.bottlesDidChange(logged: olderThanBreast.id)
        #expect(activity.syncedModes.last == .update)
    }

    @Test func anAddedBreastfeedShowsTheActivityOnlyIfItIsTheLatestFeed() async throws {
        let manager = makeManager()
        let t = clock.now
        let latest = SessionSnapshot(
            status: .completed, segments: [Segment(side: .left, start: t - 600, end: t - 300)],
            startedAt: t - 600, endedAt: t - 300
        )
        try manager.addFeed(latest)
        await manager.waitForPendingEffects()
        #expect(activity.syncedModes.last == .show)
        #expect(activity.synced.last??.id == latest.id)

        let older = SessionSnapshot(
            status: .completed, segments: [Segment(side: .right, start: t - 7200, end: t - 6900)],
            startedAt: t - 7200, endedAt: t - 6900
        )
        try manager.addFeed(older)
        await manager.waitForPendingEffects()
        #expect(activity.syncedModes.last == .update)

        // Undo (restore) never asks to show it.
        let deleted = try manager.deleteCompleted(sessionID: latest.id)
        try manager.restore(deleted)
        await manager.waitForPendingEffects()
        #expect(activity.syncedModes.last == .update)
    }

    @Test func refreshAsksForAFreshActivityEvenDuringAFeed() async throws {
        let manager = makeManager()
        await manager.refreshLiveActivity()
        #expect(activity.syncedModes.last == .refresh)
        #expect(activity.synced.last == .some(nil))

        try manager.start(side: .left)
        await manager.refreshLiveActivity()
        #expect(activity.syncedModes.last == .refresh)
        #expect(activity.synced.last == .some(manager.activeSession))
    }

    @Test func aBottleIsTheLastFeedEvenWithNoBreastfeeds() async throws {
        let manager = makeManager()
        let bottle = try logBottle()
        await manager.bottlesDidChange()
        #expect(activity.synced.last == .some(nil))
        #expect(activity.syncedBottles.last == .some(bottle))
    }

    @Test func bottleChangesDuringAFeedLeaveItsActivityAlone() async throws {
        let manager = makeManager()
        try manager.start(side: .left)
        await manager.waitForPendingEffects()
        let syncs = activity.synced.count
        _ = try logBottle(startingIn: -600)
        await manager.bottlesDidChange()
        #expect(activity.synced.count == syncs)
    }

    /// Reminders move before the Live Activity updates: when iOS wakes the app in the background
    /// (a Lock Screen button, a feed from the other phone) it may suspend it again before slower
    /// Live Activity work is done, and a reminder left behind fires for an old feed.
    @Test func remindersMoveBeforeTheLiveActivityUpdates() async throws {
        let order = EffectOrder()
        let manager = FeedingSessionManager(
            repository: repository, clock: clock, liveActivity: order, reminders: order, bottles: bottles
        )
        try manager.start(side: .left)
        clock.advance(by: 10 * 60)
        _ = try manager.end()
        await manager.waitForPendingEffects()
        await manager.reload()
        #expect(order.events == ["reminders", "liveActivity", "reminders", "liveActivity", "reminders", "liveActivity"])
    }
}

@MainActor
@Suite("RecoveryCoordinator")
struct RecoveryCoordinatorTests {
    let clock = TestClock()
    let engine = SessionEngine()

    @Test func reconcileOnLaunchRestoresAndSyncsTheActivity() async throws {
        let s = try engine.apply(.start(.left), to: nil, at: clock.instant()).snapshot
        let repository = InMemoryFeedingRepository(sessions: [s])
        let activity = RecordingLiveActivity()
        clock.advance(by: 10 * 60)
        let manager = FeedingSessionManager(repository: repository, clock: clock, liveActivity: activity)
        let recovery = RecoveryCoordinator(manager: manager)
        await recovery.reconcile()
        #expect(manager.activeSession == s)
        #expect(manager.recoveryPrompt == nil)
        #expect(activity.synced == [s])
    }

    @Test func forgottenTimerPromptsAndKeepGoingDismisses() async throws {
        let s = try engine.apply(.start(.left), to: nil, at: clock.instant()).snapshot
        let repository = InMemoryFeedingRepository(sessions: [s])
        let manager = FeedingSessionManager(repository: repository, clock: clock)
        let recovery = RecoveryCoordinator(manager: manager)
        clock.advance(by: 3 * 3600)
        await recovery.reconcile()
        #expect(manager.recoveryPrompt?.reason == .longRunning)

        manager.dismissRecovery()
        #expect(manager.recoveryPrompt == nil)
        await recovery.reconcile()
        #expect(manager.recoveryPrompt == nil)
        // Never discarded automatically, and the feed itself is unchanged.
        #expect(manager.activeSession?.segments == s.segments)
        #expect(manager.activeSession?.revision == s.revision)

        // The answer survives the app being terminated and relaunched.
        clock.advance(by: 10 * 60)
        let relaunched = FeedingSessionManager(repository: repository, clock: clock)
        await RecoveryCoordinator(manager: relaunched).reconcile()
        #expect(relaunched.recoveryPrompt == nil)
        // …and "still feeding?" counts again from the answer.
        clock.advance(by: 40 * 60)
        await RecoveryCoordinator(manager: relaunched).reconcile()
        #expect(relaunched.recoveryPrompt?.reason == .longRunning)
    }

    @Test func backwardsClockChangeOnAMultiSegmentFeedIsFixable() async throws {
        // L 9:00–9:55, R from 10:00; at 10:30 the clock is set back 2 h.
        let repository = InMemoryFeedingRepository()
        let manager = FeedingSessionManager(repository: repository, clock: clock)
        let recovery = RecoveryCoordinator(manager: manager)
        try manager.start(side: .left)
        clock.advance(by: 55 * 60)
        try manager.pause()
        clock.advance(by: 5 * 60)
        try manager.switchSide(to: .right)
        clock.advance(by: 30 * 60)
        clock.jumpWall(by: -2 * 3600)

        await recovery.reconcile()
        let prompt = try #require(manager.recoveryPrompt)
        #expect(prompt.reason == .clockChanged)
        #expect(SessionEngine.endTimeRange(for: prompt.session, now: clock.now) == nil)

        try manager.adjustStart(to: try #require(prompt.correctedStart))
        let fixed = try #require(manager.activeSession)
        #expect(approx(fixed.segments[0].duration(at: clock.now), 55 * 60))
        #expect(approx(fixed.duration(on: .right, at: clock.now), 30 * 60))
        #expect(SessionValidator.isValid(fixed, now: clock.now))
        await recovery.reconcile()
        #expect(manager.recoveryPrompt == nil)

        try manager.end()
        #expect(approx(manager.lastCompletedSession?.feedingDuration(at: clock.now), 85 * 60))
    }

    @Test func futureStartAfterARebootOffersAFixAndEndingWorksAfterIt() async throws {
        let repository = InMemoryFeedingRepository()
        let manager = FeedingSessionManager(repository: repository, clock: clock)
        let recovery = RecoveryCoordinator(manager: manager)
        try manager.start(side: .left)
        clock.advance(by: 10 * 60)
        try manager.switchSide(to: .right)
        clock.advance(by: 5 * 60)
        clock.reboot()
        clock.jumpWall(by: -3600)

        await recovery.reconcile()
        let prompt = try #require(manager.recoveryPrompt)
        #expect(prompt.reason == .futureStart)
        #expect(prompt.correctedStart == clock.now)

        try manager.adjustStart(to: prompt.correctedStart!)
        #expect(manager.activeSession?.openSegment?.start == clock.now)
        #expect(approx(manager.activeSession?.duration(on: .left, at: clock.now), 10 * 60))
        clock.advance(by: 120)
        try manager.end()
        let done = try #require(manager.lastCompletedSession)
        #expect(SessionValidator.isValid(done, now: clock.now))
        #expect(approx(done.duration(on: .right, at: clock.now), 120))
    }

    @Test func promptIsNotPublishedForASessionThatChangedDuringTheActivitySync() async throws {
        let s = try engine.apply(.start(.left), to: nil, at: clock.instant()).snapshot
        let repository = InMemoryFeedingRepository(sessions: [s])
        let activity = EndingDuringSync()
        let manager = FeedingSessionManager(repository: repository, clock: clock, liveActivity: activity)
        activity.manager = manager
        clock.advance(by: 3 * 3600)
        await RecoveryCoordinator(manager: manager).reconcile()
        #expect(manager.activeSession == nil)
        #expect(manager.recoveryPrompt == nil)
    }

    @Test func endingAtTheSuggestedTimeResolvesThePrompt() async throws {
        // Seed history so the suggestion uses this baby's typical segment (8 min).
        let t0 = clock.now.addingTimeInterval(-86_400)
        let history = SessionSnapshot(
            status: .completed,
            segments: [Segment(side: .right, start: t0, end: t0 + 480)],
            startedAt: t0, endedAt: t0 + 480
        )
        let s = try engine.apply(.start(.left), to: nil, at: clock.instant()).snapshot
        let repository = InMemoryFeedingRepository(sessions: [history, s])
        let manager = FeedingSessionManager(repository: repository, clock: clock)
        let recovery = RecoveryCoordinator(manager: manager)
        clock.advance(by: 4 * 3600)
        await recovery.reconcile()
        let prompt = try #require(manager.recoveryPrompt)
        #expect(prompt.suggestedEnd == s.startedAt + 480)

        try manager.end(at: prompt.suggestedEnd)
        #expect(manager.recoveryPrompt == nil)
        #expect(approx(manager.lastCompletedSession?.feedingDuration(at: clock.now), 480))
        #expect(manager.lastCompletedSession?.source == .recovered)
    }

    @Test func clockChangeIsFlaggedPersistedAndCorrectable() async throws {
        let s = try engine.apply(.start(.left), to: nil, at: clock.instant()).snapshot
        let repository = InMemoryFeedingRepository(sessions: [s])
        let manager = FeedingSessionManager(repository: repository, clock: clock)
        let recovery = RecoveryCoordinator(manager: manager)
        clock.advance(by: 7 * 60)
        clock.jumpWall(by: 3600)
        await recovery.reconcile()
        let prompt = try #require(manager.recoveryPrompt)
        #expect(prompt.reason == .clockChanged)
        #expect(try repository.activeSession()?.needsReview == true)

        try manager.adjustStart(to: try #require(prompt.correctedStart))
        #expect(approx(manager.activeSession?.feedingDuration(at: clock.now), 7 * 60))
        await recovery.reconcile()
        #expect(manager.recoveryPrompt == nil)
    }

    @Test func duplicatesAreRepairedOnLaunch() async throws {
        let a = try engine.apply(.start(.left), to: nil, at: clock.instant()).snapshot
        clock.advance(by: 600)
        let b = try engine.apply(.start(.right), to: nil, at: clock.instant()).snapshot
        let repository = InMemoryFeedingRepository(sessions: [a, b])
        let manager = FeedingSessionManager(repository: repository, clock: clock)
        await RecoveryCoordinator(manager: manager).reconcile()
        #expect(try repository.openSessions().map(\.id) == [b.id])
        #expect(try repository.session(id: a.id)?.needsReview == true)
        #expect(manager.activeSession?.id == b.id)
        #expect(manager.lastCompletedSession?.id == a.id)
    }

    @Test func storeFailureIsReportedWithoutLosingState() async throws {
        let clock = TestClock()
        let a = try engine.apply(.start(.left), to: nil, at: clock.instant()).snapshot
        clock.advance(by: 600)
        let b = try engine.apply(.start(.right), to: nil, at: clock.instant()).snapshot
        let repository = InMemoryFeedingRepository(sessions: [a, b])
        repository.simulatedFailure = DiskFull()
        let manager = FeedingSessionManager(repository: repository, clock: clock)
        let recovery = RecoveryCoordinator(manager: manager)
        await recovery.reconcile()
        #expect(recovery.lastError != nil)
        #expect(try repository.openSessions().count == 2)
    }
}

@MainActor
final class SnapshotRecorder {
    var snapshots: [SessionSnapshot?] = []
}
