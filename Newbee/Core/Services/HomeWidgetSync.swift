import Foundation
import NewbeeKit
import NewbeeShared
import WidgetKit

/// Keeps the Home Screen widget in step with the feeds (docs/LIVE_ACTIVITIES.md §10).
///
/// It wraps the Live Activity's sync, which the session manager already calls after every saved
/// change, every bottle change, every relevant Settings change and on each launch and foreground.
/// Each call saves the widget's summary (`HomeWidgetSnapshot`) to the App Group and, when it
/// changed, asks WidgetKit to redraw the widget. Then it passes the call on unchanged, so the
/// Live Activity behaves exactly as before.
@MainActor
final class HomeWidgetSync: LiveActivitySyncing {
    private let inner: any LiveActivitySyncing
    private let store: HomeWidgetStore
    /// The feeds from the last sync, so a Settings change the manager doesn't sync for (the
    /// baby's name, Appearance) can redraw the widget with them.
    private var lastFeeds: (snapshot: SessionSnapshot?, bottle: BottleEntry?)?

    /// The baby's name from the profile; empty when none is set.
    var babyName: @MainActor () -> String = { "" }
    /// Settings' "Count from".
    var countFrom: @MainActor () -> ReminderSettings.Basis = { .end }
    /// Settings' color theme.
    var theme: @MainActor () -> NBTheme = { .standard }
    /// Settings' Appearance (System, Light or Dark).
    var appearance: @MainActor () -> HomeWidgetSnapshot.Appearance = { .system }
    /// Settings' "Suggested starting side".
    var startingSide: @MainActor () -> StartingSideSuggestion = { StartingSideSuggestion() }
    /// Redraws the widget. Replaced in tests.
    var reloadWidget: @MainActor () -> Void = {
        WidgetCenter.shared.reloadTimelines(ofKind: HomeWidgetSnapshot.widgetKind)
    }

    init(wrapping inner: any LiveActivitySyncing, store: HomeWidgetStore) {
        self.inner = inner
        self.store = store
    }

    func sync(_ snapshot: SessionSnapshot?, lastBottle: BottleEntry?, mode: LiveActivitySyncMode) async {
        update(snapshot, lastBottle: lastBottle)
        await inner.sync(snapshot, lastBottle: lastBottle, mode: mode)
    }

    func refresh(_ snapshot: SessionSnapshot?, lastBottle: BottleEntry?) async -> LiveActivityRefreshResult {
        update(snapshot, lastBottle: lastBottle)
        return await inner.refresh(snapshot, lastBottle: lastBottle)
    }

    /// Redraws the widget with the feeds from the last sync and the current Settings, if
    /// anything changed: after the baby's name or the Appearance setting changed.
    func settingsDidChange() {
        guard let lastFeeds else { return }
        update(lastFeeds.snapshot, lastBottle: lastFeeds.bottle)
    }

    /// Saves the widget's summary and redraws the widget if anything changed.
    func update(_ snapshot: SessionSnapshot?, lastBottle: BottleEntry?) {
        lastFeeds = (snapshot, lastBottle)
        let widget = HomeWidgetSnapshot.make(
            snapshot: snapshot,
            lastBottle: lastBottle,
            babyName: babyName(),
            countFrom: countFrom(),
            theme: theme(),
            appearance: appearance(),
            startingSide: startingSide()
        )
        if store.save(widget) {
            reloadWidget()
        }
    }
}
