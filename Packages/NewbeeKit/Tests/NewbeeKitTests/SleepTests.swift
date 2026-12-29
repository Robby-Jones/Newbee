import Foundation
import Testing
@testable import NewbeeKit

private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

/// 2026-12-28 00:00 UTC.
private let midnight = utc.date(from: DateComponents(year: 2026, month: 12, day: 28))!

private func at(_ hour: Double) -> Date { midnight.addingTimeInterval(hour * 3600) }

@MainActor
@Suite("Sleep timer")
struct SleepLogTests {
    let clock = TestClock(wall: at(13))
    let repository = InMemorySleepRepository()

    private func makeLog() -> SleepLog { SleepLog(repository: repository, clock: clock) }

    @Test func startThenWakeSavesOneFinishedSleep() throws {
        let log = makeLog()
        try log.start()
        #expect(log.running?.startedAt == at(13))
        #expect(log.latest == nil)

        clock.advance(by: 45 * 60)
        let result = try log.wake()
        #expect(log.running == nil)
        #expect(result?.saved.endedAt == at(13.75))
        #expect(log.latest == result?.saved)
        #expect(repository.entries.count == 1)
    }

    @Test func startingTwiceKeepsTheFirstTimer() throws {
        let log = makeLog()
        try log.start()
        let first = log.running
        clock.advance(by: 60)
        #expect(try log.start() == nil)
        #expect(log.running == first)
        #expect(repository.entries.count == 1)
    }

    @Test func wakingWhileAwakeOrFromAnOldButtonChangesNothing() throws {
        let log = makeLog()
        #expect(try log.wake() == nil)
        try log.start()
        #expect(try log.wake(id: UUID()) == nil)
        #expect(log.running != nil)
        #expect(try log.wake(id: log.running?.id) != nil)
    }

    @Test func aRunningSleepSurvivesARelaunch() throws {
        try makeLog().start()
        clock.advance(by: 3600)
        let relaunched = makeLog()
        #expect(relaunched.running?.startedAt == at(13))
        #expect(relaunched.running?.duration(at: clock.now) == 3600)
    }

    /// Both parents tapped Start before their phones synced.
    @Test func wakingMergesADuplicateTimerIntoTheOneThatStartedFirst() throws {
        let mine = SleepEntry(startedAt: at(13))
        let theirs = SleepEntry(startedAt: at(12.95))
        try repository.save(mine, modifiedAt: at(13))
        try repository.save(theirs, modifiedAt: at(13))
        let log = makeLog()
        #expect(log.running?.id == theirs.id)

        clock.advance(by: 3600)
        try log.wake(id: mine.id)
        #expect(log.running == nil)
        #expect(repository.entries.keys.sorted { $0.uuidString < $1.uuidString } == [theirs.id])
    }

    @Test func aTimerLeftRunningForDaysCanStillBeStopped() throws {
        let log = makeLog()
        try log.start()
        clock.advance(by: 50 * 3600)
        #expect(try log.wake() != nil)
        #expect(log.running == nil)
    }

    @Test func aClockSetBackNeverSavesANegativeSleep() throws {
        let log = makeLog()
        try log.start()
        clock.advance(by: -600)
        let saved = try log.wake()?.saved
        #expect(saved?.duration(at: clock.now) == 0)
    }

    @Test func undoOfWokeUpKeepsTheTimerRunningFromTheSameStart() throws {
        let log = makeLog()
        try log.start()
        clock.advance(by: 600)
        guard let result = try log.wake() else {
            Issue.record("Expected the sleep to end")
            return
        }
        try log.undo(result)
        #expect(log.running?.startedAt == at(13))
        #expect(log.latest == nil)
    }

    @Test func undoOfStartAndDeleteAndRestore() throws {
        let log = makeLog()
        guard let started = try log.start() else {
            Issue.record("Expected the timer to start")
            return
        }
        try log.undo(started)
        #expect(repository.entries.isEmpty)

        let saved = try log.save(log.newDraft()).saved
        #expect(log.latest == saved)
        let deleted = try log.delete(id: saved.id)
        #expect(log.latest == nil)
        try log.restore(try #require(deleted))
        #expect(log.latest == saved)
    }

    @Test func aFailedSaveChangesNothing() throws {
        struct DiskFull: Error {}
        let log = makeLog()
        repository.simulatedFailure = DiskFull()
        #expect(throws: DiskFull.self) { try log.start() }
        #expect(log.running == nil)
    }

    @Test func editingMovesTheStartOfARunningSleep() throws {
        let log = makeLog()
        try log.start()
        guard let id = log.running?.id, var draft = try log.editDraft(id: id) else {
            Issue.record("Expected a running sleep to edit")
            return
        }
        #expect(draft.isEditing && draft.endedAt == nil)
        draft.startedAt = at(12.5)
        draft.notes = "  In the stroller \n"
        try log.save(draft)
        #expect(log.running?.id == id)
        #expect(log.running?.startedAt == at(12.5))
        #expect(log.running?.notes == "In the stroller")
    }

    @Test func rulesRefuseImpossibleTimes() {
        let log = makeLog()
        func problems(_ start: Double, _ end: Double?) -> [SleepValidationError] {
            log.problems(with: SleepDraft(startedAt: at(start), endedAt: end.map(at)))
        }
        #expect(problems(11, 12).isEmpty)
        #expect(problems(11, nil).isEmpty)
        #expect(problems(14, nil) == [.startInFuture])
        #expect(problems(12, 14) == [.endInFuture])
        #expect(problems(12, 12) == [.endNotAfterStart])
        #expect(problems(12, 11) == [.endNotAfterStart])
        #expect(problems(-12, 12.5) == [.tooLong(maximumSeconds: 86_400)])
        #expect(log.newDraft(endingAt: at(20)).endedAt == at(13))
    }

    @Test func aSecondSleepCantBeLeftRunning() throws {
        let log = makeLog()
        try log.start()
        clock.advance(by: 600)
        let second = SleepDraft(startedAt: at(12), endedAt: nil)
        #expect(log.problems(with: second) == [.alreadyAsleep])
        #expect(throws: SleepValidationError.alreadyAsleep) { try log.save(second) }
        guard let id = log.running?.id, let own = try log.editDraft(id: id) else {
            Issue.record("Expected a running sleep to edit")
            return
        }
        #expect(log.problems(with: own).isEmpty)
    }

    @Test(arguments: [(5.9, SleepPeriod.night), (6, .nap), (13, .nap), (18.9, .nap), (19, .night), (23, .night)])
    func startTimeDecidesNapOrNight(hour: Double, expected: SleepPeriod) {
        #expect(SleepEntry(startedAt: at(hour)).period(calendar: utc) == expected)
    }
}

@Suite("Wake-up reminder")
struct WakeUpReminderTests {
    let planner = ReminderPlanner(calendar: utc)
    let on = WakeUpReminderSettings(isEnabled: true, interval: 2 * 3600)
    let sleeping = SleepEntry(startedAt: at(13))

    @Test func firesTheSetTimeAfterTheBabyFellAsleep() {
        let reminder = planner.wakeUp(settings: on, running: sleeping, now: at(13))
        #expect(reminder == PlannedReminder(kind: .wakeUp, fireDate: at(15), anchor: at(13)))
    }

    @Test func offByDefaultAndSilentWhenAwakeOrAlreadyPast() {
        #expect(!WakeUpReminderSettings().isEnabled)
        #expect(planner.wakeUp(settings: WakeUpReminderSettings(), running: sleeping, now: at(13)) == nil)
        #expect(planner.wakeUp(settings: on, running: nil, now: at(13)) == nil)
        #expect(planner.wakeUp(settings: on, running: SleepEntry(startedAt: at(12), endedAt: at(13)), now: at(13)) == nil)
        #expect(planner.wakeUp(settings: on, running: sleeping, now: at(15)) == nil)
    }

    /// 2:00 AM is inside the default quiet hours (10 PM to 6 AM).
    @Test func quietHoursDontHoldIt() {
        let night = SleepEntry(startedAt: at(24))
        #expect(planner.wakeUp(settings: on, running: night, now: at(24))?.fireDate == at(26))
    }

    @Test func onlyTheParentOffDutyIsLeftToSleep() {
        #expect(planner.wakeUp(settings: on, running: sleeping, duty: .offDuty(until: at(16)), now: at(13)) == nil)
        #expect(planner.wakeUp(settings: on, running: sleeping, duty: .offDuty(until: at(14)), now: at(13)) != nil)
        #expect(planner.wakeUp(settings: on, running: sleeping, duty: .onDuty(until: at(16)), now: at(13)) != nil)
    }

    @Test func aFiredReminderIsClearedOnceTheBabyIsAwake() {
        func outdated(_ running: SleepEntry?, anchor: Double = 13) -> Bool {
            ReminderPlanner.deliveredReminderIsOutdated(.wakeUp, anchor: at(anchor), lastFeed: nil, active: nil, sleeping: running)
        }
        #expect(outdated(nil))
        #expect(!outdated(sleeping))
        #expect(outdated(sleeping, anchor: 12))
    }

    @Test func choicesRunFromHalfAnHourToFiveHours() {
        #expect(WakeUpReminderSettings.intervalChoices.first == 1800)
        #expect(WakeUpReminderSettings.intervalChoices.last == 18_000)
        #expect(WakeUpReminderSettings.intervalChoices.contains(WakeUpReminderSettings().interval))
    }
}

@Suite("Sleep in History and sync")
struct SleepHistoryTests {
    private func feed(_ hour: Double) -> FeedEntry {
        FeedEntry(id: UUID(), start: at(hour), end: nil, details: .bottle(BottleSummary(contents: .formula, amountML: 90)))
    }

    @Test func finishedSleepInterleavesWithoutChangingFeedGaps() {
        let feeds = [feed(1), feed(4)]
        let nap = SleepEntry(startedAt: at(2), endedAt: at(3))
        let running = SleepEntry(startedAt: at(5))
        let items = HistoryTimeline.days(feeds: feeds, pumps: [], sleeps: [running, nap], calendar: utc).flatMap(\.items)
        #expect(items.map(\.id) == [feeds[1].id, nap.id, feeds[0].id])
        if case .feed(let row) = items[0] {
            #expect(approx(row.sincePrevious, 3 * 3600, tolerance: 1e-3))
        } else {
            Issue.record("Expected the newest item to be a feed")
        }
    }

    @Test func sleepHasItsOwnFilter() {
        let feeds = [feed(1)]
        let nap = SleepEntry(startedAt: at(2), endedAt: at(3))
        func ids(_ filter: FeedFilter) -> [UUID] {
            HistoryTimeline.days(feeds: feeds, pumps: [], sleeps: [nap], filter: filter, calendar: utc).flatMap(\.items).map(\.id)
        }
        #expect(ids(.sleep) == [nap.id])
        #expect(ids(.bottle) == [feeds[0].id])
        #expect(FeedFilter.all.contains(.sleep) && FeedFilter.kinds.contains(.sleep))
        #expect(!FeedFilter.sleep.includes(feeds[0]))
    }

    @Test func recentIncludesSleep() {
        let nap = SleepEntry(startedAt: at(2), endedAt: at(3))
        let recent = HistoryTimeline.recent(feeds: [feed(1)], pumps: [], sleeps: [nap], now: at(6))
        #expect(recent.first?.id == nap.id)
    }

    @Test func payloadSurvivesARoundTrip() {
        let payload = SleepPayload(
            id: UUID(), startedAt: at(13), endedAt: at(14), timeZoneID: "America/New_York", notes: "Crib",
            createdAt: at(13), modifiedAt: at(14)
        )
        let content = payload.content()
        #expect(SleepPayload.decode(content) == payload)
        #expect(payload.key == SyncKey(kind: .sleep, id: payload.id))
        #expect(SyncRecordKind(rawValue: "Sleep") == .sleep)

        var changed = payload
        changed.endedAt = nil
        #expect(changed.fingerprint() != payload.fingerprint())
    }
}
