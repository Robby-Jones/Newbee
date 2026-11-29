import ActivityKit
import NewbeeKit
import NewbeeShared
import SwiftUI
import WidgetKit

/// The feeding Live Activity: Lock Screen / banner plus every Dynamic Island presentation
/// (docs/LIVE_ACTIVITIES.md §3).
///
/// Views render `ContentState` only. Running values tick via system timers
/// (`Text(timerInterval:)`), so the app never has to push updates while a side is running.
struct FeedingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FeedingActivityAttributes.self) { context in
            FeedingActivityView(context: context)
        } dynamicIsland: { context in
            let state = context.state
            let attributes = context.attributes
            return DynamicIsland {
                // Only the bottom region: the leading and trailing ones beside the camera are too
                // narrow for the status and a clock past an hour (see `IslandExpandedBottom`).
                DynamicIslandExpandedRegion(.bottom) {
                    IslandExpandedBottom(attributes: attributes, state: state, isStale: context.isStale)
                        .environment(\.colorScheme, .dark)
                        // Black, with the "+" and Pause in the Live Activity color.
                        .environment(\.activityPalette, ActivityPalette.island(for: state))
                }
            } compactLeading: {
                IslandCompactLeading(state: state)
                    .environment(\.colorScheme, .dark)
            } compactTrailing: {
                IslandCompactTrailing(state: state, isStale: context.isStale)
                    .environment(\.colorScheme, .dark)
            } minimal: {
                IslandMinimal(state: state)
                    .environment(\.colorScheme, .dark)
            }
            .widgetURL(state.status == .ended ? NewbeeLink.home : nil)
            .keylineTint(state.status == .ended ? NBColor.side(state.suggestedNextSide) : NBColor.side(state.currentSide))
        }
        // The small layout too: the CarPlay Dashboard (iOS 26 and later) and the Apple Watch Smart
        // Stack. Without it both show only the island's compact leading and trailing pieces.
        .supplementalActivityFamilies([.small])
    }
}

/// The Lock Screen / banner view, or the small one in CarPlay and on Apple Watch.
struct FeedingActivityView: View {
    let context: ActivityViewContext<FeedingActivityAttributes>
    @Environment(\.activityFamily) private var family

    var body: some View {
        if family == .small {
            small
        } else {
            lockScreen
        }
    }

    /// Always black with the Live Activity color's accents, like the Dynamic Island: car screens
    /// and the Watch are dark. Nothing in it can be tapped (CarPlay Live Activities aren't
    /// interactive).
    private var small: some View {
        let palette = ActivityPalette.island(for: context.state)
        return SmallActivityContent(
            state: context.state,
            babyName: context.attributes.babyName,
            isStale: context.isStale,
            photo: context.state.sinceLastFeedStart == nil ? nil : LiveActivityAvatar.load()
        )
        .environment(\.colorScheme, .dark)
        .environment(\.activityPalette, palette)
        .padding(.horizontal, NBSpacing.s)
        .padding(.vertical, NBSpacing.xs)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .activityBackgroundTint(.black)
        .activitySystemActionForegroundColor(palette.newFeed)
    }

    private var lockScreen: some View {
        // Settings → Appearance → Live Activity (by default the app theme's card), whatever
        // the phone's or the app's appearance.
        let palette = ActivityPalette.lockScreen(for: context.state)
        return LockScreenFeedingView(
            attributes: context.attributes,
            state: context.state,
            isStale: context.isStale
        )
        .environment(\.colorScheme, palette.colorScheme)
        .environment(\.activityPalette, palette)
        // The card's color drawn as content too: on device, iOS draws the background tint
        // see-through over the wallpaper (a light blush turned hot pink), so the card didn't
        // look like Settings' preview and the text lost contrast. Content colors are kept.
        .frame(maxWidth: .infinity)
        .background(palette.background)
        .activityBackgroundTint(palette.background)
        .activitySystemActionForegroundColor(palette.newFeed)
        // Tapping anywhere once a feed has ended opens Home, like the "+".
        .widgetURL(context.state.status == .ended ? NewbeeLink.home : nil)
    }
}
