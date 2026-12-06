import NewbeeShared
import SwiftUI
import WidgetKit

/// The Home Screen widget, small and medium (docs/LIVE_ACTIVITIES.md §10). It draws the summary
/// the app saves to the App Group (`HomeWidgetSnapshot`); the app reloads it after each change.
struct FeedingHomeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: HomeWidgetSnapshot.widgetKind, provider: FeedingHomeWidgetProvider()) { entry in
            FeedingHomeWidgetView(entry: entry)
        }
        .configurationDisplayName("Feeding")
        .description("Time since the last feed, or the feed running now. During a feed the medium size adds Left, Right and End.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct FeedingHomeWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: HomeWidgetSnapshot
}

/// One entry, never refreshed on a schedule: every time on the widget ticks by itself, and the
/// app asks for a reload whenever the feeds change.
struct FeedingHomeWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> FeedingHomeWidgetEntry {
        FeedingHomeWidgetEntry(date: .now, snapshot: Self.sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (FeedingHomeWidgetEntry) -> Void) {
        // The widget gallery shows a sample until the app has saved real feeds.
        let saved = HomeWidgetStore.appGroup?.load()
        let snapshot = context.isPreview && saved?.state == nil ? Self.sample : (saved ?? .empty)
        completion(FeedingHomeWidgetEntry(date: .now, snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FeedingHomeWidgetEntry>) -> Void) {
        let snapshot = HomeWidgetStore.appGroup?.load() ?? .empty
        completion(Timeline(entries: [FeedingHomeWidgetEntry(date: .now, snapshot: snapshot)], policy: .never))
    }

    /// A breastfeed that ended 1 hr 25 min ago, for the gallery and placeholders.
    static var sample: HomeWidgetSnapshot {
        let end = Date.now.addingTimeInterval(-85 * 60)
        let state = FeedingActivityAttributes.ContentState(
            status: .ended, currentSide: .right, sessionStart: end.addingTimeInterval(-21 * 60),
            currentSegmentStart: nil, leftAccumulated: 12 * 60, rightAccumulated: 9 * 60,
            pausedAt: end, revision: 1
        )
        return HomeWidgetSnapshot(state: state, suggestedSide: .left)
    }
}

struct FeedingHomeWidgetView: View {
    let entry: FeedingHomeWidgetEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let root = HomeWidgetRoot(
            snapshot: entry.snapshot,
            size: family == .systemMedium ? .medium : .small,
            photo: LiveActivityAvatar.load(),
            systemColorScheme: colorScheme
        )
        root
            .containerBackground(for: .widget) { root.palette.background }
            .widgetURL(HomeWidgetContent.url(for: entry.snapshot))
    }
}
