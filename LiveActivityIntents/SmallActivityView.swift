// Compiled into both the app and the widget extension, so the app can draw the exact view the
// Live Activity shows for review screenshots (`LiveActivityReviewGallery`).

import NewbeeKit
import NewbeeShared
import SwiftUI
import UIKit

/// The Live Activity's small layout (`ActivityFamily.small`): the CarPlay Dashboard (iOS 26 and
/// later) and the Apple Watch Smart Stack. iOS uses the same small family for both, and a view
/// can't tell them apart.
///
/// Read at a glance while driving, so only the one thing that matters, big, on black. CarPlay
/// Live Activities can't be tapped, so there are no buttons: no side pills, Pause, End or "+".
///
/// While a feed is open, the running side's badge, the feed's total and its status:
///
/// ```
///   (L)   18:42
///         Feeding on left
/// ```
///
/// After it ends, the baby, how long ago and when they last fed:
///
/// ```
///   (photo)🐝   28 min, 30 sec ago
///               Last fed: 10:33 PM
/// ```
///
/// Colors come from the island palette (`ActivityPalette.island`): black, with the Live
/// Activity color's accents, like the Dynamic Island.
struct SmallActivityContent: View {
    let state: FeedingActivityAttributes.ContentState
    let babyName: String
    let isStale: Bool
    /// The baby's photo; `nil` draws the initial (or the bee with no name either).
    var photo: UIImage?

    var body: some View {
        if let since = state.sinceLastFeedStart {
            SmallSinceLastFeedContent(state: state, babyName: babyName, since: since, photo: photo)
        } else {
            SmallFeedingContent(state: state, isStale: isStale)
        }
    }
}

/// While a feed is open: badge, total, status.
struct SmallFeedingContent: View {
    let state: FeedingActivityAttributes.ContentState
    let isStale: Bool
    @Environment(\.activityPalette) private var palette

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            SmallSideBadge(side: state.currentSide, filled: state.status == .active, size: 40)
            VStack(alignment: .leading, spacing: 0) {
                total
                    .font(NBFont.timer(size: 30))
                    .foregroundStyle(state.status == .paused ? palette.secondaryText : palette.primaryText)
                    .multilineTextAlignment(.leading)
                    // Live timer text takes all the width it's offered; "12:05:00" fits.
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                HStack(spacing: 4) {
                    Image(systemName: symbol)
                        .imageScale(.small)
                        .foregroundStyle(symbolColor)
                    Text(status)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(palette.secondaryText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(status))
        .accessibilityValue(Text(LiveActivityFormat.spoken(state.totalAccumulated)))
    }

    /// The feed's total (pauses left out): ticked by the system while a side runs.
    @ViewBuilder
    private var total: some View {
        if state.status == .active, let start = state.runningTotalTimerStart {
            Text(timerInterval: start...Date.distantFuture, countsDown: false)
                .monospacedDigit()
        } else {
            Text(LiveActivityFormat.clock(state.totalAccumulated))
                .monospacedDigit()
        }
    }

    private var showsStale: Bool { isStale && state.status != .ended }

    private var sideName: String { state.currentSide == .left ? "left" : "right" }

    private var status: String {
        if showsStale { return "Still feeding?" }
        return state.status == .paused ? "Paused" : "Feeding on \(sideName)"
    }

    private var symbol: String {
        if showsStale { return "questionmark.circle" }
        return state.status == .paused ? "pause.fill" : "drop.fill"
    }

    private var symbolColor: Color {
        state.status == .active && !showsStale ? palette.sideInk(state.currentSide) : palette.secondaryText
    }
}

/// After the feed ends: photo, how long ago, when.
struct SmallSinceLastFeedContent: View {
    let state: FeedingActivityAttributes.ContentState
    let babyName: String
    /// Where the count runs from (`ContentState.sinceLastFeedStart`).
    let since: Date
    var photo: UIImage?
    @Environment(\.activityPalette) private var palette

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            BabyAvatarColumn(name: babyName, photo: photo, size: 44, showsName: false)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(since, style: .relative) ago")
                    .font(.system(size: 15, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                // The Watch's tile is narrower than CarPlay's: drop "Last fed:" there rather
                // than cut the time off.
                ViewThatFits(in: .horizontal) {
                    Text("Last fed: \(since, style: .time)")
                    Text("Fed \(since, style: .time)")
                    Text(since, style: .time)
                }
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(palette.primaryText)
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Last fed at \(since, style: .time), \(since, style: .relative) ago."))
    }
}

/// "L" / "R" in the side's color: filled while that side runs, a ring when paused. Dark letter on
/// the fill (white would fall below AA on the light side colors).
struct SmallSideBadge: View {
    let side: Side
    let filled: Bool
    let size: CGFloat
    @Environment(\.activityPalette) private var palette

    var body: some View {
        Text(side.shortLabel)
            .font(.system(size: size * 0.48, weight: .bold, design: .rounded))
            .foregroundStyle(filled ? palette.onFill : palette.sideInk(side))
            .frame(width: size, height: size)
            .background {
                if filled {
                    Circle().fill(palette.sideFill(side))
                } else {
                    Circle().strokeBorder(palette.sideInk(side), lineWidth: 2.5)
                }
            }
            .accessibilityHidden(true)
    }
}
