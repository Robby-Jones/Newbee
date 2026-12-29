import ActivityKit
import Foundation
import NewbeeKit
import NewbeeShared
import os

/// Makes the sleep Live Activity match the sleep timer (docs/LIVE_ACTIVITIES.md §11). `sync()` is
/// the only entry point, called after every change to the timer, its reminder or the colors, and
/// each time the app comes forward: iOS only starts an activity then, and ends one after 8 hours.
///
/// Decisions come from the pure `SleepActivityPlanner`; this serializes the calls and makes them.
@MainActor
final class SleepActivityCoordinator {
    private let client: any SleepActivityClient
    private let clock: any AppClock
    /// What to show now, or `nil` while the baby is awake.
    private let content: @MainActor () -> SleepActivityAttributes.ContentState?
    /// The sleep whose activity the parent swiped away. Not saved: after a relaunch it shows again.
    private var dismissedSleepID: UUID?
    /// Each sync waits for the one before it, so ActivityKit calls never interleave.
    private var tail: Task<Void, Never>?
    private let logger = Logger(subsystem: "Newbee", category: "SleepActivity")

    init(
        client: any SleepActivityClient,
        clock: any AppClock,
        content: @escaping @MainActor () -> SleepActivityAttributes.ContentState?
    ) {
        self.client = client
        self.clock = clock
        self.content = content
        client.onUserDismissal = { [weak self] in self?.dismissedSleepID = $0 }
    }

    /// Returns once every ActivityKit call for this and earlier syncs has finished.
    func sync() async {
        let previous = tail
        let task = Task { [weak self] in
            await previous?.value
            await self?.reconcile()
        }
        tail = task
        await task.value
    }

    /// Settings' "Refresh Live Activity": brings back one the parent swiped away.
    func refresh() async {
        dismissedSleepID = nil
        await sync()
    }

    private func reconcile() async {
        let state = content()
        let actions = SleepActivityPlanner.plan(
            for: state,
            existing: client.records(),
            activitiesEnabled: client.areActivitiesEnabled,
            dismissedSleepID: dismissedSleepID,
            now: clock.now
        )
        for action in actions {
            switch action {
            case .request(let state, let staleDate, let replacing):
                do {
                    try client.request(state, staleDate: staleDate)
                    for id in replacing { await client.end(id: id) }
                } catch {
                    // Expected in the background, such as when the other phone started the timer:
                    // the next time the app comes forward asks again.
                    logger.notice("Sleep activity request refused: \(String(describing: error))")
                }
            case .update(let id, let state, let staleDate):
                await client.update(id: id, state: state, staleDate: staleDate)
            case .end(let id):
                await client.end(id: id)
            }
        }
        if state == nil { dismissedSleepID = nil }
    }
}

/// The ActivityKit calls the coordinator needs, behind a protocol so tests can use a fake.
@MainActor
protocol SleepActivityClient: AnyObject {
    var areActivitiesEnabled: Bool { get }
    /// Called with the sleep's id when the parent swipes its running activity away.
    var onUserDismissal: (@MainActor (UUID) -> Void)? { get set }

    func records() -> [SleepActivityRecord]
    /// Throws if iOS refuses (Live Activities are off, or the app is in the background).
    func request(_ state: SleepActivityAttributes.ContentState, staleDate: Date?) throws
    func update(id: String, state: SleepActivityAttributes.ContentState, staleDate: Date?) async
    /// Takes the activity off the Lock Screen at once.
    func end(id: String) async
}

/// The real client.
@MainActor
final class ActivityKitSleepClient: SleepActivityClient {
    typealias SleepActivity = Activity<SleepActivityAttributes>

    var onUserDismissal: (@MainActor (UUID) -> Void)?
    private var stateObservers: [String: Task<Void, Never>] = [:]

    var areActivitiesEnabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    func records() -> [SleepActivityRecord] {
        SleepActivity.activities.compactMap { activity in
            guard activity.activityState != .dismissed else { return nil }
            observeState(of: activity)
            return SleepActivityRecord(id: activity.id, state: activity.content.state, isLive: activity.activityState != .ended)
        }
    }

    func request(_ state: SleepActivityAttributes.ContentState, staleDate: Date?) throws {
        let activity = try SleepActivity.request(
            attributes: SleepActivityAttributes(), content: Self.content(state, staleDate: staleDate), pushType: nil
        )
        observeState(of: activity)
    }

    func update(id: String, state: SleepActivityAttributes.ContentState, staleDate: Date?) async {
        await Self.updateActivity(id: id, state: state, staleDate: staleDate)
    }

    func end(id: String) async {
        await Self.endActivity(id: id)
    }

    // `Activity` isn't Sendable: its async calls look it up themselves, off the main actor (see
    // `ActivityKitClient`).
    private nonisolated static func updateActivity(id: String, state: SleepActivityAttributes.ContentState, staleDate: Date?) async {
        guard let activity = SleepActivity.activities.first(where: { $0.id == id }) else { return }
        await activity.update(content(state, staleDate: staleDate))
    }

    private nonisolated static func endActivity(id: String) async {
        guard let activity = SleepActivity.activities.first(where: { $0.id == id }) else { return }
        await activity.end(nil, dismissalPolicy: .immediate)
    }

    private nonisolated static func content(
        _ state: SleepActivityAttributes.ContentState, staleDate: Date?
    ) -> ActivityContent<SleepActivityAttributes.ContentState> {
        ActivityContent(state: state, staleDate: staleDate, relevanceScore: LiveActivityRelevance.sleeping)
    }

    /// Tells a swipe (active → dismissed) from an activity the app or iOS ended first.
    private func observeState(of activity: SleepActivity) {
        let id = activity.id
        guard stateObservers[id] == nil else { return }
        stateObservers[id] = Task { [weak self] in
            var previous = activity.activityState
            for await state in activity.activityStateUpdates {
                if state == .dismissed, previous == .active || previous == .stale {
                    self?.onUserDismissal?(activity.content.state.sleepID)
                }
                previous = state
            }
            self?.stateObservers[id] = nil
        }
    }
}
