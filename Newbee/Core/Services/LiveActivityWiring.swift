import Foundation
import NewbeeKit
import NewbeeShared
import UIKit

// Integration of the session engine and the Live Activity (docs/LIVE_ACTIVITIES.md §8).

/// Lock Screen and Dynamic Island buttons reach the single session manager through
/// `LiveActivityIntentRouter`. `applyRemote` ignores a stale session id and always re-syncs the
/// Live Activity before returning.
extension FeedingSessionManager: @retroactive LiveActivityCommandHandling {
    public func handleLiveActivityCommand(_ command: LiveActivityCommand, sessionID: UUID) async {
        await applyRemote(SessionCommand(command), sessionID: sessionID)
    }

    /// Returns once the change is saved and the widget's summary written (`feedsWillSync`), so
    /// WidgetKit can redraw the widget right away. The reminders and the Live Activity finish
    /// behind it, with background time asked of iOS so it doesn't suspend the app first.
    public func handleWidgetCommand(_ command: WidgetFeedingCommand) async {
        let task = UIApplication.shared.beginBackgroundTask(withName: "Newbee widget button")
        switch command {
        case .feed(let side):
            await startRemote(side: side, waitForEffects: false)
        case .pause(let sessionID):
            await applyRemote(.pause, sessionID: sessionID, waitForEffects: false)
        case .end(let sessionID):
            await applyRemote(.end, sessionID: sessionID, waitForEffects: false)
        }
        Task { @MainActor in
            await self.waitForPendingEffects()
            if task != .invalid {
                UIApplication.shared.endBackgroundTask(task)
            }
        }
    }
}

extension SessionCommand {
    /// The engine command for a Live Activity button.
    init(_ command: LiveActivityCommand) {
        switch command {
        case .switchTo(let side): self = .switchTo(side)
        case .pause: self = .pause
        case .resume: self = .resume
        case .end: self = .end
        }
    }
}

/// The manager drives the coordinator after every saved change.
extension LiveActivityCoordinator: LiveActivitySyncing {}
