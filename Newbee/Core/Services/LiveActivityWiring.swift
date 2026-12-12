import Foundation
import NewbeeKit
import NewbeeShared

// Integration of the session engine and the Live Activity (docs/LIVE_ACTIVITIES.md §8).

/// What Lock Screen and Dynamic Island buttons reach through `LiveActivityIntentRouter`: the
/// single session manager, then iCloud.
///
/// The manager saves the change and updates the Live Activity. `afterCommand` then runs before the
/// button's intent returns, while iOS still lets the app run: the app sends the change to iCloud
/// from there (`CloudSyncEngine.sendBeforeSuspending`), so the other parent sees a feed ended from
/// the Lock Screen without either phone opening the app.
@MainActor
final class LiveActivityButtons: LiveActivityCommandHandling {
    let manager: FeedingSessionManager
    private let afterCommand: @MainActor () -> Void

    init(manager: FeedingSessionManager, afterCommand: @escaping @MainActor () -> Void) {
        self.manager = manager
        self.afterCommand = afterCommand
    }

    func handleLiveActivityCommand(_ command: LiveActivityCommand, sessionID: UUID) async {
        await manager.handleLiveActivityCommand(command, sessionID: sessionID)
        afterCommand()
    }
}

/// `applyRemote` ignores a stale session id and always re-syncs the Live Activity before
/// returning.
extension FeedingSessionManager: @retroactive LiveActivityCommandHandling {
    public func handleLiveActivityCommand(_ command: LiveActivityCommand, sessionID: UUID) async {
        await applyRemote(SessionCommand(command), sessionID: sessionID)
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
