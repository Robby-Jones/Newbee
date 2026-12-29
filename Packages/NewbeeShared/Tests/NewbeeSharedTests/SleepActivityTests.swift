import Foundation
import NewbeeKit
import Testing
@testable import NewbeeShared

private let start = Date(timeIntervalSince1970: 1_800_000_000)
private let sleepID = UUID()

private func state(id: UUID = sleepID, remindAfter: TimeInterval? = 7_200, theme: NBTheme? = nil) -> SleepActivityAttributes.ContentState {
    SleepActivityAttributes.ContentState(sleepID: id, startedAt: start, remindAt: remindAfter.map(start.addingTimeInterval), theme: theme)
}

private func plan(
    _ state: SleepActivityAttributes.ContentState?, existing: [SleepActivityRecord] = [], enabled: Bool = true,
    dismissed: UUID? = nil, at offset: TimeInterval = 0
) -> [SleepActivityAction] {
    SleepActivityPlanner.plan(
        for: state, existing: existing, activitiesEnabled: enabled, dismissedSleepID: dismissed, now: start.addingTimeInterval(offset)
    )
}

@Suite("Sleep Live Activity planning")
struct SleepActivityPlannerTests {
    @Test func fallingAsleepRequestsAnActivityThatGoesStaleAtTheReminder() {
        #expect(plan(state()) == [.request(state(), staleDate: start.addingTimeInterval(7_200), replacing: [])])
        #expect(plan(state(remindAfter: nil)) == [.request(state(remindAfter: nil), staleDate: nil, replacing: [])])
    }

    @Test func aReminderAlreadyPastIsNeverAStaleDate() {
        #expect(plan(state(), at: 8_000) == [.request(state(), staleDate: nil, replacing: [])])
    }

    @Test func wakingUpEndsEveryActivity() {
        let records = [
            SleepActivityRecord(id: "a", state: state(), isLive: true),
            SleepActivityRecord(id: "b", state: state(), isLive: false),
        ]
        #expect(plan(nil, existing: records) == [.end(id: "a"), .end(id: "b")])
    }

    @Test func anActivityThatIsRightIsLeftAlone() {
        #expect(plan(state(), existing: [SleepActivityRecord(id: "a", state: state(), isLive: true)]).isEmpty)
    }

    /// A new color or reminder time, or the other phone's earlier start for the same sleep.
    @Test func changesUpdateTheActivityInPlace() {
        let shown = [SleepActivityRecord(id: "a", state: state(), isLive: true)]
        for changed in [state(theme: .pink), state(remindAfter: 3_600), state(id: UUID())] {
            #expect(plan(changed, existing: shown) == [.update(id: "a", changed, staleDate: changed.remindAt)])
        }
    }

    @Test func pastEightHoursAFreshActivityReplacesTheEndedOne() {
        let ended = [SleepActivityRecord(id: "a", state: state(), isLive: false)]
        #expect(plan(state(), existing: ended, at: 9 * 3_600) == [.request(state(), staleDate: nil, replacing: ["a"])])
    }

    @Test func anActivitySwipedAwayStaysAwayForThatSleepOnly() {
        #expect(plan(state(), dismissed: sleepID).isEmpty)
        #expect(plan(state(), dismissed: UUID()).count == 1)
    }

    @Test func nothingIsRequestedWithLiveActivitiesOff() {
        #expect(plan(state(), enabled: false).isEmpty)
    }

    @Test func theCardSaysTimeToWakeUpOnceTheReminderIsDue() {
        #expect(!state().isTimeToWakeUp(isStale: false, now: start))
        #expect(state().isTimeToWakeUp(isStale: true, now: start))
        #expect(state().isTimeToWakeUp(isStale: false, now: start.addingTimeInterval(7_200)))
        #expect(!state(remindAfter: nil).isTimeToWakeUp(isStale: true, now: start))
    }

    /// The Dynamic Island: a running feed first, then sleep, then the time since the last feed.
    @Test func aRunningFeedOutranksSleepAndSleepOutranksSinceLastFeed() {
        #expect(LiveActivityRelevance.feeding > LiveActivityRelevance.sleeping)
        #expect(LiveActivityRelevance.sleeping > LiveActivityRelevance.sinceLastFeed)
    }
}

@MainActor
private final class RecordingSleepHandler: SleepActivityCommandHandling {
    var woken: [UUID] = []
    func wakeUp(sleepID: UUID) async { woken.append(sleepID) }
}

@MainActor
@Suite("Woke up button routing", .serialized)
struct SleepActivityIntentRouterTests {
    @Test func forwardsToTheRegisteredHandler() async {
        let handler = RecordingSleepHandler()
        SleepActivityIntentRouter.register(handler)
        #expect(await SleepActivityIntentRouter.wakeUp(sleepID: sleepID))
        #expect(handler.woken == [sleepID])
    }

    @Test func reportsAMissingHandlerInsteadOfCrashing() async {
        do {
            let handler = RecordingSleepHandler()
            SleepActivityIntentRouter.register(handler)
        }
        #expect(await SleepActivityIntentRouter.wakeUp(sleepID: sleepID) == false)
    }
}
