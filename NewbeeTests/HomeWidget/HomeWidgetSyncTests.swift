import Foundation
import NewbeeKit
import NewbeeShared
import Testing
@testable import Newbee

/// The Home Screen widget hears about every feed change the Live Activity does
/// (docs/LIVE_ACTIVITIES.md §10).
@MainActor
@Suite("Home Screen widget sync")
struct HomeWidgetSyncTests {
    let clock = TestClock()
    let client = FakeLiveActivityClient()
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    private func makeApp() -> (AppDependencies, HomeWidgetSync, HomeWidgetStore, WidgetReloadCounter) {
        let store = HomeWidgetStore(url: directory.appending(path: "snapshot.json"))
        let coordinator = LiveActivityCoordinator(client: client, clock: clock)
        let widget = HomeWidgetSync(wrapping: coordinator, store: store)
        let reloads = WidgetReloadCounter()
        widget.reloadWidget = { reloads.count += 1 }
        widget.babyName = { "Millie" }
        widget.theme = { .sage }
        let dependencies = AppDependencies(clock: clock, storage: .inMemory, liveActivity: widget)
        return (dependencies, widget, store, reloads)
    }

    @Test func aFeedReachesTheWidgetAndTheLiveActivity() async throws {
        let (dependencies, _, store, reloads) = makeApp()
        defer { try? FileManager.default.removeItem(at: directory) }
        let manager = dependencies.sessionManager

        try manager.start(side: .left)
        await manager.waitForPendingEffects()
        let running = try #require(store.load())
        #expect(running.state?.status == .active)
        #expect(running.state?.currentSide == .left)
        #expect(running.babyName == "Millie")
        #expect(running.theme == .sage)
        #expect(client.activities.count == 1)
        let reloadsWhileRunning = reloads.count
        #expect(reloadsWhileRunning >= 1)

        clock.advance(by: 15 * 60)
        _ = try manager.end()
        await manager.waitForPendingEffects()
        let ended = try #require(store.load())
        #expect(ended.state?.status == .ended)
        #expect(ended.state?.lastFeedEndedAt == clock.now)
        #expect(ended.suggestedSide == .right)
        #expect(reloads.count > reloadsWhileRunning)

        // Nothing changed: no reload.
        let before = reloads.count
        await manager.reload()
        #expect(reloads.count == before)
    }

    @Test func aNewerBottleBecomesTheLastFeed() async throws {
        let (dependencies, _, store, _) = makeApp()
        defer { try? FileManager.default.removeItem(at: directory) }
        try dependencies.sessionManager.start(side: .right)
        clock.advance(by: 10 * 60)
        _ = try dependencies.sessionManager.end()
        await dependencies.sessionManager.waitForPendingEffects()

        clock.advance(by: 60 * 60)
        let draft = dependencies.bottleLog.newDraft(unit: .milliliters)
        _ = try dependencies.bottleLog.save(draft)
        await dependencies.bottlesDidChange()
        let widget = try #require(store.load())
        #expect(widget.state?.lastBottle != nil)
    }

    @Test func settingsChangesRedrawWithTheLastFeeds() async throws {
        let (dependencies, widget, store, reloads) = makeApp()
        defer { try? FileManager.default.removeItem(at: directory) }
        try dependencies.sessionManager.start(side: .left)
        await dependencies.sessionManager.waitForPendingEffects()
        let before = reloads.count

        widget.appearance = { .dark }
        widget.settingsDidChange()
        #expect(store.load()?.appearance == .dark)
        #expect(store.load()?.state?.status == .active)
        #expect(reloads.count == before + 1)
    }
}

@MainActor
final class WidgetReloadCounter {
    var count = 0
}

@MainActor
@Suite("newbee:// links from the widget")
struct HomeWidgetLinkTests {
    @Test func startLinkStartsThatSideAndShowsTheTimer() async throws {
        let dependencies = AppDependencies(clock: TestClock(), storage: .inMemory)
        let model = FeedingSessionUIModel(controller: dependencies.sessionManager)
        let root = RootView(sessionModel: model)
        root.handleLink(NewbeeLink.startFeed(on: .right))
        #expect(dependencies.sessionManager.activeSession?.openSegment?.side == .right)
        #expect(model.isTimerPresented)

        // Left during the feed switches sides; it never pauses.
        root.handleLink(NewbeeLink.startFeed(on: .left))
        #expect(dependencies.sessionManager.activeSession?.status == .active)
        #expect(dependencies.sessionManager.activeSession?.openSegment?.side == .left)
    }

    /// The running side's button pauses only the feed it was drawn for, and opens the timer.
    @Test func pauseLinkPausesThatFeedAndShowsTheTimer() async throws {
        let dependencies = AppDependencies(clock: TestClock(), storage: .inMemory)
        let manager = dependencies.sessionManager
        let model = FeedingSessionUIModel(controller: manager)
        let root = RootView(sessionModel: model)
        try manager.start(side: .left)
        let id = try #require(manager.activeSession?.id)

        // A link for another feed only shows the timer.
        root.handleLink(NewbeeLink.pauseFeed(UUID()))
        #expect(manager.activeSession?.status == .active)
        #expect(model.isTimerPresented)

        root.handleLink(NewbeeLink.pauseFeed(id))
        #expect(manager.activeSession?.status == .paused)
        // Again (a widget not redrawn yet): stays paused, never resumes.
        root.handleLink(NewbeeLink.pauseFeed(id))
        #expect(manager.activeSession?.status == .paused)
    }

    /// End ends the feed it was drawn for and shows its summary.
    @Test func endLinkEndsThatFeedAndShowsTheSummary() async throws {
        let dependencies = AppDependencies(clock: TestClock(), storage: .inMemory)
        let manager = dependencies.sessionManager
        let model = FeedingSessionUIModel(controller: manager)
        let root = RootView(sessionModel: model)
        try manager.start(side: .right)
        let id = try #require(manager.activeSession?.id)

        root.handleLink(NewbeeLink.endFeed(UUID()))
        #expect(manager.activeSession?.id == id)

        root.handleLink(NewbeeLink.endFeed(id))
        #expect(manager.activeSession == nil)
        #expect(model.isTimerPresented)
        #expect(model.completedSummary?.id == id)
    }

    @Test func otherLinksDoNothing() {
        let dependencies = AppDependencies(clock: TestClock(), storage: .inMemory)
        let model = FeedingSessionUIModel(controller: dependencies.sessionManager)
        RootView(sessionModel: model).handleLink(URL(string: "https://example.com")!)
        #expect(dependencies.sessionManager.activeSession == nil)
        #expect(!model.isTimerPresented)
    }
}
