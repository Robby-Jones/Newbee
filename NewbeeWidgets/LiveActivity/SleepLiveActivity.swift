import ActivityKit
import NewbeeShared
import SwiftUI
import WidgetKit

/// The sleep timer's Live Activity (docs/LIVE_ACTIVITIES.md §11): how long the baby has been
/// asleep, when the wake-up reminder is due, and "Woke up".
///
/// Drawn from dates the system ticks. At the reminder time the content goes stale, which redraws
/// it as "Time to wake up" without the app running.
struct SleepLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SleepActivityAttributes.self) { context in
            SleepActivityView(context: context)
        } dynamicIsland: { context in
            DynamicIsland {
                // Only the bottom region, like the feeding activity (see `IslandExpandedBottom`).
                DynamicIslandExpandedRegion(.bottom) {
                    SleepActivityContent(state: context.state, isStale: context.isStale, style: .island)
                        .padding(.horizontal, NBSpacing.xs)
                        .environment(\.colorScheme, .dark)
                        .environment(\.activityPalette, .night)
                }
            } compactLeading: {
                moon
            } compactTrailing: {
                AsleepTimerText(since: context.state.startedAt)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(IslandColor.primaryText)
                    .multilineTextAlignment(.trailing)
                    // Room for "1:02:03": nothing redraws the island when the hour passes.
                    .frame(maxWidth: 64)
            } minimal: {
                moon
            }
            .widgetURL(NewbeeLink.home)
            .keylineTint(ActivityPalette.night.sleep)
        }
        .supplementalActivityFamilies([.small])
    }

    private var moon: some View {
        Image(systemName: "moon.zzz.fill")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(ActivityPalette.night.sleep)
            .accessibilityLabel("Asleep")
    }
}

/// The Lock Screen / banner view, or the small one in CarPlay and on Apple Watch. The card's
/// color follows Settings → Appearance → Live Activity, like the feeding activity's.
private struct SleepActivityView: View {
    let context: ActivityViewContext<SleepActivityAttributes>
    @Environment(\.activityFamily) private var family

    var body: some View {
        if family == .small {
            small
        } else {
            lockScreen
        }
    }

    private var small: some View {
        SmallSleepContent(state: context.state, isStale: context.isStale)
            .environment(\.colorScheme, .dark)
            .environment(\.activityPalette, .night)
            .padding(.horizontal, NBSpacing.s)
            .padding(.vertical, NBSpacing.xs)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
            .activityBackgroundTint(.black)
            .activitySystemActionForegroundColor(ActivityPalette.night.sleep)
    }

    private var lockScreen: some View {
        let palette = ActivityPalette.card(context.state.cardColor ?? .matchTheme, theme: context.state.theme ?? .standard)
        return SleepActivityContent(state: context.state, isStale: context.isStale)
            .padding(NBSpacing.l)
            .environment(\.colorScheme, palette.colorScheme)
            .environment(\.activityPalette, palette)
            // Painted as content too: iOS draws the tint see-through (see `FeedingActivityView`).
            .frame(maxWidth: .infinity)
            .background(palette.background)
            .activityBackgroundTint(palette.background)
            .activitySystemActionForegroundColor(palette.primaryText)
            .widgetURL(NewbeeLink.home)
    }
}

#if DEBUG
#Preview("Asleep", as: .content, using: SleepActivityAttributes()) {
    SleepLiveActivity()
} contentStates: {
    SleepActivityAttributes.ContentState(sleepID: UUID(), startedAt: .now.addingTimeInterval(-2538))
    SleepActivityAttributes.ContentState(
        sleepID: UUID(), startedAt: .now.addingTimeInterval(-2538), remindAt: .now.addingTimeInterval(4662), theme: .pink
    )
    SleepActivityAttributes.ContentState(
        sleepID: UUID(), startedAt: .now.addingTimeInterval(-7300), remindAt: .now.addingTimeInterval(-100)
    )
}
#endif
