import Charts
import NewbeeKit
import NewbeeShared
import SwiftData
import SwiftUI
import UIKit

/// Feeding trends (docs/UX_SPEC.md §3.8): feeds per day, intervals, breast side balance, bottle
/// volume and when in the day feeds happen, each with a one-line plain summary that compares with the
/// previous period. Everything follows the range picker.
struct InsightsView: View {
    @State private var range: InsightsRange = .week

    var body: some View {
        // The picker sits in a plain stack rather than a top safe-area inset: an inset over the
        // scroll view covered the large navigation title.
        VStack(spacing: 0) {
            Picker("Range", selection: $range) {
                ForEach(InsightsRange.allCases) { range in
                    Text(range.title).tag(range)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, NBSpacing.l)
            .padding(.vertical, NBSpacing.s)

            // The query depends on the range, so it lives in a child view rebuilt per range. The
            // scroll view stays outside it, so switching ranges keeps the scroll position.
            ScrollView {
                InsightsContent(range: range)
                    .id(range)
            }
        }
        .background(NBColor.canvas)
        .navigationTitle("Insights")
    }
}

extension InsightsRange {
    /// Picker label: "24 h", "7 d", "14 d", "30 d".
    var title: String {
        switch self {
        case .day: String(localized: "24 h")
        case .week: String(localized: "7 d")
        case .twoWeeks: String(localized: "14 d")
        case .month: String(localized: "30 d")
        }
    }

    /// "the previous 7 days", for summaries.
    var previousPeriod: String {
        switch self {
        case .day: String(localized: "the 24 h before")
        case .week: String(localized: "the previous 7 days")
        case .twoWeeks: String(localized: "the previous 14 days")
        case .month: String(localized: "the previous 30 days")
        }
    }
}

private struct InsightsContent: View {
    let range: InsightsRange

    @Query private var sessions: [FeedingSession]
    @Query private var pumpSessions: [FeedingSession]
    /// The first feed and pumping session ever logged, so averages skip days before tracking.
    @Query(FeedingSession.firstCompleted(pumps: false)) private var firstFeed: [FeedingSession]
    @Query(FeedingSession.firstCompleted(pumps: true)) private var firstPump: [FeedingSession]
    @Environment(BottleLogUIModel.self) private var bottleModel: BottleLogUIModel?
    @Environment(PumpLogUIModel.self) private var pumpModel: PumpLogUIModel?

    init(range: InsightsRange) {
        self.range = range
        let now = Date.now
        let earliest = range.earliestNeeded(endingAt: now)
        // Up to an hour ahead so a feed logged after the view appeared still shows.
        _sessions = Query(FeedingSession.completedFeeds(from: earliest, to: now.addingTimeInterval(3_600)))
        _pumpSessions = Query(FeedingSession.completedPumps(from: earliest, to: now.addingTimeInterval(3_600)))
    }

    var body: some View {
        let entries = sessions.compactMap(\.feedEntry)
        let pumps = pumpSessions.compactMap(\.pumpEntry)
        TimelineView(.everyMinute) { context in
            // The tick's date is the start of the minute; use the real time so a feed logged
            // since then isn't treated as being in the future and left out.
            let now = max(context.date, .now)
            let report = InsightsReport(entries: entries, range: range, now: now, trackingStart: firstFeed.first?.startedAt)
            let pumping = PumpInsights(pumps: pumps, range: range, now: now, trackingStart: firstPump.first?.startedAt)
            let unit = bottleModel?.unit ?? .milliliters
            VStack(alignment: .leading, spacing: NBSpacing.l) {
                if entries.isEmpty && pumps.isEmpty {
                    ContentUnavailableView(
                        "Insights appear after a couple of days of tracking",
                        systemImage: "chart.bar",
                        description: Text("Log feeds with the timer or a bottle and your patterns show up here.")
                    )
                    .padding(.top, NBSpacing.xl)
                } else {
                    if !report.isEmpty {
                        FeedsCard(report: report)
                    }
                    if !report.intervals.isEmpty {
                        IntervalsCard(report: report)
                    }
                    if report.breast.sessionCount > 0 {
                        BreastCard(report: report)
                    }
                    if report.bottle.count > 0 {
                        BottleCard(report: report, unit: unit)
                    }
                    if pumping.sessionCount > 0 {
                        PumpingCard(pumping: pumping, bottledBreastMilkML: report.bottle.breastMilkML, unit: pumpModel?.unit ?? unit)
                    }
                    if range != .day, !report.isEmpty {
                        FeedRhythmCard(report: report)
                    }
                    if report.isSparse {
                        SparseNote()
                    }
                    InsightsFooter(includesEstimated: report.includesEstimated)
                }
            }
            .padding(NBSpacing.l)
        }
    }
}

// MARK: - Cards

/// Title, a one-line summary, then the chart.
private struct InsightCard<Content: View>: View {
    let title: LocalizedStringKey
    let summary: String
    @ViewBuilder var content: Content

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: NBSpacing.m) {
                VStack(alignment: .leading, spacing: NBSpacing.xs) {
                    Text(title)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Text(summary)
                        .font(.subheadline)
                        .foregroundStyle(NBColor.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                content
            }
        }
    }
}

/// The disclaimer, once under all the cards rather than on each.
private struct InsightsFooter: View {
    let includesEstimated: Bool

    var body: some View {
        let base = String(localized: "Based on your recorded feeds. Not medical advice.")
        Text(includesEstimated ? base + " " + String(localized: "Includes estimated entries.") : base)
            .font(.caption)
            .foregroundStyle(NBColor.secondaryText)
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
            .padding(.top, NBSpacing.s)
    }
}

private struct SparseNote: View {
    var body: some View {
        Label("Insights get more useful after a couple of days of tracking. Here's what there is so far.", systemImage: "sparkles")
            .font(.footnote)
            .foregroundStyle(NBColor.secondaryText)
            .padding(NBSpacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NBColor.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: NBRadius.control, style: .continuous))
    }
}

/// 1. Feeds per day (or per hour for 24 h), stacked breast/bottle, with an average line. Each
/// bar shows its total, and each part its own count when there's room (`BarLabels`).
private struct FeedsCard: View {
    let report: InsightsReport

    /// The bar held under the finger.
    @State private var selected: Date?

    var body: some View {
        let unit: Calendar.Component = report.range == .day ? .hour : .day
        // Per tracked day, matching the summary above the chart.
        let average = report.feedsPerDay.current
        let density = BarLabels.density(barCount: report.buckets.count)
        let tallest = Double(report.buckets.map(\.feedCount).max() ?? 0)
        InsightCard(title: report.range == .day ? "Feeds by hour" : "Feeds per day", summary: summary) {
            Chart {
                ForEach(report.buckets) { bucket in
                    bars(bucket, unit: unit, density: density, tallest: tallest)
                }
                if report.range != .day {
                    RuleMark(y: .value("Average", average))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .foregroundStyle(NBColor.secondaryText)
                }
            }
            .chartForegroundStyleScale([String(localized: "Breast"): NBColor.chartBreast, String(localized: "Bottle"): NBColor.bottleBreastMilk])
            .chartYScale(domain: 0...BarLabels.axisTop(tallest: tallest))
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) }
            .softPlot()
            .dateAxis(starts: report.buckets.map(\.start), range: report.range, selection: $selected, readout: readout)
            .frame(height: 180)
            .accessibilityLabel(summary)
        }
    }

    @ChartContentBuilder
    private func bars(_ bucket: InsightsBucket, unit: Calendar.Component, density: BarLabels.Density, tallest: Double) -> some ChartContent {
        let segments = [Double(bucket.breastCount), Double(bucket.bottleCount)]
        let opacity = BarReadout.opacity(bucket.start, selected: selected)
        BarMark(x: .value("Time", bucket.start, unit: unit), y: .value("Feeds", bucket.breastCount))
            .foregroundStyle(by: .value("Kind", String(localized: "Breast")))
            .cornerRadius(BarReadout.cornerRadius)
            .opacity(opacity)
            .annotation(position: .overlay) {
                if BarLabels.showsSegmentLabel(segments[0], in: segments, tallest: tallest, density: density) {
                    SegmentValueLabel(text: "\(bucket.breastCount)", density: density, color: .white)
                }
            }
        BarMark(x: .value("Time", bucket.start, unit: unit), y: .value("Feeds", bucket.bottleCount))
            .foregroundStyle(by: .value("Kind", String(localized: "Bottle")))
            .cornerRadius(BarReadout.cornerRadius)
            .opacity(opacity)
            .annotation(position: .overlay) {
                if BarLabels.showsSegmentLabel(segments[1], in: segments, tallest: tallest, density: density) {
                    SegmentValueLabel(text: "\(bucket.bottleCount)", density: density, color: NBColor.onSide)
                }
            }
        if bucket.feedCount > 0 {
            BarTotalMark(x: .value("Time", bucket.start, unit: unit), y: .value("Feeds", bucket.feedCount), text: "\(bucket.feedCount)", density: density)
                .opacity(opacity)
        }
    }

    /// "Tue, Dec 9 · 9 feeds · 6 breast, 3 bottle".
    private func readout(_ start: Date) -> String {
        let when = BarReadout.when(start, range: report.range)
        guard let bucket = report.buckets.first(where: { $0.start == start }), bucket.feedCount > 0 else {
            return String(localized: "\(when) · no feeds")
        }
        let feeds = BarReadout.feeds(bucket.feedCount)
        guard bucket.breastCount > 0, bucket.bottleCount > 0 else { return "\(when) · \(feeds)" }
        return String(localized: "\(when) · \(feeds) · \(bucket.breastCount) breast, \(bucket.bottleCount) bottle")
    }

    private var summary: String {
        let feeds = report.feedsPerDay
        if report.range == .day {
            let count = report.entries.count
            guard report.hasPreviousPeriod else {
                return String(localized: "\(count) feeds in the last 24 h.")
            }
            let previous = Int(feeds.previous.rounded())
            return String(localized: "\(count) feeds in the last 24 h (\(previous) in the 24 h before).")
        }
        let average = feeds.current.formatted(.number.precision(.fractionLength(1)))
        guard report.hasPreviousPeriod, feeds.previous > 0 else {
            return String(localized: "Average \(average) feeds a day.")
        }
        let previous = feeds.previous.formatted(.number.precision(.fractionLength(1)))
        return String(localized: "Average \(average) feeds a day, \(Self.trend(feeds)) \(previous) in \(report.range.previousPeriod).")
    }

    /// "up from" / "down from" / "about the same as".
    static func trend(_ comparison: Comparison) -> String {
        switch comparison.direction {
        case .up: String(localized: "up from")
        case .down: String(localized: "down from")
        case .same: String(localized: "about the same as")
        }
    }
}

/// 2. Intervals: average / shortest / longest, and the average gap through the day as a curve.
private struct IntervalsCard: View {
    let report: InsightsReport

    var body: some View {
        InsightCard(title: "Time between feeds", summary: summary) {
            HStack(alignment: .top, spacing: NBSpacing.l) {
                MiniStat(value: report.averageInterval.map(DurationText.short) ?? "–", label: String(localized: "average"))
                MiniStat(value: report.shortestInterval.map(DurationText.short) ?? "–", label: String(localized: "shortest"))
                MiniStat(value: report.longestInterval.map(DurationText.short) ?? "–", label: String(localized: "longest"))
            }
            let rhythm = report.intervalRhythm()
            RhythmChart(
                values: rhythm.map { $0.map { $0 / 3_600 } },
                highlight: Self.longestStretch(rhythm),
                tag: "Longest gaps",
                summary: summary,
                zeroBased: false
            ) { hour in
                guard let gap = rhythm[hour] else { return String(localized: "\(RhythmChart.hourSpan(hour)) · no feeds") }
                return String(localized: "\(RhythmChart.hourSpan(hour)) · about \(DurationText.short(gap)) apart")
            }
            Text("The higher the curve, the longer the gap before feeds that started then. Press and hold to see each hour.")
                .font(.caption)
                .foregroundStyle(NBColor.secondaryText)
        }
    }

    /// The three hours around the longest average gap, for the "Longest gaps" tag.
    static func longestStretch(_ rhythm: [TimeInterval?]) -> BusiestStretch? {
        let peak = rhythm.indices.compactMap { hour in rhythm[hour].map { (hour, $0) } }.max { $0.1 < $1.1 }
        return peak.map { BusiestStretch(startHour: ($0.0 + 23) % 24, feedCount: 0) }
    }

    /// "Feeds started about 2 h 40 min apart on average, with the longest gaps around 2 AM."
    private var summary: String {
        guard let average = report.averageInterval else { return "" }
        let apart = DurationText.short(average)
        guard let longest = Self.longestStretch(report.intervalRhythm()) else {
            return String(localized: "Feeds started about \(apart) apart on average.")
        }
        let around = IntervalsCard.hourLabel((longest.startHour + 1) % 24)
        return String(localized: "Feeds started about \(apart) apart on average, with the longest gaps around \(around).")
    }

    /// "12 AM", "6 AM", "12 PM" (or "00", "06" in 24-hour locales).
    static func hourLabel(_ hour: Int, calendar: Calendar = .current) -> String {
        let date = calendar.date(bySettingHour: hour % 24, minute: 0, second: 0, of: .now) ?? .now
        return date.formatted(.dateTime.hour())
    }
}

/// 3. Breastfeeding: average session, average per side, and the L/R split.
private struct BreastCard: View {
    let report: InsightsReport

    /// The side held under the finger on the ring.
    @State private var heldSide: Side?

    var body: some View {
        let breast = report.breast
        InsightCard(title: "Breastfeeding", summary: summary) {
            HStack(alignment: .center, spacing: NBSpacing.l) {
                Chart {
                    sector(.left, breast.totalLeft)
                    sector(.right, breast.totalRight)
                }
                .chartBackground { _ in ringCenter(breast) }
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        if let plotFrame = proxy.plotFrame {
                            let plot = geometry[plotFrame]
                            ScrubArea(plot: plot) { location in
                                heldSide = location.flatMap { Self.side(at: $0, in: plot.size, leftShare: breast.leftShare) }
                            }
                        }
                    }
                }
                .frame(width: 110, height: 110)
                .sensoryFeedback(.selection, trigger: heldSide)
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: NBSpacing.s) {
                    MiniStat(value: breast.averageSession.map(DurationText.short) ?? "–", label: String(localized: "average feed"))
                    HStack(spacing: NBSpacing.l) {
                        sideStat(.left, breast.averageLeft)
                        sideStat(.right, breast.averageRight)
                    }
                    Text("Started on L \(breast.startedLeft)× · R \(breast.startedRight)×")
                        .font(.caption)
                        .foregroundStyle(NBColor.secondaryText)
                }
            }
            Text("Press and hold the ring to see each side's total time.")
                .font(.caption)
                .foregroundStyle(NBColor.secondaryText)
        }
    }

    /// One side of the ring; the held side grows and the other fades back.
    private func sector(_ side: Side, _ time: TimeInterval) -> some ChartContent {
        SectorMark(
            angle: .value("Time", time),
            innerRadius: .ratio(0.62),
            outerRadius: .ratio(heldSide == side ? 1 : 0.9),
            angularInset: 1.5
        )
        .cornerRadius(3)
        .foregroundStyle(side == .left ? NBColor.left : NBColor.right)
        .opacity(heldSide == nil || heldSide == side ? 1 : 0.35)
    }

    /// L/R shares, or the held side's total time.
    @ViewBuilder
    private func ringCenter(_ breast: BreastInsights) -> some View {
        if let heldSide {
            VStack(spacing: 0) {
                Text(heldSide.title)
                    .font(.caption2)
                    .foregroundStyle(NBColor.secondaryText)
                Text(DurationText.short(heldSide == .left ? breast.totalLeft : breast.totalRight))
                    .font(.caption.weight(.semibold).monospacedDigit())
            }
        } else if let share = breast.leftShare {
            VStack(spacing: 0) {
                Text("L \(Int((share * 100).rounded()))%")
                Text("R \(100 - Int((share * 100).rounded()))%")
            }
            .font(.caption.weight(.semibold).monospacedDigit())
        }
    }

    /// The side under `point` on the ring: the ring starts at 12 o'clock and runs clockwise, Left
    /// first. `nil` with no breastfeeding time.
    static func side(at point: CGPoint, in size: CGSize, leftShare: Double?) -> Side? {
        guard let leftShare else { return nil }
        let dx = point.x - size.width / 2
        let dy = point.y - size.height / 2
        // Clockwise from 12 o'clock, 0..<1.
        var turn = atan2(dx, -dy) / (2 * .pi)
        if turn < 0 { turn += 1 }
        return turn < leftShare ? .left : .right
    }

    private func sideStat(_ side: Side, _ value: TimeInterval?) -> some View {
        HStack(spacing: NBSpacing.xs) {
            SideBadge(side: side, style: .soft)
            MiniStat(value: value.map(DurationText.short) ?? "–", label: String(localized: "avg"))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(side.title), average \(value.map(DurationText.spoken) ?? "none")")
    }

    private var summary: String {
        let breast = report.breast
        let count = breast.sessionCount
        switch breast.favouredSide {
        case .left?:
            return String(localized: "\(count) breastfeeds. Left has had more time lately, so starting on the right may help balance.")
        case .right?:
            return String(localized: "\(count) breastfeeds. Right has had more time lately, so starting on the left may help balance.")
        case nil:
            return String(localized: "\(count) breastfeeds, with time well balanced between sides.")
        }
    }
}

/// 4. Bottle: volume per day split by contents, and the average bottle.
private struct BottleCard: View {
    let report: InsightsReport
    let unit: VolumeUnit

    /// The bar held under the finger.
    @State private var selected: Date?

    var body: some View {
        let timeUnit: Calendar.Component = report.range == .day ? .hour : .day
        let bottle = report.bottle
        let density = BarLabels.density(barCount: report.buckets.count)
        let tallest = unit.fromMilliliters(report.buckets.map(\.bottleML).max() ?? 0)
        InsightCard(title: "Bottles", summary: summary) {
            HStack(alignment: .top, spacing: NBSpacing.l) {
                MiniStat(value: FeedText.volume(ml: bottle.totalML, unit: unit), label: String(localized: "total"))
                MiniStat(value: bottle.averageML.map { FeedText.volume(ml: $0, unit: unit) } ?? "–", label: String(localized: "average bottle"))
                MiniStat(value: "\(bottle.count)", label: bottle.count == 1 ? String(localized: "bottle") : String(localized: "bottles"))
            }
            Chart {
                ForEach(report.buckets) { bucket in
                    bars(bucket, timeUnit: timeUnit, density: density, tallest: tallest)
                }
            }
            .chartForegroundStyleScale([
                String(localized: "Breast milk"): NBColor.bottleBreastMilk,
                String(localized: "Formula"): NBColor.bottleFormula,
                String(localized: "Other"): Color.gray.opacity(0.6),
            ])
            .chartYScale(domain: 0...BarLabels.axisTop(tallest: tallest))
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) }
            .softPlot()
            .dateAxis(starts: report.buckets.map(\.start), range: report.range, selection: $selected, readout: readout)
            .frame(height: 160)
            .accessibilityLabel(summary)
        }
    }

    /// Breast milk, formula and other stacked, each labeled when there's room, and the total on top.
    @ChartContentBuilder
    private func bars(_ bucket: InsightsBucket, timeUnit: Calendar.Component, density: BarLabels.Density, tallest: Double) -> some ChartContent {
        let parts = [bucket.breastMilkML, bucket.formulaML, bucket.otherML].map(unit.fromMilliliters)
        let opacity = BarReadout.opacity(bucket.start, selected: selected)
        BarMark(x: .value("Time", bucket.start, unit: timeUnit), y: .value(unit.symbol, parts[0]))
            .foregroundStyle(by: .value("Contents", String(localized: "Breast milk")))
            .cornerRadius(BarReadout.cornerRadius)
            .opacity(opacity)
            .annotation(position: .overlay) { segmentLabel(parts[0], parts: parts, density: density, tallest: tallest) }
        BarMark(x: .value("Time", bucket.start, unit: timeUnit), y: .value(unit.symbol, parts[1]))
            .foregroundStyle(by: .value("Contents", String(localized: "Formula")))
            .cornerRadius(BarReadout.cornerRadius)
            .opacity(opacity)
            .annotation(position: .overlay) { segmentLabel(parts[1], parts: parts, density: density, tallest: tallest) }
        BarMark(x: .value("Time", bucket.start, unit: timeUnit), y: .value(unit.symbol, parts[2]))
            .foregroundStyle(by: .value("Contents", String(localized: "Other")))
            .cornerRadius(BarReadout.cornerRadius)
            .opacity(opacity)
            .annotation(position: .overlay) { segmentLabel(parts[2], parts: parts, density: density, tallest: tallest) }
        if bucket.bottleML > 0 {
            BarTotalMark(
                x: .value("Time", bucket.start, unit: timeUnit),
                y: .value(unit.symbol, unit.fromMilliliters(bucket.bottleML)),
                text: Self.amount(unit.fromMilliliters(bucket.bottleML), unit: unit),
                density: density
            )
            .opacity(opacity)
        }
    }

    /// "Tue, Dec 9 · 480 ml in 4 bottles".
    private func readout(_ start: Date) -> String {
        let when = BarReadout.when(start, range: report.range)
        guard let bucket = report.buckets.first(where: { $0.start == start }), bucket.bottleCount > 0 else {
            return String(localized: "\(when) · no bottles")
        }
        let volume = FeedText.volume(ml: bucket.bottleML, unit: unit)
        return String(localized: "\(when) · \(volume) in \(BarReadout.bottles(bucket.bottleCount))")
    }

    @ViewBuilder
    private func segmentLabel(_ value: Double, parts: [Double], density: BarLabels.Density, tallest: Double) -> some View {
        if BarLabels.showsSegmentLabel(value, in: parts, tallest: tallest, density: density) {
            SegmentValueLabel(text: Self.amount(value, unit: unit), density: density, color: NBColor.onSide)
        }
    }

    /// The number alone, in `unit` (the axis and stats above carry the unit): "120", "3.5".
    static func amount(_ value: Double, unit: VolumeUnit) -> String {
        value.formatted(.number.precision(.fractionLength(0...(unit == .milliliters ? 0 : 1))))
    }

    private var summary: String {
        let bottle = report.bottle
        let perDay = bottle.totalML / report.trackedDays
        if report.range == .day {
            return String(localized: "\(FeedText.volume(ml: bottle.totalML, unit: unit)) from bottles in the last 24 h.")
        }
        return String(localized: "About \(FeedText.volume(ml: perDay, unit: unit)) a day from bottles.")
    }
}

/// 4b. Pumping: output per day (or hour) with Left and Right stacked and total-only entries as
/// their own part, the headline numbers, and how much breast milk went out in bottles.
private struct PumpingCard: View {
    let pumping: PumpInsights
    /// Breast milk given by bottle in the same range, for the pumped-vs-bottled line.
    let bottledBreastMilkML: Double
    let unit: VolumeUnit

    /// The bar held under the finger.
    @State private var selected: Date?

    var body: some View {
        let timeUnit: Calendar.Component = pumping.range == .day ? .hour : .day
        let density = BarLabels.density(barCount: pumping.buckets.count)
        let tallest = unit.fromMilliliters(pumping.buckets.map(\.totalML).max() ?? 0)
        InsightCard(title: "Pumping", summary: summary) {
            HStack(alignment: .top, spacing: NBSpacing.l) {
                MiniStat(value: FeedText.volume(ml: pumping.totalML, unit: unit), label: String(localized: "total"))
                if pumping.range != .day {
                    MiniStat(value: FeedText.volume(ml: pumping.perDay.current, unit: unit), label: String(localized: "a day"))
                }
                MiniStat(value: pumping.averageSessionML.map { FeedText.volume(ml: $0, unit: unit) } ?? "–", label: String(localized: "a session"))
                MiniStat(value: "\(pumping.sessionCount)", label: pumping.sessionCount == 1 ? String(localized: "session") : String(localized: "sessions"))
            }
            Chart {
                ForEach(pumping.buckets) { bucket in
                    bars(bucket, timeUnit: timeUnit, density: density, tallest: tallest)
                }
            }
            .chartForegroundStyleScale(domain: legend.map { $0.name }, range: legend.map { $0.color })
            .chartYScale(domain: 0...BarLabels.axisTop(tallest: tallest))
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) }
            .softPlot()
            .dateAxis(starts: pumping.buckets.map(\.start), range: pumping.range, selection: $selected, readout: readout)
            .frame(height: 160)
            .accessibilityLabel(summary)
            if let bottled {
                Label(bottled, systemImage: "drop.fill")
                    .font(.caption)
                    .foregroundStyle(NBColor.secondaryText)
            }
        }
    }

    /// Left and Right when any entry has sides, plus Total when any is total-only.
    private var legend: [(name: String, color: Color)] {
        var parts: [(name: String, color: Color)] = []
        if pumping.hasSided {
            parts.append((String(localized: "Left"), NBColor.left))
            parts.append((String(localized: "Right"), NBColor.right))
        }
        if pumping.hasTotalOnly {
            parts.append((String(localized: "Total"), NBColor.pump))
        }
        return parts
    }

    @ChartContentBuilder
    private func bars(_ bucket: PumpBucket, timeUnit: Calendar.Component, density: BarLabels.Density, tallest: Double) -> some ChartContent {
        let parts = [bucket.leftML, bucket.rightML, bucket.totalOnlyML].map(unit.fromMilliliters)
        let opacity = BarReadout.opacity(bucket.start, selected: selected)
        if pumping.hasSided {
            BarMark(x: .value("Time", bucket.start, unit: timeUnit), y: .value(unit.symbol, parts[0]))
                .foregroundStyle(by: .value("Side", String(localized: "Left")))
                .cornerRadius(BarReadout.cornerRadius)
                .opacity(opacity)
                .annotation(position: .overlay) { segmentLabel(parts[0], parts: parts, density: density, tallest: tallest) }
            BarMark(x: .value("Time", bucket.start, unit: timeUnit), y: .value(unit.symbol, parts[1]))
                .foregroundStyle(by: .value("Side", String(localized: "Right")))
                .cornerRadius(BarReadout.cornerRadius)
                .opacity(opacity)
                .annotation(position: .overlay) { segmentLabel(parts[1], parts: parts, density: density, tallest: tallest) }
        }
        if pumping.hasTotalOnly {
            BarMark(x: .value("Time", bucket.start, unit: timeUnit), y: .value(unit.symbol, parts[2]))
                .foregroundStyle(by: .value("Side", String(localized: "Total")))
                .cornerRadius(BarReadout.cornerRadius)
                .opacity(opacity)
                .annotation(position: .overlay) { segmentLabel(parts[2], parts: parts, density: density, tallest: tallest) }
        }
        if bucket.totalML > 0 {
            BarTotalMark(
                x: .value("Time", bucket.start, unit: timeUnit),
                y: .value(unit.symbol, unit.fromMilliliters(bucket.totalML)),
                text: BottleCard.amount(unit.fromMilliliters(bucket.totalML), unit: unit),
                density: density
            )
            .opacity(opacity)
        }
    }

    /// "Tue, Dec 9 · 600 ml · L 300, R 280".
    private func readout(_ start: Date) -> String {
        let when = BarReadout.when(start, range: pumping.range)
        guard let bucket = pumping.buckets.first(where: { $0.start == start }), bucket.totalML > 0 else {
            return String(localized: "\(when) · no pumping")
        }
        let total = FeedText.volume(ml: bucket.totalML, unit: unit)
        guard bucket.leftML + bucket.rightML > 0 else { return "\(when) · \(total)" }
        let left = BottleCard.amount(unit.fromMilliliters(bucket.leftML), unit: unit)
        let right = BottleCard.amount(unit.fromMilliliters(bucket.rightML), unit: unit)
        return String(localized: "\(when) · \(total) · L \(left), R \(right)")
    }

    @ViewBuilder
    private func segmentLabel(_ value: Double, parts: [Double], density: BarLabels.Density, tallest: Double) -> some View {
        if BarLabels.showsSegmentLabel(value, in: parts, tallest: tallest, density: density) {
            SegmentValueLabel(text: BottleCard.amount(value, unit: unit), density: density, color: NBColor.onSide)
        }
    }

    private var summary: String {
        let perDay = pumping.perDay
        if pumping.range == .day {
            let total = FeedText.volume(ml: perDay.current, unit: unit)
            guard pumping.hasPreviousPeriod else {
                return String(localized: "\(total) pumped in the last 24 h.")
            }
            return String(localized: "\(total) pumped in the last 24 h (\(FeedText.volume(ml: perDay.previous, unit: unit)) in the 24 h before).")
        }
        let average = FeedText.volume(ml: perDay.current, unit: unit)
        guard pumping.hasPreviousPeriod, perDay.previous > 0 else {
            return String(localized: "About \(average) a day.")
        }
        let previous = FeedText.volume(ml: perDay.previous, unit: unit)
        return String(localized: "About \(average) a day, \(FeedsCard.trend(perDay)) \(previous) in \(pumping.range.previousPeriod).")
    }

    /// "Pumped 20 oz. 14 oz of breast milk went out in bottles." Only when some did.
    private var bottled: String? {
        guard bottledBreastMilkML > 0 else { return nil }
        let pumped = FeedText.volume(ml: pumping.totalML, unit: unit)
        let given = FeedText.volume(ml: bottledBreastMilkML, unit: unit)
        return String(localized: "Pumped \(pumped). \(given) of breast milk went out in bottles.")
    }
}

/// 5. When feeds happen: a smooth curve of feeds across the hours of the day, with the busiest
/// three hours tagged. Press and hold to read each hour's share of feeds.
private struct FeedRhythmCard: View {
    let report: InsightsReport

    var body: some View {
        InsightCard(title: "When feeds happen", summary: summary) {
            RhythmChart(
                values: report.feedRhythm.map { Optional($0) },
                highlight: report.busiestStretch,
                tag: "Busiest",
                summary: summary
            ) { hour in
                let share = Self.share(report.feedsByHour[hour], of: report.entries.count)
                return String(localized: "\(RhythmChart.hourSpan(hour)) · \(share) of feeds")
            }
            Text("The higher the curve, the more often baby feeds at that time of day. Press and hold to see each hour.")
                .font(.caption)
                .foregroundStyle(NBColor.secondaryText)
        }
    }

    /// "Busiest stretch: 8 PM to 11 PM, with 34% of feeds."
    private var summary: String {
        guard let stretch = report.busiestStretch else { return "" }
        let from = IntervalsCard.hourLabel(stretch.startHour)
        let to = IntervalsCard.hourLabel(stretch.endHour)
        let share = Self.share(stretch.feedCount, of: report.entries.count)
        return String(localized: "Busiest stretch: \(from) to \(to), with \(share) of feeds.")
    }

    /// "34%": `count` out of `total`, whole percent.
    static func share(_ count: Int, of total: Int) -> String {
        (Double(count) / Double(max(total, 1))).formatted(.percent.precision(.fractionLength(0)))
    }
}

/// A smooth curve across the 24 hours of the day over a night–day sky band, with a three-hour
/// stretch shaded and tagged. Press and hold to scrub: a line and a dot follow the finger and a
/// pill below the chart reads out the hour under it (`readout`).
private struct RhythmChart: View {
    /// One value per clock hour; `nil` hours are left out of the curve.
    let values: [Double?]
    let highlight: BusiestStretch?
    let tag: LocalizedStringKey
    /// VoiceOver reads this for the whole chart.
    let summary: String
    /// The curve's floor at 0 (shares of feeds). `false` starts it a little below the lowest
    /// value, so differences in gap length stay visible instead of flattening near the top.
    var zeroBased = true
    let readout: (Int) -> String

    /// The hour under the finger while scrubbing (0–24, fractional).
    @State private var scrubX: Double?

    var body: some View {
        let points = Self.curvePoints(values)
        let tallest = max(points.map(\.value).max() ?? 0, 0.1)
        let lowest = points.map(\.value).min() ?? 0
        let floor = zeroBased ? 0 : max(0, lowest - max(tallest - lowest, tallest * 0.1) * 0.8)
        // Room above the curve for the tag.
        let top = tallest + (tallest - floor) * 0.35
        let scrubHour = scrubX.map { min(23, max(0, Int($0))) }
        Chart {
            highlightBand(floor: floor, top: top)
            curve(points, floor: floor)
            tagOrScrub(tagY: tallest + (tallest - floor) * 0.2, points: points)
        }
        .chartXScale(domain: 0...24)
        .chartYScale(domain: floor...top)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: [0.0, 6, 12, 18, 24]) { value in
                AxisValueLabel {
                    if let hour = value.as(Double.self) { Text(IntervalsCard.hourLabel(Int(hour))) }
                }
            }
        }
        .chartPlotStyle { plot in
            plot
                .background(Self.sky)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let plotFrame = proxy.plotFrame {
                    let plot = geometry[plotFrame]
                    skyIcons(proxy: proxy, plot: plot)
                    ScrubArea(plot: plot) { location in
                        scrubX = location.flatMap { proxy.value(atX: $0.x, as: Double.self) }.map { min(24, max(0, $0)) }
                    }
                    if let scrubX, let scrubHour, let x = proxy.position(forX: scrubX) {
                        ScrubPill(text: readout(scrubHour), x: x, plot: plot)
                    }
                }
            }
        }
        .frame(height: 160)
        .sensoryFeedback(.selection, trigger: scrubHour)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
    }

    // Split out of `body` to keep the chart quick to type-check.

    @ChartContentBuilder
    private func highlightBand(floor: Double, top: Double) -> some ChartContent {
        if let highlight {
            ForEach(Self.spans(of: highlight), id: \.lowerBound) { span in
                RectangleMark(
                    xStart: .value("Highlight starts", span.lowerBound),
                    xEnd: .value("Highlight ends", span.upperBound),
                    yStart: .value("Bottom", floor),
                    yEnd: .value("Top", top)
                )
                .foregroundStyle(Self.highlightShade)
            }
        }
    }

    @ChartContentBuilder
    private func curve(_ points: [CurvePoint], floor: Double) -> some ChartContent {
        ForEach(points) { point in
            AreaMark(x: .value("Hour", point.hour), yStart: .value("Floor", floor), yEnd: .value("Value", point.value))
                .interpolationMethod(.monotone)
                .foregroundStyle(Self.areaFill)
            LineMark(x: .value("Hour", point.hour), y: .value("Value", point.value))
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .foregroundStyle(NBColor.accent)
        }
    }

    /// The tag, or while scrubbing the line and a dot on the curve instead.
    @ChartContentBuilder
    private func tagOrScrub(tagY: Double, points: [CurvePoint]) -> some ChartContent {
        if let scrubX {
            RuleMark(x: .value("Selected", scrubX))
                .lineStyle(StrokeStyle(lineWidth: 1.5))
                .foregroundStyle(Color.primary.opacity(0.6))
            PointMark(x: .value("Selected", scrubX), y: .value("Value", Self.value(at: scrubX, in: points)))
                .symbolSize(70)
                .foregroundStyle(NBColor.accent)
        } else if let highlight {
            PointMark(x: .value("Tag", Self.tagCenter(highlight)), y: .value("Tag", tagY))
                .symbolSize(0)
                .foregroundStyle(.clear)
                // A fixed y scale and no vertical overflow handling: see `BarTotalMark`.
                .annotation(position: .overlay, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                    ChartTag(text: tag)
                }
        }
    }

    private static var areaFill: LinearGradient {
        LinearGradient(colors: [NBColor.accent.opacity(0.5), NBColor.accent.opacity(0.04)], startPoint: .top, endPoint: .bottom)
    }

    /// Moon in the early hours and sun at midday, drawn over the sky band, each moved aside when
    /// the tag would cover it.
    @ViewBuilder
    private func skyIcons(proxy: ChartProxy, plot: CGRect) -> some View {
        if let moon = proxy.position(forX: iconHour(1.5, else: 22.5)) {
            Image(systemName: "moon.stars.fill")
                .font(.caption)
                .foregroundStyle(Self.moonColor)
                .position(x: plot.minX + moon, y: plot.minY + 14)
        }
        if let sun = proxy.position(forX: iconHour(12, else: 15)) {
            Image(systemName: "sun.max.fill")
                .font(.caption)
                .foregroundStyle(Self.sunColor)
                .position(x: plot.minX + sun, y: plot.minY + 14)
        }
    }

    /// `hour`, or `other` when the tag sits within 3 hours of it.
    private func iconHour(_ hour: Double, else other: Double) -> Double {
        guard let highlight, abs(Self.tagCenter(highlight) - hour) < 3 else { return hour }
        return other
    }

    struct CurvePoint: Identifiable {
        var hour: Double
        var value: Double
        var id: Double { hour }
    }

    /// Hourly values sit mid-hour (9 PM's at 21.5), with matching ends at 0 and 24 so the curve
    /// meets itself across midnight.
    static func curvePoints(_ values: [Double?]) -> [CurvePoint] {
        guard values.count == 24 else { return [] }
        let hours = values.enumerated().compactMap { hour, value in value.map { CurvePoint(hour: Double(hour) + 0.5, value: $0) } }
        let ends = [values[23], values[0]].compactMap { $0 }
        guard !ends.isEmpty else { return hours }
        let midnight = ends.reduce(0, +) / Double(ends.count)
        return [CurvePoint(hour: 0, value: midnight)] + hours + [CurvePoint(hour: 24, value: midnight)]
    }

    /// The curve's height at `x`, straight between points (close enough for the scrub dot).
    static func value(at x: Double, in points: [CurvePoint]) -> Double {
        guard let after = points.firstIndex(where: { $0.hour >= x }) else { return points.last?.value ?? 0 }
        guard after > 0 else { return points[0].value }
        let a = points[after - 1], b = points[after]
        let t = (x - a.hour) / max(b.hour - a.hour, 0.000_1)
        return a.value + (b.value - a.value) * t
    }

    /// The stretch on the 0–24 axis: two pieces when it runs past midnight.
    static func spans(of stretch: BusiestStretch) -> [ClosedRange<Double>] {
        let start = Double(stretch.startHour)
        let end = start + Double(BusiestStretch.length)
        return end <= 24 ? [start...end] : [start...24, 0...(end - 24)]
    }

    /// The middle of the stretch on the 0–24 axis. A stretch past midnight (11 PM–2 AM) has most of
    /// its hours after midnight, so its tag sits there.
    static func tagCenter(_ stretch: BusiestStretch) -> Double {
        let center = Double(stretch.startHour) + Double(BusiestStretch.length) / 2
        return center > 24 ? center - 24 : center
    }

    /// "9 PM–10 PM".
    static func hourSpan(_ hour: Int) -> String {
        "\(IntervalsCard.hourLabel(hour))–\(IntervalsCard.hourLabel((hour + 1) % 24))"
    }

    /// Night navy, dawn rose, daytime warm, dusk rose, night again, across 12 AM to 12 AM.
    private static var sky: LinearGradient {
        let night = Color(light: 0xE4E8F7, dark: 0x1A2140)
        let dawn = Color(light: 0xFBE7E3, dark: 0x33262B)
        let day = Color(light: 0xFFF4DA, dark: 0x302A1D)
        let dusk = Color(light: 0xF8E0E8, dark: 0x33212A)
        return LinearGradient(
            stops: [
                .init(color: night, location: 0),
                .init(color: night, location: 5.0 / 24),
                .init(color: dawn, location: 7.0 / 24),
                .init(color: day, location: 10.0 / 24),
                .init(color: day, location: 16.0 / 24),
                .init(color: dusk, location: 19.0 / 24),
                .init(color: night, location: 21.0 / 24),
                .init(color: night, location: 1),
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    private static let highlightShade = Color(light: 0x000000, dark: 0xFFFFFF).opacity(0.07)
    private static let moonColor = Color(light: 0x5B67B0, dark: 0xB9C6F5)
    private static let sunColor = Color(light: 0xD08A12, dark: 0xF2C14E)
}

// MARK: - Press and hold

/// A clear layer over the plot that reports the press-and-hold point (`nil` on release).
private struct ScrubArea: View {
    let plot: CGRect
    let onChange: (CGPoint?) -> Void

    var body: some View {
        Rectangle()
            .fill(.clear)
            .contentShape(Rectangle())
            .frame(width: plot.width, height: plot.height)
            .position(x: plot.midX, y: plot.midY)
            .gesture(ScrubGesture(onChange: onChange))
    }
}

/// Press and hold, then slide: reports the touch point while held (in the attached view's own
/// coordinates) and `nil` on release. UIKit's long press starts on the first touch even inside a
/// scroll view, and fails (letting the page scroll) if the finger moves before it fires.
private struct ScrubGesture: UIGestureRecognizerRepresentable {
    let onChange: (CGPoint?) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.2
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed:
            onChange(context.converter.localLocation)
        default:
            onChange(nil)
        }
    }
}

/// The readout below a chart while scrubbing, centered under `x` (in plot coordinates) but kept
/// inside the plot's width.
private struct ScrubPill: View {
    let text: String
    let x: CGFloat
    let plot: CGRect

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(.primary)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(NBColor.card, in: Capsule())
            .overlay(Capsule().strokeBorder(NBColor.accent.opacity(0.6), lineWidth: 1))
            .fixedSize()
            // Leading edge at x minus half the width, clamped to the plot.
            .alignmentGuide(.leading) { size in
                -min(max(x - size.width / 2, 0), max(plot.width - size.width, 0))
            }
            .frame(width: plot.width, alignment: .leading)
            .position(x: plot.midX, y: plot.maxY + 14)
            .allowsHitTesting(false)
    }
}

/// The pill tag over a chart's highlighted stretch ("Busiest", "Longest gaps").
private struct ChartTag: View {
    let text: LocalizedStringKey

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(NBColor.card)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(NBColor.accent, in: Capsule())
    }
}

// MARK: - Shared chart bits

/// Shared bits for the press-and-hold bar charts.
private enum BarReadout {
    static let cornerRadius: CGFloat = 3

    /// Full strength with nothing held or for the held bar; the rest fade back.
    static func opacity(_ start: Date, selected: Date?) -> Double {
        selected == nil || selected == start ? 1 : 0.3
    }

    /// "9 PM" for the 24 h range, "Tue, Dec 9" otherwise.
    static func when(_ start: Date, range: InsightsRange) -> String {
        range == .day
            ? start.formatted(.dateTime.hour())
            : start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    /// "1 feed", "9 feeds".
    static func feeds(_ count: Int) -> String {
        String(AttributedString(localized: "^[\(count) feed](inflect: true)").characters)
    }

    /// "1 bottle", "4 bottles".
    static func bottles(_ count: Int) -> String {
        String(AttributedString(localized: "^[\(count) bottle](inflect: true)").characters)
    }
}

extension View {
    /// A soft rounded backdrop behind a chart's plot, matching the "When feeds happen" sky band.
    fileprivate func softPlot() -> some View {
        chartPlotStyle { plot in
            plot.background(NBColor.secondaryText.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }
}

/// A bar's total, printed just above it. Drawn as an invisible point at the top of the stack so it
/// sits on the whole bar rather than on one of its parts.
private struct BarTotalMark<Y: Plottable>: ChartContent {
    let x: PlottableValue<Date>
    let y: PlottableValue<Y>
    let text: String
    let density: BarLabels.Density

    var body: some ChartContent {
        PointMark(x: x, y: y)
            .symbolSize(0)
            .foregroundStyle(.clear)
            // The y axis already leaves room above the tallest bar (`BarLabels.axisTop`), so
            // tell Charts not to resolve overflow itself: its automatic mode re-pads the scale,
            // which moves the label, which re-pads the scale, and the app stops responding.
            .annotation(position: .top, spacing: 2, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                BarValueLabel(text: text, density: density)
            }
    }
}

/// Font size for bar labels: smaller as bars get narrower.
private func barLabelSize(_ density: BarLabels.Density) -> CGFloat {
    switch density {
    case .roomy: 11
    case .compact: 9
    case .dense: 8
    }
}

/// A total above a bar. On dense charts, numbers of two or more characters run upward so
/// neighbors don't overlap.
private struct BarValueLabel: View {
    let text: String
    let density: BarLabels.Density

    var body: some View {
        let size = barLabelSize(density)
        let label = Text(text)
            .font(.system(size: size, weight: .semibold).monospacedDigit())
            .foregroundStyle(NBColor.secondaryText)
            .lineLimit(1)
            .fixedSize()
        if density == .dense && text.count >= 2 {
            label
                .rotationEffect(.degrees(-90))
                .frame(width: size + 2, height: CGFloat(text.count) * size * 0.62 + 2)
        } else {
            label
        }
    }
}

/// A stacked part's own value, inside it.
private struct SegmentValueLabel: View {
    let text: String
    let density: BarLabels.Density
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: density == .roomy ? 10 : 8, weight: .semibold).monospacedDigit())
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
    }
}

/// Day labels for day ranges, hour labels for 24 h, under the middle of their bars. The outer
/// labels are pulled in so the chart's edge doesn't cut them off (`DateAxisLabels`).
///
/// Swift Charts places date axis labels next to their tick rather than under it, whatever anchor
/// is passed, so labels drifted right of their bars and the last two overlapped. The axis keeps
/// its grid lines and an invisible label to reserve the space; the visible labels are drawn in an
/// overlay at the exact x of each mark.
///
/// With a `selection`, press and hold over the plot picks the bar under the finger: the date
/// labels make way for a pill with `readout` for that bar, and a haptic ticks as it changes.
private struct DateAxis: ViewModifier {
    let marks: [DateAxisLabels.Mark]
    let format: Date.FormatStyle
    let starts: [Date]
    let range: InsightsRange
    var selection: Binding<Date?>?
    var readout: ((Date) -> String)?

    init(starts: [Date], range: InsightsRange, selection: Binding<Date?>? = nil, readout: ((Date) -> String)? = nil) {
        marks = DateAxisLabels.marks(bucketStarts: starts, range: range)
        format = range == .day ? .dateTime.hour() : .dateTime.day().month(.defaultDigits)
        self.starts = starts
        self.range = range
        self.selection = selection
        self.readout = readout
    }

    /// The bar whose time span holds `date`: the last start at or before it.
    private func bucket(at date: Date) -> Date? {
        starts.last { $0 <= date } ?? starts.first
    }

    /// The middle of a bar, where Swift Charts centers it.
    private func center(of start: Date) -> Date {
        start.addingTimeInterval(range == .day ? 1_800 : 43_200)
    }

    /// Wide enough for any label; the text sits inside it by the mark's alignment.
    private static let slot: CGFloat = 80

    func body(content: Content) -> some View {
        content
            .chartXAxis {
                AxisMarks(values: marks.map(\.date)) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: format).foregroundStyle(.clear)
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    if let plotFrame = proxy.plotFrame {
                        let plot = geometry[plotFrame]
                        let selected = selection?.wrappedValue
                        ForEach(marks, id: \.date) { mark in
                            if let x = proxy.position(forX: mark.date) {
                                Text(mark.date, format: format)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .fixedSize()
                                    .frame(width: Self.slot, alignment: Self.alignment(mark.alignment))
                                    .position(x: plot.minX + x + Self.shift(mark.alignment), y: plot.maxY + 11)
                                    .opacity(selected == nil ? 1 : 0)
                            }
                        }
                        if let selection {
                            ScrubArea(plot: plot) { location in
                                selection.wrappedValue = location
                                    .flatMap { proxy.value(atX: $0.x, as: Date.self) }
                                    .flatMap(bucket(at:))
                            }
                        }
                        if let selected, let readout, let x = proxy.position(forX: center(of: selected)) {
                            ScrubPill(text: readout(selected), x: x, plot: plot)
                        }
                    }
                }
                .accessibilityHidden(true)
            }
            .sensoryFeedback(.selection, trigger: selection?.wrappedValue)
    }

    private static func alignment(_ alignment: DateAxisLabels.Alignment) -> Alignment {
        switch alignment {
        case .center: .center
        case .trailing: .trailing
        case .leading: .leading
        }
    }

    /// Moves the slot so its text starts, centers or ends at the mark.
    private static func shift(_ alignment: DateAxisLabels.Alignment) -> CGFloat {
        switch alignment {
        case .center: 0
        case .trailing: -slot / 2
        case .leading: slot / 2
        }
    }
}

extension View {
    fileprivate func dateAxis(starts: [Date], range: InsightsRange) -> some View {
        modifier(DateAxis(starts: starts, range: range))
    }

    /// Date labels plus press-and-hold on the bars (see `DateAxis`).
    fileprivate func dateAxis(starts: [Date], range: InsightsRange, selection: Binding<Date?>, readout: @escaping (Date) -> String) -> some View {
        modifier(DateAxis(starts: starts, range: range, selection: selection, readout: readout))
    }
}

#Preview("With feeds") {
    let container = try! PersistenceController.makeContainer(.inMemory)
    HistoryPreviewData.insert(into: container.mainContext)
    return NavigationStack { InsightsView() }
        .modelContainer(container)
        .environment(BottleLogUIModel.preview())
}

#Preview("Empty") {
    NavigationStack { InsightsView() }
        .modelContainer(try! PersistenceController.makeContainer(.inMemory))
}
