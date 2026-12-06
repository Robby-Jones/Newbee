import Foundation
import NewbeeKit
import Testing
@testable import NewbeeShared

@MainActor
final class RecordingHandler: LiveActivityCommandHandling {
    var received: [(LiveActivityCommand, UUID)] = []
    var widget: [WidgetFeedingCommand] = []
    func handleLiveActivityCommand(_ command: LiveActivityCommand, sessionID: UUID) async {
        received.append((command, sessionID))
    }
    func handleWidgetCommand(_ command: WidgetFeedingCommand) async {
        widget.append(command)
    }
}

@MainActor
@Suite("Intent routing", .serialized)
struct LiveActivityIntentRouterTests {
    @Test func forwardsCommandsToTheRegisteredHandler() async {
        let handler = RecordingHandler()
        LiveActivityIntentRouter.register(handler)
        #expect(LiveActivityIntentRouter.isRegistered)
        #expect(await LiveActivityIntentRouter.route(.switchTo(.left), sessionID: sessionID))
        #expect(await LiveActivityIntentRouter.route(.end, sessionID: sessionID))
        #expect(handler.received.map(\.0) == [.switchTo(.left), .end])
        #expect(handler.received.allSatisfy { $0.1 == sessionID })
    }

    @Test func forwardsWidgetCommandsToTheRegisteredHandler() async {
        let handler = RecordingHandler()
        LiveActivityIntentRouter.register(handler)
        #expect(await LiveActivityIntentRouter.routeWidget(.feed(.right)))
        #expect(await LiveActivityIntentRouter.routeWidget(.end(sessionID: sessionID)))
        #expect(handler.widget == [.feed(.right), .end(sessionID: sessionID)])
        #expect(handler.received.isEmpty)
    }

    @Test func reportsAMissingHandlerInsteadOfCrashing() async {
        do {
            let handler = RecordingHandler()
            LiveActivityIntentRouter.register(handler)
        }
        // The router holds the handler weakly; the app keeps the manager alive.
        #expect(!LiveActivityIntentRouter.isRegistered)
        #expect(await LiveActivityIntentRouter.route(.pause, sessionID: sessionID) == false)
        #expect(await LiveActivityIntentRouter.routeWidget(.feed(.left)) == false)
    }
}
