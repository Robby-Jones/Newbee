import Foundation
import NewbeeKit
import NewbeeShared
import SwiftData
import Testing
@testable import Newbee

/// In-memory stand-in for ActivityKit.
@MainActor
final class FakeSleepActivityClient: SleepActivityClient {
    var areActivitiesEnabled = true
    /// What iOS does while the app is in the background.
    var refusesRequests = false
    var onUserDismissal: (@MainActor (UUID) -> Void)?
    private(set) var activities: [SleepActivityRecord] = []
    private(set) var staleDates: [String: Date] = [:]
    private var nextID = 1

    struct Refused: Error {}

    func records() -> [SleepActivityRecord] { activities }

    func request(_ state: SleepActivityAttributes.ContentState, staleDate: Date?) throws {
        if refusesRequests { throw Refused() }
        let id = "sleep-\(nextID)"
        nextID += 1
        activities.append(SleepActivityRecord(id: id, state: state, isLive: true))
        staleDates[id] = staleDate
    }

    func update(id: String, state: SleepActivityAttributes.ContentState, staleDate: Date?) async {
        await Task.yield()
        guard let index = activities.firstIndex(where: { $0.id == id }) else { return }
        activities[index].state = state
        staleDates[id] = staleDate
    }

    func end(id: String) async {
        await Task.yield()
        activities.removeAll { $0.id == id }
    }

    func swipeAway() {
        for activity in activities { onUserDismissal?(activity.state.sleepID) }
        activities = []
    }

    /// iOS ended it at the 8-hour limit; it stays on the Lock Screen for a while.
    func reachEightHours() {
        for index in activities.indices { activities[index].isLive = false }
    }
}

/// The sleep timer end to end, apart from ActivityKit and UserNotifications themselves: the timer,
/// its Live Activity, the "Time to wake up" reminder and the "Woke up" button.
@MainActor
@Suite("Sleep timer")
struct SleepTimerTests {
    let clock = TestClock()
    let notifications = FakeNotificationClient()
    let activity = FakeSleepActivityClient()

    var wakeUpID: String { PlannedReminder.identifier(for: .wakeUp) }

    func makeDependencies(remindAfter interval: TimeInterval? = 7_200) throws -> AppDependencies {
        let defaults = try #require(UserDefaults(suiteName: "NewbeeTests.\(UUID().uuidString)"))
        let dependencies = AppDependencies(
            clock: clock, storage: .inMemory, sleepActivityClient: activity, notifications: notifications, defaults: defaults
        )
        if let interval {
            dependencies.preferences.wakeUpReminder = WakeUpReminderSettings(isEnabled: true, interval: interval)
        }
        return dependencies
    }

    func startSleep(_ dependencies: AppDependencies) async throws -> UUID {
        try dependencies.sleepLog.start()
        await dependencies.sleepDidChange()
        return try #require(dependencies.sleepLog.running?.id)
    }

    // MARK: - Reminder

    @Test func theReminderFiresASetTimeAfterFallingAsleep() async throws {
        let dependencies = try makeDependencies()
        let context = try #require(dependencies.modelContainer).mainContext
        context.insert(Baby(name: "Ella"))
        let start = clock.now
        _ = try await startSleep(dependencies)

        let reminder = try #require(await notifications.pending[wakeUpID])
        #expect(reminder.fireDate == start.addingTimeInterval(7_200))
        #expect(reminder.title == "Time to wake up")
        #expect(reminder.body.hasPrefix("Ella has been asleep for 2 h"))
    }

    @Test func wakingUpCancelsTheReminderAndClearsOneThatFired() async throws {
        let dependencies = try makeDependencies()
        _ = try await startSleep(dependencies)
        clock.advance(by: 7_300)
        await notifications.markDelivered(wakeUpID)
        await dependencies.sleepDidChange()
        #expect(await notifications.delivered[wakeUpID] != nil)

        try dependencies.sleepLog.wake()
        await dependencies.sleepDidChange()
        #expect(await notifications.pending[wakeUpID] == nil)
        #expect(await notifications.delivered[wakeUpID] == nil)
    }

    @Test func quietHoursDontHoldTheReminder() async throws {
        let dependencies = try makeDependencies()
        dependencies.preferences.reminders.isEnabled = true
        dependencies.preferences.reminders.quietHours = QuietHours(startMinute: 0, endMinute: 23 * 60 + 59)
        let start = clock.now
        _ = try await startSleep(dependencies)
        #expect(await notifications.pending[wakeUpID]?.fireDate == start.addingTimeInterval(7_200))
    }

    @Test func noReminderWhileTheSettingIsOff() async throws {
        let dependencies = try makeDependencies(remindAfter: nil)
        _ = try await startSleep(dependencies)
        #expect(await notifications.pending[wakeUpID] == nil)
        #expect(activity.activities.first?.state.remindAt == nil)
    }

    // MARK: - Live Activity

    @Test func theLiveActivityRunsFromFallingAsleepToWakingUp() async throws {
        let dependencies = try makeDependencies()
        let start = clock.now
        let id = try await startSleep(dependencies)
        #expect(activity.activities.count == 1)
        let shown = try #require(activity.activities.first)
        #expect(shown.state.sleepID == id)
        #expect(shown.state.startedAt == start)
        #expect(shown.state.remindAt == start.addingTimeInterval(7_200))
        // Going stale at the reminder is what redraws it as "Time to wake up".
        #expect(activity.staleDates[shown.id] == start.addingTimeInterval(7_200))

        // A new reminder time reaches the activity already on screen.
        dependencies.preferences.wakeUpReminder.interval = 10_800
        await dependencies.sleepDidChange()
        #expect(activity.activities.map(\.id) == [shown.id])
        #expect(activity.activities.first?.state.remindAt == start.addingTimeInterval(10_800))

        clock.advance(by: 3_600)
        try dependencies.sleepLog.wake()
        await dependencies.sleepDidChange()
        #expect(activity.activities.isEmpty)
    }

    /// iOS starts Live Activities only while the app is open, and ends them after 8 hours.
    @Test func comingForwardStartsAnActivityThatIsMissing() async throws {
        let dependencies = try makeDependencies()
        activity.refusesRequests = true
        _ = try await startSleep(dependencies)
        #expect(activity.activities.isEmpty)

        activity.refusesRequests = false
        await dependencies.sleepDidReload()
        #expect(activity.activities.count == 1)

        clock.advance(by: 9 * 3_600)
        activity.reachEightHours()
        await dependencies.sleepDidReload()
        #expect(activity.activities.count == 1)
        #expect(activity.activities.first?.isLive == true)
    }

    @Test func aSwipedAwayActivityStaysAwayUntilRefreshed() async throws {
        let dependencies = try makeDependencies()
        _ = try await startSleep(dependencies)
        activity.swipeAway()
        await dependencies.sleepDidReload()
        #expect(activity.activities.isEmpty)

        await dependencies.sleepActivity?.refresh()
        #expect(activity.activities.count == 1)
    }

    // MARK: - "Woke up" on the Lock Screen

    @Test func theButtonSavesTheSleepOnce() async throws {
        let dependencies = try makeDependencies()
        let start = clock.now
        let id = try await startSleep(dependencies)
        clock.advance(by: 2_700)
        await dependencies.wakeUp(sleepID: id)
        clock.advance(by: 5)
        await dependencies.wakeUp(sleepID: id)

        let saved = try #require(dependencies.sleepLog.latest)
        #expect(saved.id == id)
        #expect(saved.startedAt == start)
        #expect(saved.duration(at: clock.now) == 2_700)
        #expect(dependencies.sleepLog.running == nil)
        #expect(activity.activities.isEmpty)
        #expect(await notifications.pending[wakeUpID] == nil)
    }

    @Test func theButtonIsConnectedAtLaunch() {
        #expect(SleepActivityIntentRouter.registeredHandler === AppDependencies.shared)
        #expect(AppDependencies.shared.sleepActivity != nil)
    }

    // MARK: - Home

    @Test func aDoubleTapOnStartDoesNotEndTheSleep() throws {
        let model = SleepUIModel(log: try makeDependencies().sleepLog)
        model.start()
        clock.advance(by: 0.3)
        model.wake()
        #expect(model.running != nil)

        clock.advance(by: 600)
        model.wake()
        clock.advance(by: 0.3)
        model.start()
        #expect(model.running == nil)
        #expect(model.log.latest != nil)
    }

    @Test func undoPutsTheSleepBack() throws {
        var changes = 0
        let model = SleepUIModel(log: try makeDependencies().sleepLog, onChange: { changes += 1 })
        model.start()
        clock.advance(by: 600)
        model.wake()
        #expect(model.awakeTime(at: clock.now.addingTimeInterval(120)) == 120)
        model.undo()
        #expect(model.running != nil)
        #expect(model.log.latest == nil)

        let id = try #require(model.running?.id)
        model.delete(id: id)
        #expect(model.running == nil)
        model.undo()
        #expect(model.running?.id == id)
        #expect(changes == 5)
    }

    // MARK: - Store

    @Test func theStoreKeepsEverythingAndListsFinishedSleep() throws {
        let container = try makeInMemoryContainer()
        let repository = SwiftDataSleepRepository(container: container)
        let nap = SleepEntry(
            startedAt: clock.now.addingTimeInterval(-7_200), endedAt: clock.now.addingTimeInterval(-3_600),
            notes: "Crib", timeZoneID: "America/New_York"
        )
        let running = SleepEntry(startedAt: clock.now)
        try repository.save(nap, modifiedAt: clock.now)
        try repository.save(running, modifiedAt: clock.now)

        #expect(try repository.sleep(id: nap.id) == nap)
        #expect(try repository.runningSleeps() == [running])
        #expect(try repository.latestFinishedSleep() == nap)
        #expect(try container.mainContext.fetch(SleepSession.finished()).map(\.id) == [nap.id])

        var edited = nap
        edited.notes = ""
        try repository.save(edited, modifiedAt: clock.now)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<SleepSession>()) == 2)
        try repository.deleteSleeps(ids: [nap.id])
        #expect(try repository.sleep(id: nap.id) == nil)
    }

    @Test func deletingAllDataEndsTheSleepToo() async throws {
        let dependencies = try makeDependencies()
        _ = try await startSleep(dependencies)
        try await dependencies.deleteAllData()
        #expect(dependencies.sleepLog.running == nil)
        #expect(activity.activities.isEmpty)
        #expect(await notifications.pending.isEmpty)
        #expect(!dependencies.preferences.wakeUpReminder.isEnabled)
    }

    /// Sleep the other parent started or ended arrives through iCloud: the store changes
    /// underneath the app, then the import hook runs.
    @Test func sleepFromTheOtherPhoneReachesHomeAndTheReminder() async throws {
        let dependencies = try makeDependencies()
        let container = try #require(dependencies.modelContainer)
        let start = clock.now.addingTimeInterval(-600)
        let sleep = SleepSession(startedAt: start)
        container.mainContext.insert(sleep)
        try container.mainContext.save()
        await dependencies.cloudSyncDidImport()
        #expect(dependencies.sleepLog.running?.id == sleep.id)
        #expect(await notifications.pending[wakeUpID]?.fireDate == start.addingTimeInterval(7_200))

        sleep.endedAt = clock.now
        try container.mainContext.save()
        await dependencies.cloudSyncDidImport()
        #expect(dependencies.sleepLog.running == nil)
        #expect(await notifications.pending[wakeUpID] == nil)
    }
}
