// Compiled into both the app and the widget extension, so the app can draw the exact view the
// Live Activity shows for review screenshots (`LiveActivityReviewGallery`).

import NewbeeKit
import NewbeeShared
import SwiftUI

/// The sleep Live Activity on the Lock Screen and in the expanded Dynamic Island, laid out like
/// the since-last-feed card it sits next to.
///
/// ```
///             Asleep
///   (moon)    42:18         (Woke up)
///        Reminder at 5:26 PM
/// ```
///
/// Once the reminder is due the first line says "Time to wake up".
struct SleepActivityContent: View {
    let state: SleepActivityAttributes.ContentState
    let isStale: Bool
    var style: SinceLastFeedActivityStyle = .lockScreen
    @Environment(\.activityPalette) private var palette

    var body: some View {
        let isDue = state.isTimeToWakeUp(isStale: isStale)
        HStack(alignment: .center, spacing: 12) {
            SleepBadge(size: style.avatarSize)
            VStack(spacing: 2) {
                Text(isDue ? "Time to wake up" : "Asleep")
                    .font(.system(size: style.relativeSize, weight: isDue ? .bold : .medium))
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                AsleepTimerText(since: state.startedAt)
                    .font(.system(size: style.headlineSize * 1.15, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.primaryText)
                    .minimumScaleFactor(0.7)
                caption(isDue: isDue)
                    .font(.system(size: style.detailSize))
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            WokeUpButton(sleepID: state.sleepID, size: style.newFeedSize)
        }
    }

    private func caption(isDue: Bool) -> Text {
        if !isDue, let remindAt = state.remindAt { return Text("Reminder at \(remindAt, style: .time)") }
        return Text("Since \(state.startedAt, style: .time)")
    }
}

/// The small layout (`ActivityFamily.small`) for the CarPlay Dashboard and the Apple Watch Smart
/// Stack. Nothing in it can be tapped, so there is no button.
struct SmallSleepContent: View {
    let state: SleepActivityAttributes.ContentState
    let isStale: Bool
    @Environment(\.activityPalette) private var palette

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            SleepBadge(size: 40)
            VStack(alignment: .leading, spacing: 0) {
                AsleepTimerText(since: state.startedAt)
                    .font(NBFont.timer(size: 30))
                    .foregroundStyle(palette.primaryText)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .minimumScaleFactor(0.7)
                Text(state.isTimeToWakeUp(isStale: isStale) ? "Time to wake up" : "Asleep")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// How long the baby has been asleep, ticked by the system. Like every live timer text it takes
/// all the width it's offered (see `SinceLastFeedText`).
struct AsleepTimerText: View {
    let since: Date

    var body: some View {
        Text(timerInterval: since...Date.distantFuture, countsDown: false)
            .monospacedDigit()
            .lineLimit(1)
            .accessibilityLabel(Text("Asleep for"))
            .accessibilityValue(Text(since, style: .relative))
    }
}

/// A moon on the sleep color.
private struct SleepBadge: View {
    let size: CGFloat
    @Environment(\.activityPalette) private var palette

    var body: some View {
        Image(systemName: "moon.zzz.fill")
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(palette.onFill)
            .frame(width: size, height: size)
            .background(Circle().fill(palette.sleep))
            .accessibilityHidden(true)
    }
}

/// Ends the sleep and saves it.
private struct WokeUpButton: View {
    let sleepID: UUID
    let size: CGFloat
    @Environment(\.activityPalette) private var palette

    var body: some View {
        Button(intent: WakeUpIntent(sleepID: sleepID)) {
            Text("Woke\nup")
                .font(.system(size: size * 0.25, weight: .bold, design: .rounded))
                .multilineTextAlignment(.center)
                .foregroundStyle(palette.onFill)
                .frame(width: size, height: size)
                .background(Circle().fill(palette.sleep))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Woke up")
    }
}
