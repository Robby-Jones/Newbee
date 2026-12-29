import Foundation
import NewbeeKit

/// What the coordinator knows about one sleep Live Activity the system is holding for us.
public struct SleepActivityRecord: Hashable, Sendable {
    public var id: String
    public var state: SleepActivityAttributes.ContentState
    /// `false` once iOS ended it at the 8-hour limit: it's only a leftover on the Lock Screen.
    public var isLive: Bool

    public init(id: String, state: SleepActivityAttributes.ContentState, isLive: Bool) {
        self.id = id
        self.state = state
        self.isLive = isLive
    }
}

/// One ActivityKit call for the coordinator to make.
public enum SleepActivityAction: Hashable, Sendable {
    /// Request an activity, then remove the `replacing` leftovers if iOS accepted it.
    case request(SleepActivityAttributes.ContentState, staleDate: Date?, replacing: [String])
    case update(id: String, SleepActivityAttributes.ContentState, staleDate: Date?)
    case end(id: String)
}

/// Decides how to make the sleep Live Activity match the running sleep. Pure, like
/// `LiveActivityPlanner`; the app's `SleepActivityCoordinator` executes the actions.
public enum SleepActivityPlanner {
    /// - Parameters:
    ///   - state: What to show, or `nil` while the baby is awake.
    ///   - dismissedSleepID: The sleep whose activity the parent swiped away; it isn't brought back.
    public static func plan(
        for state: SleepActivityAttributes.ContentState?,
        existing: [SleepActivityRecord],
        activitiesEnabled: Bool,
        dismissedSleepID: UUID?,
        now: Date
    ) -> [SleepActivityAction] {
        guard activitiesEnabled, let state else {
            return existing.map { .end(id: $0.id) }
        }
        // iOS may not show a request whose stale date has passed.
        let staleDate = state.remindAt.flatMap { $0 > now ? $0 : nil }
        if let shown = existing.first(where: \.isLive) {
            var actions: [SleepActivityAction] = existing.filter { $0.id != shown.id }.map { .end(id: $0.id) }
            if shown.state != state {
                actions.append(.update(id: shown.id, state, staleDate: staleDate))
            }
            return actions
        }
        guard state.sleepID != dismissedSleepID else { return [] }
        return [.request(state, staleDate: staleDate, replacing: existing.map(\.id))]
    }
}
