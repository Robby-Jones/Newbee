// Compiled into both the app and the widget extension (like LiveActivityIntents/), so the app
// can draw the exact widget for review screenshots (`LiveActivityReviewGallery`).

import NewbeeKit
import NewbeeShared
import SwiftUI
import UIKit

/// The Home Screen widget's sizes.
enum HomeWidgetSize {
    /// A glance: time since the last feed, or the running feed. Tapping opens the app.
    case small
    /// After a feed, the Lock Screen Live Activity's card ("+" opens Home). During a feed, the
    /// glance plus Left, Right and End, which open the app to do it.
    case medium
}

/// The Home Screen widget (docs/LIVE_ACTIVITIES.md §10, docs/UX_SPEC.md §3.12).
///
/// Small, after a feed:
///
/// ```
///   (photo)🐝            (🍼)
///
///   2 hr, 15 min ago
///   Last fed 9:42 PM
///   90 mL
/// ```
///
/// Medium, after a feed: the Lock Screen Live Activity's since-last-feed card, the same layout
/// and sizes (`SinceLastFeedActivityContent`), with its round "+" that opens Home. During a
/// feed: the running feed, and Left / Right / End buttons (`HomeWidgetButtons`) that open the
/// app to pause, switch or end.
///
/// Colors follow the app: the theme's card and accent, in light or dark per the app's Appearance
/// setting (`HomeWidgetSnapshot.appearance`; System follows the Home Screen).
struct HomeWidgetContent: View {
    let snapshot: HomeWidgetSnapshot
    let size: HomeWidgetSize
    /// The baby's photo; `nil` draws the initial (or the bee with no name either).
    var photo: UIImage?

    var body: some View {
        switch size {
        case .small:
            HomeWidgetGlance(snapshot: snapshot, photo: photo)
        case .medium:
            if let feed = snapshot.state, feed.status != .ended, let sessionID = feed.sessionID {
                HStack(spacing: 14) {
                    HomeWidgetFeeding(state: feed)
                        .frame(maxWidth: .infinity)
                    HomeWidgetButtons(feed: feed, sessionID: sessionID)
                        .frame(width: 148)
                }
            } else if let state = snapshot.state, let since = state.sinceLastFeedStart {
                SinceLastFeedActivityContent(
                    state: state, babyName: snapshot.babyName, since: since, style: .lockScreen, photo: photo
                )
            } else {
                HStack(spacing: 12) {
                    HomeWidgetNoFeeds()
                    NewFeedButton(size: 60)
                }
            }
        }
    }

    /// Where a tap outside the buttons goes: the timer during a feed, else Home.
    static func url(for snapshot: HomeWidgetSnapshot) -> URL {
        snapshot.isFeedOpen ? NewbeeLink.timer : NewbeeLink.home
    }
}

extension ActivityPalette {
    /// The Home Screen widget's colors: the theme's card and accent, like the app's own cards.
    /// Fixed values for one appearance, like every Live Activity palette.
    static func homeWidget(_ theme: NBTheme, _ colorScheme: ColorScheme) -> ActivityPalette {
        let colors = theme.colors
        let dark = colorScheme == .dark
        func themed(_ pair: NBColorPair) -> Color { Color(rgb: dark ? pair.dark : pair.light) }
        func pick(_ light: UInt32, _ darkValue: UInt32) -> Color { Color(rgb: dark ? darkValue : light) }
        return ActivityPalette(
            background: themed(colors.card),
            colorScheme: colorScheme,
            primaryText: pick(0x17171C, 0xFFFFFF),
            // `NBColor.secondaryText`.
            secondaryText: pick(0x66666C, 0xA1A1AA),
            newFeed: themed(colors.accent),
            onFill: Color(rgb: 0x14141A),
            avatar: Color(rgb: 0xF29DB8),
            onAvatar: Color(rgb: 0x3B2F4A),
            // `NBColor.bottleBreastMilk`, `.left`, `.right` and their inks.
            bottle: pick(0xF2A37B, 0xF5B593),
            leftFill: pick(0x9C8CE0, 0xB3A6F0),
            rightFill: pick(0x4FB3A9, 0x6FCFC4),
            leftInk: pick(0x6A58C4, 0xB3A6F0),
            rightInk: pick(0x26706A, 0x6FCFC4),
            accentInk: themed(colors.accent),
            destructiveInk: pick(0xAE2F4B, 0xE88092)
        )
    }

    /// `NBColor.bottleBreastMilkInk`, for the Bottle button's label.
    var bottleInk: Color {
        colorScheme == .dark ? bottle : Color(rgb: 0xA9522A)
    }
}

// MARK: - Glance

/// The widget's left part (all of the small one): the feed now, or the time since the last one.
struct HomeWidgetGlance: View {
    let snapshot: HomeWidgetSnapshot
    var photo: UIImage?

    var body: some View {
        if let state = snapshot.state {
            if let since = state.sinceLastFeedStart {
                HomeWidgetSinceLastFeed(state: state, babyName: snapshot.babyName, since: since, photo: photo)
            } else {
                HomeWidgetFeeding(state: state)
            }
        } else {
            HomeWidgetNoFeeds()
        }
    }
}

/// After a feed: who, how long ago, when, and what.
struct HomeWidgetSinceLastFeed: View {
    let state: FeedingActivityAttributes.ContentState
    let babyName: String
    let since: Date
    var photo: UIImage?
    @Environment(\.activityPalette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                BabyAvatarColumn(name: babyName, photo: photo, size: 38, showsName: false)
                    // The column pads for the bee; line the circle up with the text below.
                    .padding(.leading, -8)
                Spacer(minLength: 4)
                feedIcon
            }
            Spacer(minLength: 6)
            Text("\(since, style: .relative) ago")
                .font(.system(size: 19, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(palette.primaryText)
                // One line: under an hour the seconds tick ("28 min, 30 sec ago"), and a wrap
                // split it as "6 min, 4 / sec ago" on the small widget.
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("Last fed \(since, style: .time)")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(palette.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.top, 2)
            Text(LastFeedDetail.amount(state))
                .font(.system(size: 13, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(palette.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Last fed at \(since, style: .time), \(since, style: .relative) ago. \(LastFeedDetail.spoken(state))"))
    }

    /// The last feed's kind: a bottle, or a breastfeed in the color of the side it ended on.
    private var feedIcon: some View {
        let isBottle = state.lastBottle != nil
        return FeedIcon(isBottle ? .bottle : .breastfeed, fixedSize: 15)
            .foregroundStyle(palette.onFill)
            .frame(width: 28, height: 28)
            .background(Circle().fill(isBottle ? palette.bottle : palette.sideFill(state.currentSide)))
    }
}

/// While a feed is open: the running side, the feed's total and when it started.
struct HomeWidgetFeeding: View {
    let state: FeedingActivityAttributes.ContentState
    @Environment(\.activityPalette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                SmallSideBadge(side: state.currentSide, filled: state.status == .active, size: 30)
                Text(status)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(state.status == .active ? palette.sideInk(state.currentSide) : palette.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 6)
            total
                .font(NBFont.timer(size: 36))
                .foregroundStyle(state.status == .paused ? palette.secondaryText : palette.primaryText)
                .multilineTextAlignment(.leading)
                // Live timer text takes all the width it's offered.
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("Started \(state.sessionStart, style: .time)")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(palette.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(status))
        .accessibilityValue(Text(LiveActivityFormat.spoken(state.totalAccumulated)))
    }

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

    private var status: String {
        guard state.status == .active else { return String(localized: "Paused") }
        return state.currentSide == .left ? String(localized: "Feeding on left") : String(localized: "Feeding on right")
    }
}

/// Before the first feed.
struct HomeWidgetNoFeeds: View {
    @Environment(\.activityPalette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            TinyBee(width: 40)
            Spacer(minLength: 6)
            Text("No feeds yet")
                .font(.system(size: 19, weight: .bold, design: .rounded))
                .foregroundStyle(palette.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text("Tap to start one")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(palette.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: - Buttons

/// The medium widget's buttons during a feed: Left and Right side by side, End under them. Each
/// opens the app, which then does it at once: the running side pauses, the other side switches
/// to it (or resumes on it when paused), and End ends the feed and shows its summary.
///
/// Links, not App Intents: an intent's change only shows once iOS has woken the app in the
/// background and redrawn the widget, which took 3 to 4 seconds on device.
struct HomeWidgetButtons: View {
    let feed: FeedingActivityAttributes.ContentState
    let sessionID: UUID
    @Environment(\.activityPalette) private var palette

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                sideButton(.left)
                sideButton(.right)
            }
            Link(destination: NewbeeLink.endFeed(sessionID)) {
                HStack(spacing: 6) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 12, weight: .bold))
                    Text("End")
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .foregroundStyle(palette.destructiveInk)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(palette.destructiveInk.opacity(0.14)))
            }
            .frame(height: 46)
            .accessibilityLabel("End feeding")
        }
    }

    private func sideButton(_ side: Side) -> some View {
        let url = feed.isRunning(side) ? NewbeeLink.pauseFeed(sessionID) : NewbeeLink.startFeed(on: side)
        return Link(destination: url) {
            HomeWidgetSideButton(side: side, state: feed)
        }
        .accessibilityLabel(accessibilityLabel(side))
    }

    private func accessibilityLabel(_ side: Side) -> String {
        let name = side == .left ? String(localized: "left") : String(localized: "right")
        if feed.isRunning(side) { return String(localized: "Pause feeding on \(name)") }
        if feed.status == .paused { return String(localized: "Resume on \(name)") }
        return String(localized: "Switch to \(name)")
    }
}

/// One side's button during a feed: its name and that side's time. Filled for the side that's
/// running, which shows a small pause sign since a tap pauses it.
struct HomeWidgetSideButton: View {
    let side: Side
    let state: FeedingActivityAttributes.ContentState
    @Environment(\.activityPalette) private var palette

    private var isRunning: Bool { state.isRunning(side) }

    var body: some View {
        VStack(spacing: 2) {
            Text(side == .left ? "Left" : "Right")
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            detail
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(isRunning ? palette.onFill : palette.sideInk(side))
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
            if isRunning {
                shape.fill(palette.sideFill(side))
            } else {
                shape.fill(palette.sideFill(side).opacity(0.2))
            }
        }
        .overlay(alignment: .topTrailing) {
            if isRunning {
                Image(systemName: "pause.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(palette.onFill)
                    .padding(7)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder
    private var detail: some View {
        if isRunning, let start = state.runningSideTimerStart {
            Text(timerInterval: start...Date.distantFuture, countsDown: false)
        } else {
            Text(LiveActivityFormat.clock(state.accumulated(on: side)))
        }
    }
}

// MARK: - Whole widget

/// The widget's colors and its tap target around `HomeWidgetContent`: the palette for the
/// appearance, and the theme's card behind it. The extension adds the container background; the
/// review gallery draws a rounded card instead.
struct HomeWidgetRoot: View {
    let snapshot: HomeWidgetSnapshot
    let size: HomeWidgetSize
    var photo: UIImage?
    /// The Home Screen's appearance, used when the app's Appearance is System.
    let systemColorScheme: ColorScheme

    var colorScheme: ColorScheme {
        switch snapshot.appearance {
        case .system: systemColorScheme
        case .light: .light
        case .dark: .dark
        }
    }

    var palette: ActivityPalette {
        .homeWidget(snapshot.theme, colorScheme)
    }

    var body: some View {
        HomeWidgetContent(snapshot: snapshot, size: size, photo: photo)
            .environment(\.activityPalette, palette)
            .environment(\.colorScheme, colorScheme)
    }
}
