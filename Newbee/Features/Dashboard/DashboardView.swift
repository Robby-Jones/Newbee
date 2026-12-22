import NewbeeKit
import NewbeeShared
import SwiftData
import SwiftUI

/// Home (docs/UX_SPEC.md §3.2): who the baby is, how long since the last feed and how far that is
/// into the usual gap, three big round buttons (Breastfeed, Bottle, Pumping), and the last 24
/// hours as a timeline. Answers the 3 a.m. questions in one glance; everything older lives in
/// History and Insights.
struct DashboardView: View {
    @Environment(FeedingSessionUIModel.self) private var sessionModel: FeedingSessionUIModel?
    @Environment(BottleLogUIModel.self) private var bottleModel: BottleLogUIModel?
    @Environment(PumpLogUIModel.self) private var pumpModel: PumpLogUIModel?
    @Environment(NightShiftModel.self) private var nightShift: NightShiftModel?
    /// Enough feeds for the week behind the usual gap (`FeedingRhythm`), about 17 a day.
    @Query(FeedingSession.completedFeeds(limit: 120)) private var recent: [FeedingSession]
    /// Enough pumping sessions for the last 24 hours.
    @Query(FeedingSession.completedPumps(limit: 24)) private var recentPumps: [FeedingSession]
    @Query(sort: \Baby.createdAt) private var babies: [Baby]
    @Environment(AppPreferences.self) private var preferences: AppPreferences?
    /// The breastfeed open in the edit sheet, from a tap in the timeline.
    @State private var editing: SessionSnapshot?

    var body: some View {
        let entries = recent.compactMap(\.feedEntry)
        // Minute ticks keep "2 h 14 min ago" and the day boundary current without per-second work.
        TimelineView(.everyMinute) { context in
            // The tick's date is the start of the minute; a feed logged since then would count
            // as "in the future" and be left out, so use the real time.
            let now = max(context.date, .now)
            let summary = DashboardSummary(entries: entries, now: now)
            let rhythm = FeedingRhythm(entries: entries, now: now, countingFrom: preferences?.reminders.basis ?? .start)
            ScrollView {
                VStack(spacing: NBSpacing.xl) {
                    ProfileHeader(baby: babies.first, now: now)
                    if let sessionModel, sessionModel.activeSession != nil {
                        ActiveFeedCard(model: sessionModel, showsBar: rhythm != nil)
                    } else {
                        LastFeedCard(summary: summary, rhythm: rhythm, now: now)
                    }
                    QuickActions(now: now)
                    // Below the buttons, so they never move under a thumb at 3 a.m.
                    if let nightShift {
                        NightShiftCardView(model: nightShift, now: now, entries: entries, volumeUnit: bottleModel?.unit ?? .milliliters)
                    }
                    TimelineSection(
                        items: HistoryTimeline.last24Hours(
                            feeds: entries,
                            pumps: recentPumps.compactMap(\.pumpEntry),
                            now: now
                        ),
                        totals: summary.last24Hours,
                        canEdit: canEdit,
                        onEdit: edit
                    )
                }
                .padding(.horizontal, NBSpacing.l)
                .padding(.vertical, NBSpacing.m)
            }
        }
        .background(NBColor.canvas)
        .navigationTitle("Home")
        .toolbar(.hidden, for: .navigationBar)
        .breastFeedEditSheet($editing)
    }

    private func canEdit(_ item: HistoryItem) -> Bool {
        switch item {
        case .pump: pumpModel != nil
        case .feed(let row): row.entry.kind == .bottle ? bottleModel != nil : sessionModel != nil
        }
    }

    /// The same edit sheets as History: bottles through the bottle log, pumping through the
    /// pump log, breastfeeds here.
    private func edit(_ item: HistoryItem) {
        let entry: FeedEntry
        switch item {
        case .pump(let pump):
            pumpModel?.presentEdit(sessionID: pump.id)
            return
        case .feed(let row):
            entry = row.entry
        }
        if entry.kind == .bottle {
            bottleModel?.presentEdit(sessionID: entry.id)
        } else if let session = recent.first(where: { $0.id == entry.id }) {
            editing = session.sessionSnapshot
        }
    }

    static func greeting(at date: Date, calendar: Calendar = .current) -> String {
        switch calendar.component(.hour, from: date) {
        case 5..<12: String(localized: "Good morning")
        case 12..<17: String(localized: "Good afternoon")
        case 17..<22: String(localized: "Good evening")
        default: String(localized: "Hello, night owl")
        }
    }

    /// "14 min ago", "2 h 15 min ago", "just now": the Bottle and Pumping captions under the
    /// round buttons. Same parts as the card above, so past a day it reads "1 d 2 h 5 min ago".
    static func compactAgo(_ interval: TimeInterval) -> String {
        let interval = DurationText.sanitized(interval)
        if interval < 60 { return String(localized: "just now") }
        return String(localized: "\(DurationText.sinceLastFeed(interval)) ago")
    }
}

/// The baby's photo, name and age from Settings, or a greeting when there's no profile yet.
private struct ProfileHeader: View {
    let baby: Baby?
    let now: Date
    @Environment(BabyPhotoStore.self) private var photo: BabyPhotoStore?

    var body: some View {
        let name = baby?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        HStack(spacing: NBSpacing.m) {
            BabyAvatar(image: photo?.image, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(name.isEmpty ? DashboardView.greeting(at: now) : name)
                    .font(.title2.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                if let birthDate = baby?.birthDate {
                    Text(BabyAge.text(from: birthDate, now: now))
                        .font(.subheadline)
                        .foregroundStyle(NBColor.secondaryText)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// "Since last feed · 1 h 44 min" and a bar toward the usual gap ("Usually around 10:30 PM").
/// Until there's enough history for a usual gap, a line about the last feed instead.
private struct LastFeedCard: View {
    let summary: DashboardSummary
    let rhythm: FeedingRhythm?
    let now: Date
    /// Settings' "Count from"; a change redraws the card straight away.
    @Environment(AppPreferences.self) private var preferences: AppPreferences?
    @Environment(BottleLogUIModel.self) private var bottleModel: BottleLogUIModel?

    var body: some View {
        Card {
            if let last = summary.lastFeed,
               let since = summary.timeSinceLastFeed(at: now, countingFrom: preferences?.reminders.basis ?? .start) {
                VStack(alignment: .leading, spacing: NBSpacing.s) {
                    Text("Since last feed")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(NBColor.secondaryText)
                    HeroDuration(text: since < 60 ? String(localized: "Just now") : DurationText.sinceLastFeed(since))
                    if let rhythm {
                        RhythmBar(progress: rhythm.progress(at: now))
                        HeroCaptions(leading: Self.time(rhythm.anchor), trailing: usually(rhythm))
                    } else {
                        Text(detail(last))
                            .font(.subheadline)
                            .foregroundStyle(NBColor.secondaryText)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Time since last feed")
                .accessibilityValue(spoken(last: last, since: since))
                .accessibilityIdentifier("home.lastFeed")
            } else {
                VStack(alignment: .leading, spacing: NBSpacing.s) {
                    Text("No feeds yet")
                        .font(.title2.weight(.bold))
                    Text("Tap Breastfeed or Bottle below to log the first one.")
                        .font(.subheadline)
                        .foregroundStyle(NBColor.secondaryText)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private static func time(_ date: Date) -> String {
        date.formatted(.dateTime.hour().minute())
    }

    private func usually(_ rhythm: FeedingRhythm) -> String {
        String(localized: "Usually around \(Self.time(rhythm.roundedExpected()))")
    }

    private func detail(_ entry: FeedEntry) -> String {
        let time = Self.time(entry.start)
        if let sides = FeedText.sides(entry) {
            return String(localized: "Breast · \(sides) · \(time)")
        }
        return "\(FeedText.title(entry, unit: bottleModel?.unit ?? .milliliters)) · \(time)"
    }

    private func spoken(last: FeedEntry, since: TimeInterval) -> String {
        var parts = [since < 60 ? String(localized: "Just now") : DurationText.spoken(since), detail(last)]
        if let rhythm { parts.append(usually(rhythm)) }
        return parts.joined(separator: ". ")
    }
}

/// The running feed in place of the last feed card, with the same rows so the buttons below
/// don't move when a feed starts or ends. Tapping it opens the timer.
private struct ActiveFeedCard: View {
    let model: FeedingSessionUIModel
    /// Whether the last feed card shows its bar.
    let showsBar: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var numberHeight: CGFloat = HeroDuration.lineHeight

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let display = model.display(at: context.date)
            let left = "L \(DurationText.clock(display.left))"
            let right = "R \(DurationText.clock(display.right))"
            Button {
                model.openTimer()
            } label: {
                Card {
                    VStack(alignment: .leading, spacing: NBSpacing.s) {
                        HStack(spacing: NBSpacing.xs) {
                            if let side = display.activeSide {
                                LiveDot(color: NBColor.side(side))
                            } else {
                                Image(systemName: "pause.fill")
                            }
                            Text(display.isPaused ? "Feed paused" : "Feeding now")
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(NBColor.secondaryText)
                        TimerText(display.total, size: HeroDuration.digits, relativeTo: .largeTitle)
                            .frame(minHeight: numberHeight)
                        if showsBar {
                            SegmentBar(left: display.left, right: display.right, height: RhythmBar.thickness)
                                .frame(height: RhythmBar.height)
                                .accessibilityHidden(true)
                            HeroCaptions(leading: left, trailing: right)
                        } else {
                            Text("\(left) · \(right)")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(NBColor.secondaryText)
                        }
                    }
                }
            }
            .buttonStyle(PressableButtonStyle())
            .foregroundStyle(Color.primary)
            .accessibilityHint("Opens the feeding timer")
        }
    }
}

/// "1 h 44 min" with large digits and small units, whatever the language's units are.
private struct HeroDuration: View {
    static let digits: CGFloat = 60
    /// Room for the digits, kept for "Just now" too so the card doesn't grow after a minute.
    static let lineHeight: CGFloat = 72

    let text: String
    @ScaledMetric(relativeTo: .largeTitle) private var digitSize: CGFloat = HeroDuration.digits
    @ScaledMetric(relativeTo: .largeTitle) private var unitSize: CGFloat = 28
    @ScaledMetric(relativeTo: .largeTitle) private var height: CGFloat = HeroDuration.lineHeight

    var body: some View {
        Text(styled)
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .contentTransition(.numericText())
            .frame(minHeight: height)
    }

    private var styled: AttributedString {
        let characters = Array(text)
        let hasDigits = characters.contains(where: \.isNumber)
        return characters.indices.reduce(into: AttributedString()) { result, index in
            let character = characters[index]
            // The space before a number is a large one, so each unit stays with its own number.
            let startsNumber = character.isWhitespace && characters.indices.contains(index + 1) && characters[index + 1].isNumber
            var piece = AttributedString(String(character))
            let size = character.isNumber || startsNumber ? digitSize : (hasDigits ? unitSize : digitSize * 0.7)
            piece.font = Font.system(size: size, weight: .bold, design: .rounded).monospacedDigit()
            result += piece
        }
    }
}

/// Time since the last feed against the usual gap. The mark is the usual gap, with room after it
/// for a longer one. The fill keeps its color past the mark: late isn't wrong.
private struct RhythmBar: View {
    static let thickness: CGFloat = 16
    static let height: CGFloat = 26
    /// Where the usual gap sits along the bar.
    private static let markPosition: CGFloat = 0.76

    /// 1 at the usual gap (`FeedingRhythm.progress`).
    let progress: Double

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.1))
                    .frame(height: Self.thickness)
                Capsule()
                    .fill(NBColor.accent)
                    .frame(width: min(width, max(Self.thickness, width * Self.markPosition * progress)), height: Self.thickness)
                Capsule()
                    .fill(Color.primary)
                    .frame(width: 3, height: Self.height)
                    .padding(.horizontal, 2)
                    .background(NBColor.card)
                    .offset(x: width * Self.markPosition - 3.5)
            }
            .frame(height: Self.height)
        }
        .frame(height: Self.height)
        .accessibilityHidden(true)
    }
}

/// The two captions under the bar, one above the other when they don't fit side by side.
private struct HeroCaptions: View {
    let leading: String
    let trailing: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(leading).foregroundStyle(NBColor.secondaryText)
                Spacer(minLength: NBSpacing.m)
                Text(trailing)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(leading).foregroundStyle(NBColor.secondaryText)
                Text(trailing)
            }
        }
        .font(.subheadline.monospacedDigit())
    }
}

/// Breastfeed, Bottle and Pumping as big round buttons with when each was last used.
///
/// Breastfeed opens the alternating Left / Right timer, where the parent picks the side (the
/// suggested one is marked there). While a feed runs it just reopens the timer, so a tap on
/// Home never switches sides by accident.
private struct QuickActions: View {
    let now: Date

    @Environment(FeedingSessionUIModel.self) private var sessionModel: FeedingSessionUIModel?
    @Environment(BottleLogUIModel.self) private var bottleModel: BottleLogUIModel?
    @Environment(PumpLogUIModel.self) private var pumpModel: PumpLogUIModel?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: NBSpacing.l))
            : AnyLayout(HStackLayout(alignment: .top, spacing: NBSpacing.m))
        layout {
            if let sessionModel {
                breastfeedAction(sessionModel)
            }
            if let bottleModel {
                bottleAction(bottleModel)
            }
            if let pumpModel {
                pumpAction(pumpModel)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, NBSpacing.s)
        .onAppear {
            bottleModel?.refresh()
            pumpModel?.refresh()
        }
    }

    private func breastfeedAction(_ model: FeedingSessionUIModel) -> some View {
        let active = model.activeSession
        let running = active?.status == .active
        let caption: String = if let active {
            active.status == .active ? String(localized: "Feeding") : String(localized: "Paused")
        } else {
            String(localized: "Next: \(model.controller.suggestedNextSide.title)")
        }
        let side = active?.openSegment?.side ?? .left
        return QuickActionCircle(
            title: String(localized: "Breastfeed"),
            icon: active == nil ? .feed(.breastfeed) : .system("timer"),
            tint: NBColor.side(side),
            ink: NBColor.sideInk(side),
            filled: running,
            caption: caption
        ) {
            model.openTimer()
        }
        .accessibilityLabel(String(localized: "Breastfeed"))
        .accessibilityValue(caption)
        .accessibilityHint(active == nil
            ? String(localized: "Opens the Left and Right timer")
            : String(localized: "Opens the feeding timer"))
        .accessibilityIdentifier("breastfeedButton")
    }

    private func bottleAction(_ model: BottleLogUIModel) -> some View {
        let caption = model.recent.first.map { DashboardView.compactAgo(now.timeIntervalSince($0.startedAt)) }
            ?? String(localized: "Not yet")
        return QuickActionCircle(
            title: String(localized: "Bottle"),
            icon: .feed(.bottle),
            tint: NBColor.bottleBreastMilk,
            ink: NBColor.bottleBreastMilkInk,
            filled: false,
            caption: caption
        ) {
            model.presentNew()
        }
        // Today's bottles stay in the label for VoiceOver (and the UI tests).
        .accessibilityLabel(String(localized: "Log bottle, \(model.todayLine)"))
        .accessibilityValue(caption)
        .accessibilityIdentifier("logBottleButton")
    }

    private func pumpAction(_ model: PumpLogUIModel) -> some View {
        let caption = model.latest.map { DashboardView.compactAgo(now.timeIntervalSince($0.startedAt)) }
            ?? String(localized: "Not yet")
        return QuickActionCircle(
            title: String(localized: "Pumping"),
            icon: .feed(.pumping),
            tint: NBColor.pump,
            ink: NBColor.pumpInk,
            filled: false,
            caption: caption
        ) {
            model.presentNew()
        }
        .accessibilityLabel(String(localized: "Log pumping, \(model.todayLine)"))
        .accessibilityValue(caption)
        .accessibilityIdentifier("logPumpButton")
    }
}

/// An SF Symbol (the running timer) or one of Newbee's own feed icons.
private enum DashboardIcon {
    case system(String)
    case feed(FeedGlyph)
}

/// A big round action with its name and a caption underneath ("Bottle", "2 h ago").
private struct QuickActionCircle: View {
    let title: String
    let icon: DashboardIcon
    /// Fill color: a light wash, or solid while `filled`.
    let tint: Color
    /// Icon color on the wash (a darker `tint` in light mode, for contrast).
    let ink: Color
    let filled: Bool
    let caption: String
    let action: () -> Void

    @ScaledMetric(relativeTo: .title) private var diameter: CGFloat = 84

    var body: some View {
        Button(action: action) {
            VStack(spacing: NBSpacing.s) {
                Group {
                    switch icon {
                    case .system(let name):
                        Image(systemName: name).font(.title.weight(.semibold))
                    case .feed(let glyph):
                        FeedIcon(glyph, size: 38, relativeTo: .title)
                    }
                }
                .foregroundStyle(filled ? NBColor.onSide : ink)
                .frame(width: diameter, height: diameter)
                .background(tint.opacity(filled ? 1 : 0.3), in: .circle)
                VStack(spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    // Two lines so "1 d 2 h 5 min ago" fits on a small phone instead of truncating.
                    Text(caption)
                        .font(.footnote)
                        .foregroundStyle(NBColor.secondaryText)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }
                .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
    }
}

/// The last 24 hours, newest first: every feed and pumping session on one line, with the space
/// between them following the time between them. Tap one to edit it. Older ones are in History.
private struct TimelineSection: View {
    let items: [HistoryItem]
    let totals: FeedTotals
    let canEdit: (HistoryItem) -> Bool
    let onEdit: (HistoryItem) -> Void
    @Environment(BottleLogUIModel.self) private var bottleModel: BottleLogUIModel?

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: NBSpacing.m) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Last 24 hours")
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text(totalsLine)
                        .font(.subheadline)
                        .foregroundStyle(NBColor.secondaryText)
                }
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        TimelineItem(
                            item: item,
                            next: items.indices.contains(index + 1) ? items[index + 1] : nil,
                            canEdit: canEdit(item),
                            onEdit: { onEdit(item) }
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// "8 feeds · 2 h 13 min breast · 3.5 oz bottle", leaving out what there wasn't any of.
    private var totalsLine: String {
        var parts = [totals.feedCount == 1 ? String(localized: "1 feed") : String(localized: "\(totals.feedCount) feeds")]
        if totals.breastCount > 0 {
            parts.append(String(localized: "\(DurationText.short(totals.breastDuration)) breast"))
        }
        if totals.bottleCount > 0 {
            parts.append(String(localized: "\(FeedText.volume(ml: totals.bottleML, unit: bottleModel?.unit ?? .milliliters)) bottle"))
        }
        return parts.joined(separator: " · ")
    }
}

/// One entry on the timeline and the stretch of line down to the entry before it.
private struct TimelineItem: View {
    let item: HistoryItem
    /// The entry below (earlier), if any.
    let next: HistoryItem?
    let canEdit: Bool
    let onEdit: () -> Void

    @Environment(BottleLogUIModel.self) private var bottleModel: BottleLogUIModel?
    @Environment(PumpLogUIModel.self) private var pumpModel: PumpLogUIModel?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .subheadline) private var scaledTimeWidth: CGFloat = 66
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 36

    private static let rowPadding: CGFloat = 4
    /// Half a point per minute, up to 6 hours, so 3 hours between feeds looks three times 1 hour.
    private static let pointsPerMinute: CGFloat = 0.5
    private static let longestGap: TimeInterval = 6 * 3_600

    /// At accessibility sizes the time goes above the title instead of in its own column.
    private var stacksTime: Bool { dynamicTypeSize.isAccessibilitySize }
    private var timeColumn: CGFloat { stacksTime ? 0 : scaledTimeWidth + NBSpacing.m }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onEdit) { row }
                .buttonStyle(PressableButtonStyle())
                .disabled(!canEdit)
                .accessibilityHint(canEdit ? Text("Opens it to edit") : Text(""))
                .accessibilityIdentifier("home.timeline.row")
            if let next {
                Group {
                    if let gap = gapText(next) {
                        Text(gap)
                            .font(.footnote)
                            .foregroundStyle(NBColor.secondaryText)
                            .padding(.leading, timeColumn + iconSize + NBSpacing.m)
                    } else {
                        Color.clear.frame(height: 1)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: connectorHeight(to: next), alignment: .leading)
            }
        }
        .background(alignment: .topLeading) {
            if next != nil {
                Capsule()
                    .fill(Color.primary.opacity(0.16))
                    .frame(width: 2)
                    .padding(.top, Self.rowPadding + iconSize + 4)
                    .offset(x: timeColumn + iconSize / 2 - 1)
                    .accessibilityHidden(true)
            }
        }
    }

    private var row: some View {
        HStack(alignment: .top, spacing: NBSpacing.m) {
            if !stacksTime {
                time
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(width: scaledTimeWidth, alignment: .trailing)
                    .frame(minHeight: iconSize)
            }
            FeedIcon(glyph, size: 22)
                .foregroundStyle(ink)
                .frame(width: iconSize, height: iconSize)
                .background(tint.opacity(0.3), in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: NBSpacing.xs) {
                if stacksTime { time }
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: NBSpacing.s) { titleAndDetail }
                    VStack(alignment: .leading, spacing: 2) { titleAndDetail }
                }
                if !notes.isEmpty {
                    Text(notes)
                        .font(.footnote)
                        .foregroundStyle(NBColor.secondaryText)
                        .lineLimit(3)
                }
            }
            .frame(maxWidth: .infinity, minHeight: iconSize, alignment: .leading)
        }
        .multilineTextAlignment(.leading)
        .foregroundStyle(Color.primary)
        .padding(.vertical, Self.rowPadding)
        .contentShape(Rectangle())
    }

    private var time: some View {
        Text(item.start, format: .dateTime.hour().minute())
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(NBColor.secondaryText)
    }

    @ViewBuilder
    private var titleAndDetail: some View {
        switch item {
        case .feed(let row):
            Text(FeedText.title(row.entry, unit: bottleModel?.unit ?? .milliliters))
                .font(.body.weight(.semibold))
            if let sides = FeedText.sideMinutes(row.entry) {
                Text(sides)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(NBColor.secondaryText)
                    .accessibilityLabel(FeedText.sides(row.entry) ?? sides)
            }
            if row.entry.needsReview { ReviewBadge() }
        case .pump(let entry):
            Text(PumpText.title(entry, unit: pumpModel?.unit ?? .milliliters))
                .font(.body.weight(.semibold))
            Text(PumpText.detail(entry, unit: pumpModel?.unit ?? .milliliters))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(NBColor.secondaryText)
        }
    }

    /// The gap to the feed before: "3 h 24 min" when it's the entry below, "4 h 17 min since
    /// 7:28 PM" when a pumping session sits in between.
    private func gapText(_ next: HistoryItem) -> String? {
        guard case .feed(let row) = item, let gap = row.sincePrevious else { return nil }
        if case .feed = next { return DurationText.short(gap) }
        let previous = row.entry.start.addingTimeInterval(-gap)
        return String(localized: "\(DurationText.short(gap)) since \(previous.formatted(.dateTime.hour().minute()))")
    }

    private func connectorHeight(to next: HistoryItem) -> CGFloat {
        let gap = min(item.start.timeIntervalSince(next.start), Self.longestGap)
        return max(8, CGFloat(gap / 60) * Self.pointsPerMinute - iconSize - 2 * Self.rowPadding)
    }

    private var notes: String {
        switch item {
        case .feed(let row): row.entry.notes
        case .pump(let entry): entry.notes
        }
    }

    private var glyph: FeedGlyph {
        switch item {
        case .feed(let row): row.entry.glyph
        case .pump: .pumping
        }
    }

    /// Breastfeeds match the Breastfeed button; here the color is the kind of entry, not a side.
    private var tint: Color {
        switch item {
        case .feed(let row): row.entry.kind == .breast ? NBColor.left : row.entry.tint
        case .pump: NBColor.pump
        }
    }

    private var ink: Color {
        switch item {
        case .feed(let row): row.entry.kind == .breast ? NBColor.leftInk : row.entry.ink
        case .pump: NBColor.pumpInk
        }
    }
}

#Preview("Idle") {
    let container = try! PersistenceController.makeContainer(.inMemory)
    HistoryPreviewData.insert(into: container.mainContext)
    return NavigationStack { DashboardView() }
        .modelContainer(container)
        .environment(FeedingSessionUIModel(controller: PreviewSessionController.idleFixture()))
        .environment(BottleLogUIModel.preview())
        .environment(PumpLogUIModel.preview())
}

#Preview("Empty") {
    NavigationStack { DashboardView() }
        .modelContainer(try! PersistenceController.makeContainer(.inMemory))
        .environment(FeedingSessionUIModel(controller: PreviewSessionController.idleFixture()))
}

#Preview("Feeding") {
    NavigationStack { DashboardView() }
        .modelContainer(try! PersistenceController.makeContainer(.inMemory))
        .environment(FeedingSessionUIModel(controller: PreviewSessionController.activeFixture()))
}
