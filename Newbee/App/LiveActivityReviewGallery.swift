#if DEBUG
import NewbeeKit
import NewbeeShared
import SwiftUI
import UIKit

/// The since-last-feed Live Activity drawn inside the app, for review screenshots
/// (`NewbeeUITests/ReviewScreenshots.swift`): the simulator can't put a real activity on a Lock
/// Screen that a UI test can photograph. Uses the very view the widget draws
/// (`SinceLastFeedActivityContent`), on mock Lock Screen and Dynamic Island shapes.
///
/// UI tests only: `-uiTesting -liveActivityReview lockScreen` (or `lockScreenPink`, the pink
/// theme's blush card, `lockScreenThemes`, one card in each other color theme, `lightCards` /
/// `darkCards`, every Live Activity color from Settings, `island`, or `carPlay`, the small layout
/// CarPlay and Apple Watch show), or `sleep`, every state of the sleep activity. The Home Screen widget too: `homeWidgetLight`,
/// `homeWidgetDark` (every state) and `homeWidgetThemes`.
struct LiveActivityReviewGallery: View {
    enum Page: String {
        case lockScreen, lockScreenPink, lockScreenThemes, lightCards, darkCards, island, carPlay, sleep
        case homeWidgetLight, homeWidgetDark, homeWidgetThemes
    }

    static var requestedPage: Page? {
        guard AppConfiguration.isUITesting,
              let value = UserDefaults.standard.string(forKey: "liveActivityReview") else { return nil }
        return Page(rawValue: value)
    }

    let page: Page

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.62, green: 0.78, blue: 0.95), Color(red: 0.95, green: 0.80, blue: 0.70)],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()
            switch page {
            case .lockScreen: lockScreen(.night)
            case .lockScreenPink: lockScreen(.blush)
            case .lockScreenThemes: themedLockScreens
            case .lightCards: cards([.black] + LiveActivityColor.lightCards)
            case .darkCards: cards(LiveActivityColor.darkCards)
            case .island: island
            case .carPlay: carPlay
            case .sleep: sleep
            case .homeWidgetLight: homeWidgets(.light)
            case .homeWidgetDark: homeWidgets(.dark)
            case .homeWidgetThemes: homeWidgetThemes
            }
        }
        .environment(\.colorScheme, .dark)
    }

    /// The first two samples on each tinted theme's card.
    private var themedLockScreens: some View {
        VStack(spacing: 8) {
            ForEach([NBTheme.sage, .ocean, .lavender, .peach]) { theme in
                let palette = ActivityPalette.lockScreen(theme)
                VStack(alignment: .leading, spacing: 4) {
                    caption(theme.rawValue.capitalized)
                    ForEach(Sample.all.prefix(2)) { sample in
                        SinceLastFeedActivityContent(
                            state: sample.state, babyName: sample.name, since: sample.state.sinceLastFeedStart!,
                            style: .island, photo: sample.photo
                        )
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(palette.background))
                        .environment(\.activityPalette, palette)
                        .environment(\.colorScheme, palette.colorScheme)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.top, 50)
    }

    /// One sample on each Live Activity color's card (Settings → Appearance → Live Activity),
    /// then the expanded Dynamic Island with the last one's "+".
    private func cards(_ colors: [LiveActivityColor]) -> some View {
        VStack(spacing: 6) {
            ForEach(colors, id: \.self) { color in
                let palette = ActivityPalette.card(color, theme: .standard)
                VStack(alignment: .leading, spacing: 3) {
                    caption(color.title)
                    SinceLastFeedActivityContent(
                        state: Sample.all[1].state, babyName: Sample.all[1].name,
                        since: Sample.all[1].state.sinceLastFeedStart!, style: .island, photo: Sample.all[1].photo
                    )
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(palette.background))
                    .environment(\.activityPalette, palette)
                    .environment(\.colorScheme, palette.colorScheme)
                }
            }
            if let shown = colors.last {
                VStack(alignment: .leading, spacing: 3) {
                    caption("Dynamic Island · \(shown.title)")
                    SinceLastFeedActivityContent(
                        state: Sample.all[0].state, babyName: Sample.all[0].name,
                        since: Sample.all[0].state.sinceLastFeedStart!, style: .island, photo: Sample.all[0].photo
                    )
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 36, style: .continuous).fill(Color.black))
                    .environment(\.activityPalette, ActivityPalette.island(shown, theme: .standard))
                    .environment(\.colorScheme, .dark)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.top, 50)
    }

    private func lockScreen(_ palette: ActivityPalette) -> some View {
        VStack(spacing: 10) {
            Text(Date.now, format: .dateTime.hour().minute())
                .font(.system(size: 72, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .padding(.bottom, 4)
            ForEach(Sample.all) { sample in
                VStack(alignment: .leading, spacing: 4) {
                    caption(sample.caption)
                    SinceLastFeedActivityContent(
                        state: sample.state, babyName: sample.name, since: sample.state.sinceLastFeedStart!,
                        style: .lockScreen, photo: sample.photo
                    )
                    .padding(16)
                    .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(palette.background))
                    .environment(\.activityPalette, palette)
                    .environment(\.colorScheme, palette.colorScheme)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
    }

    private var island: some View {
        VStack(spacing: 14) {
            ForEach(Sample.all.prefix(2)) { sample in
                VStack(alignment: .leading, spacing: 4) {
                    caption("Dynamic Island, expanded · \(sample.caption)")
                    SinceLastFeedActivityContent(
                        state: sample.state, babyName: sample.name, since: sample.state.sinceLastFeedStart!,
                        style: .island, photo: sample.photo
                    )
                    .padding(.horizontal, 22)
                    .padding(.top, 44)
                    .padding(.bottom, 18)
                    .background(alignment: .top) {
                        ZStack(alignment: .top) {
                            RoundedRectangle(cornerRadius: 46, style: .continuous).fill(Color.black)
                            // Where the camera sits.
                            Capsule().fill(Color(white: 0.08)).frame(width: 120, height: 34).padding(.top, 8)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11)
        .padding(.top, 6)
    }

    /// The small layout (`SmallActivityContent`) on a mock CarPlay Dashboard, at about a
    /// Dashboard tile's size, then on an Apple Watch Smart Stack shape. Feeding first (running,
    /// paused, still feeding?), then since the last feed.
    private var carPlay: some View {
        let samples = SmallSample.all
        return ZStack {
            Color(white: 0.11).ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    darkCaption("CarPlay Dashboard (approximate size)")
                    ForEach(samples) { sample in
                        VStack(alignment: .leading, spacing: 3) {
                            darkCaption(sample.caption)
                            smallTile(sample, width: 300, height: 72, corner: 18)
                        }
                    }
                    darkCaption("Apple Watch Smart Stack")
                        .padding(.top, 6)
                    HStack(spacing: 10) {
                        smallTile(samples[0], width: 176, height: 76, corner: 22)
                        smallTile(samples[4], width: 176, height: 76, corner: 22)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
        }
        .accessibilityIdentifier("liveActivityReview.carPlay")
    }

    private func smallTile(_ sample: SmallSample, width: CGFloat, height: CGFloat, corner: CGFloat) -> some View {
        SmallActivityContent(
            state: sample.state, babyName: sample.name, isStale: sample.isStale, photo: sample.photo
        )
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(width: width, height: height)
        .background(RoundedRectangle(cornerRadius: corner, style: .continuous).fill(Color.black))
        .environment(\.activityPalette, ActivityPalette.island(.matchTheme, theme: .standard))
        .environment(\.colorScheme, .dark)
    }

    // MARK: - Sleep

    /// The sleep activity (`SleepActivityContent`) above the since-last-feed card, as on the Lock
    /// Screen, then once the reminder is due, on a light card, in the island and in CarPlay.
    private var sleep: some View {
        let asleep = SleepActivityAttributes.ContentState(
            sleepID: UUID(), startedAt: .now.addingTimeInterval(-2538), remindAt: .now.addingTimeInterval(4662)
        )
        let due = SleepActivityAttributes.ContentState(
            sleepID: UUID(), startedAt: .now.addingTimeInterval(-7260), remindAt: .now.addingTimeInterval(-60)
        )
        let noReminder = SleepActivityAttributes.ContentState(sleepID: UUID(), startedAt: .now.addingTimeInterval(-2538))
        return VStack(alignment: .leading, spacing: 8) {
            caption("Lock Screen · asleep, with the since-last-feed card")
            sleepCard(asleep, palette: .night)
            SinceLastFeedActivityContent(
                state: Sample.all[1].state, babyName: Sample.all[1].name,
                since: Sample.all[1].state.sinceLastFeedStart!, photo: Sample.all[1].photo
            )
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.black))
            caption("Reminder due")
            sleepCard(due, palette: .night)
            caption("Reminder off · pink theme")
            sleepCard(noReminder, palette: .blush)
            caption("Dynamic Island, expanded")
            SleepActivityContent(state: asleep, isStale: false, style: .island)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 36, style: .continuous).fill(Color.black))
            caption("CarPlay and Apple Watch")
            SmallSleepContent(state: asleep, isStale: false)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .frame(width: 300, height: 72)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.black))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.top, 50)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("liveActivityReview.sleep")
    }

    private func sleepCard(_ state: SleepActivityAttributes.ContentState, palette: ActivityPalette) -> some View {
        SleepActivityContent(state: state, isStale: false)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(palette.background))
            .environment(\.activityPalette, palette)
            .environment(\.colorScheme, palette.colorScheme)
    }

    // MARK: - Home Screen widget

    /// Every state in one appearance, at an iPhone 16 Pro's small widget size: since the last
    /// feed (photo, then a bottle with no photo), a feed running and paused, before any feed, and
    /// running on the right.
    private func homeWidgets(_ scheme: ColorScheme) -> some View {
        VStack(spacing: 24) {
            HStack(spacing: 24) {
                homeWidget(WidgetSample.ended, scheme: scheme, photo: Sample.all[0].photo)
                homeWidget(WidgetSample.bottle, scheme: scheme)
            }
            HStack(spacing: 24) {
                homeWidget(WidgetSample.running, scheme: scheme)
                homeWidget(WidgetSample.paused, scheme: scheme)
            }
            HStack(spacing: 24) {
                homeWidget(HomeWidgetSnapshot(state: nil), scheme: scheme)
                homeWidget(WidgetSample.runningRight, scheme: scheme)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 60)
        .accessibilityIdentifier("liveActivityReview.homeWidget")
    }

    /// The widget in the other color themes, light and dark in turn.
    private var homeWidgetThemes: some View {
        VStack(spacing: 24) {
            HStack(spacing: 24) {
                homeWidget(themed(WidgetSample.ended, .pink), scheme: .light, photo: Sample.all[0].photo)
                homeWidget(themed(WidgetSample.running, .pink), scheme: .dark)
            }
            HStack(spacing: 24) {
                homeWidget(themed(WidgetSample.paused, .sage), scheme: .dark)
                homeWidget(themed(WidgetSample.bottle, .ocean), scheme: .light)
            }
            HStack(spacing: 24) {
                homeWidget(themed(WidgetSample.running, .lavender), scheme: .dark)
                homeWidget(themed(WidgetSample.ended, .peach), scheme: .light, photo: Sample.all[0].photo)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 60)
        .accessibilityIdentifier("liveActivityReview.homeWidget")
    }

    private func themed(_ snapshot: HomeWidgetSnapshot, _ theme: NBTheme) -> HomeWidgetSnapshot {
        var snapshot = snapshot
        snapshot.theme = theme
        return snapshot
    }

    private func homeWidget(_ snapshot: HomeWidgetSnapshot, scheme: ColorScheme, photo: UIImage? = nil) -> some View {
        let root = HomeWidgetRoot(snapshot: snapshot, photo: photo, systemColorScheme: scheme)
        return root
            .padding(16)
            .frame(width: 170, height: 170)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(root.palette.background))
            .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
    }

    private func darkCaption(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color(white: 0.75))
            .padding(.leading, 6)
    }

    private func caption(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color(white: 0.15))
            .padding(.leading, 6)
    }
}

private struct Sample: Identifiable {
    let id: Int
    let caption: String
    let name: String
    let photo: UIImage?
    let state: FeedingActivityAttributes.ContentState

    static let all: [Sample] = [
        Sample(
            id: 0, caption: "Bottle · photo", name: "Millie", photo: samplePhoto,
            state: ended(minutesAgo: 28.5, left: 0, right: 0, side: .right, bottle: BottleAmount(1, .fluidOunces))
        ),
        Sample(
            id: 1, caption: "Breastfeed · photo · over an hour", name: "Millie", photo: samplePhoto,
            state: ended(minutesAgo: 65, left: 12 * 60, right: 9 * 60, side: .right, bottle: nil)
        ),
        Sample(
            id: 2, caption: "No photo: initial", name: "Ella", photo: nil,
            state: ended(minutesAgo: 6, left: 0, right: 0, side: .left, bottle: BottleAmount(90, .milliliters))
        ),
        Sample(
            id: 3, caption: "No name or photo · one side", name: "", photo: nil,
            state: ended(minutesAgo: 182, left: 15 * 60, right: 0, side: .left, bottle: nil)
        ),
    ]

    private static func ended(
        minutesAgo: Double, left: TimeInterval, right: TimeInterval, side: Side, bottle: BottleAmount?
    ) -> FeedingActivityAttributes.ContentState {
        let end = Date.now.addingTimeInterval(-minutesAgo * 60)
        return FeedingActivityAttributes.ContentState(
            status: .ended, currentSide: side, sessionStart: end.addingTimeInterval(-(left + right)),
            currentSegmentStart: nil, leftAccumulated: left, rightAccumulated: right,
            pausedAt: end, revision: 1, lastBottle: bottle
        )
    }

    /// A stand-in for a baby photo: a soft background with a baby emoji, made square like the
    /// avatar file the app saves.
    private static let samplePhoto: UIImage = {
        let size = CGSize(width: 192, height: 192)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let colors = [UIColor(red: 1, green: 0.86, blue: 0.75, alpha: 1).cgColor, UIColor(red: 0.98, green: 0.7, blue: 0.62, alpha: 1).cgColor]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1]) {
                context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
            let emoji = NSAttributedString(string: "👶", attributes: [.font: UIFont.systemFont(ofSize: 130)])
            let textSize = emoji.size()
            emoji.draw(at: CGPoint(x: (size.width - textSize.width) / 2, y: (size.height - textSize.height) / 2 + 6))
        }
        return LiveActivityAvatar.squareThumbnail(of: image)
    }()
}
/// Home Screen widget samples, in the standard theme with the System appearance.
private enum WidgetSample {
    static let ended = HomeWidgetSnapshot(state: Sample.all[1].state, babyName: "Millie")
    static let bottle = HomeWidgetSnapshot(state: Sample.all[2].state, babyName: "Ella")
    static let running = HomeWidgetSnapshot(state: SmallSample.all[0].state, babyName: "Millie")
    static let paused = HomeWidgetSnapshot(state: SmallSample.all[1].state, babyName: "Millie")
    /// "Feeding on right" is the widest status line (cut off on a real iPhone once).
    static let runningRight = HomeWidgetSnapshot(state: SmallSample.all[2].state, babyName: "Millie")
}

/// Samples for the small layout: a feed running, paused and left running too long, then three
/// since-last-feed ones.
private struct SmallSample: Identifiable {
    let id: Int
    let caption: String
    let name: String
    let photo: UIImage?
    let isStale: Bool
    let state: FeedingActivityAttributes.ContentState

    static let all: [SmallSample] = [
        SmallSample(
            id: 0, caption: "Feeding · left running", name: "Millie", photo: nil, isStale: false,
            state: openFeed(.active, side: .left, left: 4 * 60, right: 6 * 60, runningFor: 8 * 60)
        ),
        SmallSample(
            id: 1, caption: "Paused", name: "Millie", photo: nil, isStale: false,
            state: openFeed(.paused, side: .right, left: 9 * 60, right: 5 * 60 + 20, runningFor: 0)
        ),
        SmallSample(
            id: 2, caption: "Still feeding? (left running for hours)", name: "Millie", photo: nil, isStale: true,
            state: openFeed(.active, side: .right, left: 15 * 60, right: 10 * 60, runningFor: 3 * 3600)
        ),
        SmallSample(
            id: 3, caption: "Since last feed · photo", name: "Millie", photo: Sample.all[0].photo, isStale: false,
            state: Sample.all[0].state
        ),
        SmallSample(
            id: 4, caption: "Since last feed · photo · over an hour", name: "Millie", photo: Sample.all[1].photo,
            isStale: false, state: Sample.all[1].state
        ),
        SmallSample(
            id: 5, caption: "Since last feed · no photo: initial", name: "Ella", photo: nil, isStale: false,
            state: Sample.all[2].state
        ),
    ]

    /// A feed still open: `left` and `right` are the finished segments, and the current side has
    /// been running for `runningFor` more when active.
    private static func openFeed(
        _ status: FeedingActivityAttributes.ContentState.Status, side: Side,
        left: TimeInterval, right: TimeInterval, runningFor: TimeInterval
    ) -> FeedingActivityAttributes.ContentState {
        let now = Date.now
        let segmentStart = status == .active ? now.addingTimeInterval(-runningFor) : nil
        return FeedingActivityAttributes.ContentState(
            status: status, currentSide: side,
            sessionStart: now.addingTimeInterval(-(left + right + runningFor + 60)),
            currentSegmentStart: segmentStart, leftAccumulated: left, rightAccumulated: right,
            pausedAt: status == .paused ? now.addingTimeInterval(-60) : nil, revision: 1, lastBottle: nil
        )
    }
}
#endif
