// Compiled into both the app and the widget extension (like LiveActivityIntents/), so the app
// can draw the exact widget for review screenshots (`LiveActivityReviewGallery`).

import NewbeeKit
import NewbeeShared
import SwiftUI
import UIKit

/// The Home Screen widget, small only (docs/LIVE_ACTIVITIES.md §10, docs/UX_SPEC.md §3.12).
///
/// After a feed:
///
/// ```
///   (photo)🐝            (🍼)
///
///   2 hr, 15 min ago
///   Last fed 9:42 PM
///   90 mL
/// ```
///
/// During a feed: the running side, the total ticking and when it started. Tapping opens the
/// timer during a feed, else Home.
///
/// Colors follow the app: the theme's card and accent, in light or dark per the app's Appearance
/// setting (`HomeWidgetSnapshot.appearance`; System follows the Home Screen).
struct HomeWidgetContent: View {
    let snapshot: HomeWidgetSnapshot
    /// The baby's photo; `nil` draws the initial (or the bee with no name either).
    var photo: UIImage?

    var body: some View {
        HomeWidgetGlance(snapshot: snapshot, photo: photo)
    }

    /// Where a tap goes: the timer during a feed, else Home.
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
}

// MARK: - Glance

/// The whole widget: the feed now, or the time since the last one.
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
                // "Feeding on right" is wider than the small widget allows on some iPhones (it
                // was cut off on Robby's); the badge already names the side, so drop it then.
                ViewThatFits(in: .horizontal) {
                    Text(status)
                    Text(shortStatus)
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(state.status == .active ? palette.sideInk(state.currentSide) : palette.secondaryText)
                .lineLimit(1)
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

    /// `status` without the side, for when it doesn't fit next to the badge.
    private var shortStatus: String {
        state.status == .active ? String(localized: "Feeding") : String(localized: "Paused")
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

// MARK: - Whole widget

/// The widget's colors and its tap target around `HomeWidgetContent`: the palette for the
/// appearance, and the theme's card behind it. The extension adds the container background; the
/// review gallery draws a rounded card instead.
struct HomeWidgetRoot: View {
    let snapshot: HomeWidgetSnapshot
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
        HomeWidgetContent(snapshot: snapshot, photo: photo)
            .environment(\.activityPalette, palette)
            .environment(\.colorScheme, colorScheme)
    }
}
