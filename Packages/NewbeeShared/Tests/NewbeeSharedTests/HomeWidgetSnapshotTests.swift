import Foundation
import NewbeeKit
import Testing
@testable import NewbeeShared

@Suite("Home Screen widget snapshot")
struct HomeWidgetSnapshotTests {
    private func make(
        _ snapshot: SessionSnapshot?,
        bottle: BottleEntry? = nil,
        countFrom: ReminderSettings.Basis = .end,
        startingSide: StartingSideSuggestion = StartingSideSuggestion()
    ) -> HomeWidgetSnapshot {
        HomeWidgetSnapshot.make(
            snapshot: snapshot, lastBottle: bottle, babyName: "  Millie \n", countFrom: countFrom,
            theme: .pink, appearance: .dark, startingSide: startingSide
        )
    }

    private func bottle(at start: Date) -> BottleEntry {
        BottleEntry(
            id: bottleID, startedAt: start, contents: .formula, amountML: 90,
            enteredUnit: .milliliters, durationSeconds: minutes(10)
        )
    }

    @Test func noFeedsShowsNothingButStillSuggestsASide() {
        let widget = make(nil)
        #expect(widget.state == nil)
        #expect(!widget.isFeedOpen)
        #expect(widget.suggestedSide == .left)
        #expect(make(nil, startingSide: StartingSideSuggestion(mode: .alwaysRight)).suggestedSide == .right)
    }

    @Test func aRunningFeedIsShownAsIs() {
        let widget = make(activeOnRight())
        #expect(widget.isFeedOpen)
        #expect(widget.state?.status == .active)
        #expect(widget.state?.currentSide == .right)
        #expect(widget.state?.runningTotalTimerStart == t0)
        #expect(widget.babyName == "Millie")
        #expect(widget.theme == .pink)
        #expect(widget.appearance == .dark)
    }

    @Test func aRunningFeedWinsOverANewerBottle() {
        let widget = make(pausedAfterRight(), bottle: bottle(at: t0 + minutes(30)))
        #expect(widget.state?.status == .paused)
        #expect(widget.state?.lastBottle == nil)
    }

    @Test func afterABreastfeedItCountsFromItsEndAndSuggestsTheOtherSide() {
        let widget = make(completedSpecExample())
        #expect(!widget.isFeedOpen)
        #expect(widget.state?.status == .ended)
        #expect(widget.state?.sinceLastFeedStart == t0 + minutes(21))
        // Ended on the right, so alternating suggests the left.
        #expect(widget.suggestedSide == .left)
        #expect(widget.state?.suggestedNextSide == .left)
    }

    @Test func countFromStartFollowsSettings() {
        let widget = make(completedSpecExample(), countFrom: .start)
        #expect(widget.state?.sinceLastFeedStart == t0)
    }

    @Test func aNewerBottleIsTheLastFeed() {
        let widget = make(completedSpecExample(), bottle: bottle(at: t0 + minutes(60)))
        #expect(widget.state?.lastBottle == BottleAmount(90, .milliliters))
        #expect(widget.state?.sinceLastFeedStart == t0 + minutes(70))
        // The suggestion still comes from the last breastfeed.
        #expect(widget.suggestedSide == .left)
    }

    @Test func storeSavesOnlyWhenSomethingChanged() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = HomeWidgetStore(url: directory.appendingPathComponent("HomeWidget/snapshot.json"))
        #expect(store.load() == nil)

        let widget = make(completedSpecExample())
        #expect(store.save(widget))
        #expect(store.load() == widget)
        #expect(!store.save(widget))

        let other = make(activeOnRight())
        #expect(store.save(other))
        #expect(store.load() == other)
    }
}

@Suite("newbee:// links")
struct NewbeeLinkTests {
    @Test func linksRoundTrip() {
        #expect(NewbeeLink.destination(of: NewbeeLink.home) == .home)
        #expect(NewbeeLink.destination(of: NewbeeLink.timer) == .timer)
        #expect(NewbeeLink.destination(of: NewbeeLink.logBottle) == .logBottle)
        #expect(NewbeeLink.destination(of: NewbeeLink.startFeed(on: .left)) == .startFeed(.left))
        #expect(NewbeeLink.destination(of: NewbeeLink.startFeed(on: .right)) == .startFeed(.right))
        let id = UUID()
        #expect(NewbeeLink.destination(of: NewbeeLink.pauseFeed(id)) == .pauseFeed(id))
        #expect(NewbeeLink.destination(of: NewbeeLink.endFeed(id)) == .endFeed(id))
    }

    @Test func unknownLinksAreIgnored() {
        #expect(NewbeeLink.destination(of: URL(string: "https://example.com/start?side=left")!) == nil)
        #expect(NewbeeLink.destination(of: URL(string: "newbee://somewhere")!) == nil)
        // A start link without a valid side just opens the timer.
        #expect(NewbeeLink.destination(of: URL(string: "newbee://start?side=middle")!) == .timer)
        // Pause and End that name no feed only open the timer too.
        #expect(NewbeeLink.destination(of: URL(string: "newbee://end")!) == .timer)
        #expect(NewbeeLink.destination(of: URL(string: "newbee://pause?session=nope")!) == .timer)
    }
}
