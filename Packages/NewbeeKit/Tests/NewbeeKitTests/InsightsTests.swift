import Foundation
import Testing
@testable import NewbeeKit

/// Fixed calendar (Monday-first, UTC) so grids and buckets don't depend on the test machine.
private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    calendar.firstWeekday = 2
    return calendar
}()

/// 2026-11-07 00:00 UTC, a Saturday.
private let midnight = utc.date(from: DateComponents(year: 2026, month: 11, day: 7))!

private func at(_ hour: Double, day: Int = 0) -> Date {
    midnight.addingTimeInterval(Double(day) * 86_400 + hour * 3_600)
}

private func breast(_ start: Date, left: TimeInterval, right: TimeInterval, first: Side = .left, source: EntrySource = .timer) -> FeedEntry {
    let last: Side = (first == .left ? right : left) > 0 ? first.opposite : first
    return FeedEntry(id: UUID(), start: start, end: start.addingTimeInterval(left + right),
                     details: .breast(left: left, right: right, firstSide: first, lastSide: last), source: source)
}

private func bottle(_ start: Date, ml: Double, contents: BottleContents = .formula) -> FeedEntry {
    FeedEntry(id: UUID(), start: start, end: start, details: .bottle(BottleSummary(contents: contents, amountML: ml)), source: .manual)
}

@Suite("Feed calendar")
struct FeedCalendarTests {
    @Test func monthGridIsWholeWeeksStartingOnFirstWeekday() {
        let month = FeedCalendar.month(midnight, entries: [], now: at(9), calendar: utc)
        // November 2026 starts on a Sunday: with Monday first, six leading October days and
        // 5 + 1 weeks in all (Nov 30 is a Monday).
        #expect(month.month == utc.date(from: DateComponents(year: 2026, month: 11, day: 1)))
        #expect(month.weeks.allSatisfy { $0.count == 7 })
        #expect(month.weeks.count == 6)
        let first = month.weeks[0]
        #expect(first[0].dayNumber == 26 && !first[0].isInMonth)
        #expect(first[6].dayNumber == 1 && first[6].isInMonth)
        #expect(utc.component(.weekday, from: first[0].day) == 2)
        #expect(month.weeks.flatMap { $0 }.filter(\.isInMonth).count == 30)
        #expect(month.isEmpty)
    }

    @Test func cellsCarryDotsTodayAndFuture() {
        let entries = [
            breast(at(2), left: 600, right: 0),
            breast(at(5), left: 0, right: 300, first: .right),
            bottle(at(8), ml: 90),
            bottle(at(10, day: -1), ml: 60),
        ]
        let month = FeedCalendar.month(midnight, entries: entries, now: at(12), calendar: utc)
        let cells = month.weeks.flatMap { $0 }
        let today = cells.first { $0.isToday }!
        #expect(today.day == midnight)
        #expect(today.feedCount == 3)
        #expect(today.usedLeft && today.usedRight && today.hadBottle)
        #expect(today.intensity == 1)
        let yesterday = cells.first { $0.day == at(0, day: -1) }!
        #expect(yesterday.hadBottle && !yesterday.usedLeft && !yesterday.usedRight)
        #expect(cells.first { $0.day == at(0, day: 1) }!.isFuture)
        #expect(!today.isFuture)
        #expect(month.totals.feedCount == 4)
        #expect(month.totals.bottleML == 150)
    }

    @Test func pumpsMarkTheirDayButAreNotFeeds() {
        let pumps = [
            PumpEntry(startedAt: at(6), leftML: 60, rightML: 40),
            PumpEntry(startedAt: at(14), leftML: 50, rightML: 0),
            PumpEntry(startedAt: at(9, day: -1), leftML: 30, rightML: 30),
            // Padding day in October: marked, but not in the month total.
            PumpEntry(startedAt: utc.date(from: DateComponents(year: 2026, month: 10, day: 30, hour: 8))!, leftML: 80, rightML: 0),
        ]
        let month = FeedCalendar.month(midnight, entries: [], pumps: pumps, now: at(15), calendar: utc)
        let cells = month.weeks.flatMap { $0 }
        let today = cells.first { $0.isToday }!
        #expect(today.pumpCount == 2 && today.hadPump)
        #expect(today.feedCount == 0 && today.intensity == 0)
        #expect(cells.first { $0.day == at(0, day: -1) }!.pumpCount == 1)
        #expect(cells.first { !$0.isInMonth && $0.dayNumber == 30 }!.hadPump)
        #expect(month.pumps.count == 3)
        #expect(month.pumps.totalML == 210)
        #expect(month.totals.feedCount == 0)
        #expect(!month.isEmpty)
        #expect(FeedCalendar.dayPumps(midnight, pumps: pumps, calendar: utc).map(\.startedAt) == [at(6), at(14)])
    }

    @Test func intensityHasFiveSteps() {
        #expect([0, 1, 4, 5, 7, 8, 10, 11, 20].map(FeedCalendar.intensity(forFeedCount:)) == [0, 1, 1, 2, 2, 3, 3, 4, 4])
    }

    @Test func monthNavigationAndInterval() {
        let december = FeedCalendar.month(byAdding: 1, to: at(15, day: 10), calendar: utc)
        #expect(december == utc.date(from: DateComponents(year: 2026, month: 12, day: 1)))
        let interval = FeedCalendar.monthInterval(containing: midnight, calendar: utc)
        #expect(interval.duration == 30 * 86_400)
    }

    @Test func daySummaryIsTheDaysFeedsOldestFirst() {
        let late = breast(at(23.5), left: 900, right: 0)
        let early = bottle(at(1), ml: 90)
        let nextDay = bottle(at(0.5, day: 1), ml: 60)
        let summary = FeedCalendar.daySummary(at(14), entries: [late, nextDay, early], calendar: utc)
        #expect(summary.entries.map(\.id) == [early.id, late.id])
        #expect(summary.totals.feedCount == 2)
        #expect(approx(summary.totals.averageInterval, 22.5 * 3_600))
    }
}

@Suite("Insights report")
struct InsightsReportTests {
    @Test func dayRangesStartAtMidnight() {
        let now = at(9.5)
        let week = InsightsRange.week.interval(endingAt: now, calendar: utc)
        #expect(week.start == at(0, day: -6))
        #expect(week.end == now)
        let previous = InsightsRange.week.previousInterval(endingAt: now, calendar: utc)
        #expect(previous.start == at(0, day: -13))
        #expect(previous.end == at(9.5, day: -7))
        let day = InsightsRange.day.interval(endingAt: now, calendar: utc)
        #expect(day.duration == 86_400)
    }

    @Test func bucketsCountFeedsAndVolumesPerDay() {
        let entries = [
            breast(at(2), left: 600, right: 300),
            bottle(at(4), ml: 90, contents: .breastMilk),
            bottle(at(6), ml: 60, contents: .formula),
            breast(at(3, day: -2), left: 300, right: 300),
            breast(at(3, day: -10), left: 300, right: 300), // outside the week
        ]
        let report = InsightsReport(entries: entries, range: .week, now: at(12), calendar: utc)
        #expect(report.buckets.count == 7)
        #expect(report.buckets.first?.start == at(0, day: -6))
        let today = report.buckets.last!
        #expect(today.start == midnight)
        #expect(today.breastCount == 1 && today.bottleCount == 2)
        #expect(today.breastMilkML == 90 && today.formulaML == 60 && today.bottleML == 150)
        #expect(report.buckets[4].breastCount == 1)
        #expect(report.entries.count == 4)
    }

    @Test func dayRangeUsesHourlyBuckets() {
        let report = InsightsReport(entries: [breast(at(11.25), left: 600, right: 0)], range: .day, now: at(11.5), calendar: utc)
        // 11:00 yesterday (the hour containing 11:30) ... 11:00 today.
        #expect(report.buckets.count == 25)
        #expect(report.buckets.first?.start == at(11, day: -1))
        #expect(report.buckets.last?.start == at(11))
        #expect(report.buckets.last?.feedCount == 1)
    }

    @Test func intervalsAreStartToStartWithinTheRange() {
        let entries = [
            breast(at(1), left: 600, right: 0),
            bottle(at(3.5), ml: 90),
            breast(at(5), left: 600, right: 0),
            breast(at(9), left: 600, right: 0),
        ]
        let report = InsightsReport(entries: entries, range: .week, now: at(12), calendar: utc)
        #expect(zip(report.intervals.map(\.length), [2.5, 1.5, 4.0]).allSatisfy { approx($0, $1 * 3_600) })
        #expect(report.intervals.count == 3)
        #expect(report.intervals.first?.at == at(3.5))
        #expect(approx(report.averageInterval, 8.0 / 3 * 3_600))
        #expect(approx(report.shortestInterval, 1.5 * 3_600))
        #expect(approx(report.longestInterval, 4 * 3_600))
    }

    @Test func breastAndBottleTotals() {
        let entries = [
            breast(at(1), left: 12 * 60, right: 9 * 60, first: .left),
            breast(at(4), left: 4 * 60, right: 15 * 60, first: .right),
            breast(at(7), left: 10 * 60, right: 0, first: .left),
            bottle(at(9), ml: 90, contents: .breastMilk),
            bottle(at(10), ml: 120, contents: .formula),
        ]
        let report = InsightsReport(entries: entries, range: .week, now: at(12), calendar: utc)
        #expect(report.breast.sessionCount == 3)
        #expect(report.breast.totalLeft == 26 * 60)
        #expect(report.breast.totalRight == 24 * 60)
        #expect(approx(report.breast.averageSession, 50.0 / 3 * 60))
        #expect(report.breast.startedLeft == 2 && report.breast.startedRight == 1)
        #expect(approx(report.breast.leftShare, 0.52))
        #expect(report.breast.favouredSide == nil)
        #expect(report.bottle.count == 2)
        #expect(report.bottle.totalML == 210)
        #expect(report.bottle.averageML == 105)
    }

    @Test func favouredSideNeedsAClearImbalance() {
        let entries = [breast(at(1), left: 20 * 60, right: 5 * 60)]
        let report = InsightsReport(entries: entries, range: .week, now: at(12), calendar: utc)
        #expect(report.breast.favouredSide == .left)
    }

    @Test func comparesTodayWithYesterdayAtTheSameTime() {
        let entries = [
            breast(at(1), left: 600, right: 0),
            breast(at(4), left: 600, right: 0),
            breast(at(7), left: 600, right: 0),
            bottle(at(2, day: -1), ml: 60),
            bottle(at(6, day: -1), ml: 60),
            bottle(at(11, day: -1), ml: 60), // after "this time yesterday"
        ]
        let report = InsightsReport(entries: entries, range: .week, now: at(8), calendar: utc)
        #expect(report.todayVsYesterday.feeds == Comparison(current: 3, previous: 2))
        #expect(report.todayVsYesterday.feeds.direction == .up)
        #expect(report.todayVsYesterday.bottleML == Comparison(current: 0, previous: 120))
        #expect(report.todayVsYesterday.bottleML.direction == .down)
        #expect(approx(report.todayVsYesterday.feeds.relativeChange, 0.5))
    }

    @Test func comparesThisWeekWithLastWeek() {
        var entries: [FeedEntry] = []
        for day in -6...0 { entries.append(breast(at(1, day: day), left: 600, right: 0)) }
        for day in -13...(-7) { entries.append(breast(at(1, day: day), left: 600, right: 0)) }
        entries.append(breast(at(2, day: -9), left: 600, right: 0))
        let report = InsightsReport(entries: entries, range: .week, now: at(12), calendar: utc)
        #expect(report.weekVsLastWeek.feeds == Comparison(current: 7, previous: 8))
        #expect(report.feedsPerDay.current < report.feedsPerDay.previous)
    }

    @Test func comparisonDirectionIgnoresSmallChanges() {
        #expect(Comparison(current: 8.2, previous: 8).direction == .same)
        #expect(Comparison(current: 0, previous: 0).direction == .same)
        #expect(Comparison(current: 2, previous: 0).direction == .up)
        #expect(Comparison(current: 2, previous: 0).relativeChange == nil)
    }

    @Test func flagsEstimatedBreastfeedsOnly() {
        let timed = InsightsReport(entries: [breast(at(1), left: 600, right: 0), bottle(at(2), ml: 90)], range: .week, now: at(12), calendar: utc)
        #expect(!timed.includesEstimated)
        let manual = InsightsReport(entries: [breast(at(1), left: 600, right: 0, source: .manual)], range: .week, now: at(12), calendar: utc)
        #expect(manual.includesEstimated)
    }

    @Test func sparseUntilTwoDaysHaveFeeds() {
        let oneDay = InsightsReport(entries: [breast(at(1), left: 600, right: 0)], range: .week, now: at(12), calendar: utc)
        #expect(oneDay.isSparse)
        #expect(!oneDay.isEmpty)
        let twoDays = InsightsReport(entries: [breast(at(1), left: 600, right: 0), breast(at(1, day: -1), left: 600, right: 0)], range: .week, now: at(12), calendar: utc)
        #expect(!twoDays.isSparse)
        #expect(InsightsReport(entries: [], range: .month, now: at(12), calendar: utc).isEmpty)
    }

    @Test func feedsByHourCountsEveryDayTogether() {
        let entries = [breast(at(2.1), left: 600, right: 0), bottle(at(2.9), ml: 60), breast(at(14, day: -1), left: 600, right: 0)]
        let report = InsightsReport(entries: entries, range: .week, now: at(20), calendar: utc)
        #expect(report.feedsByHour.count == 24)
        #expect(report.feedsByHour[2] == 2)
        #expect(report.feedsByHour[14] == 1)
        #expect(report.feedsByHour.reduce(0, +) == 3)
    }

    @Test func busiestStretchIsTheThreeHoursWithMostFeeds() {
        let entries = [
            breast(at(1), left: 600, right: 0),
            breast(at(20.5), left: 600, right: 0), bottle(at(21.2, day: -1), ml: 60), breast(at(22.9, day: -2), left: 600, right: 0),
        ]
        let report = InsightsReport(entries: entries, range: .week, now: at(23.5), calendar: utc)
        // 8 PM–11 PM holds three feeds; 9 PM–12 AM holds only two.
        #expect(report.busiestStretch == BusiestStretch(startHour: 20, feedCount: 3))
        #expect(report.busiestStretch?.endHour == 23)
        #expect(InsightsReport(entries: [], range: .week, now: at(12), calendar: utc).busiestStretch == nil)
    }

    @Test func feedRhythmAveragesPerDayAndSmoothsAcrossMidnight() {
        // Two feeds at 11 PM over a 7-day range with every day tracked.
        let entries = [breast(at(23.2, day: -1), left: 600, right: 0), bottle(at(23.6, day: -2), ml: 60)]
        let report = InsightsReport(entries: entries, range: .week, now: at(12), calendar: utc)
        let perDay = 2 / report.trackedDays
        #expect(abs(report.feedsPerDayByHour[23] - perDay) < 0.000_1)
        let rhythm = report.feedRhythm
        #expect(rhythm.count == 24)
        // Same total as the raw hours, spread over 9 PM to 1 AM, peaking at 11 PM.
        #expect(abs(rhythm.reduce(0, +) - perDay) < 0.000_1)
        #expect(rhythm.firstIndex(of: rhythm.max()!) == 23)
        #expect(rhythm[1] > 0 && rhythm[21] > 0)
        #expect(rhythm[2] == 0 && rhythm[20] == 0)
    }

    @Test func intervalRhythmAveragesGapsByHourAndSkipsLongOnes() {
        // 2 AM after 11 PM (3 h), 4 AM after 2 AM (2 h), then 6 PM after a 14 h unlogged gap.
        let entries = [breast(at(23, day: -1), left: 600, right: 0), breast(at(2), left: 600, right: 0), bottle(at(4), ml: 60), breast(at(18), left: 600, right: 0)]
        let report = InsightsReport(entries: entries, range: .week, now: at(20), calendar: utc)
        let rhythm = report.intervalRhythm(calendar: utc)
        #expect(rhythm.count == 24)
        // 2 AM: weights 5 (2 AM, 3 h) and 1 (4 AM, 2 h).
        #expect(abs(rhythm[2]! - (5 * 3 + 1 * 2) * 3_600 / 6) < 1)
        #expect(abs(rhythm[4]! - (1 * 3 + 5 * 2) * 3_600 / 6) < 1)
        #expect(abs(rhythm[0]! - 3 * 3_600) < 1)
        // The 14 h gap is left out, so nothing near 6 PM.
        #expect(rhythm[18] == nil)
        #expect(rhythm[12] == nil)
    }

    @Test func busiestStretchWrapsPastMidnight() {
        let entries = [breast(at(23.5, day: -1), left: 600, right: 0), breast(at(0.5), left: 600, right: 0), bottle(at(1.5), ml: 60)]
        let report = InsightsReport(entries: entries, range: .week, now: at(12), calendar: utc)
        let stretch = report.busiestStretch
        #expect(stretch == BusiestStretch(startHour: 23, feedCount: 3))
        #expect(stretch?.endHour == 2)
        #expect(stretch?.contains(hour: 23) == true)
        #expect(stretch?.contains(hour: 1) == true)
        #expect(stretch?.contains(hour: 2) == false)
        #expect(stretch?.contains(hour: 22) == false)
    }

    @Test func futureFeedsAreIgnored() {
        let report = InsightsReport(entries: [breast(at(13), left: 600, right: 0)], range: .week, now: at(12), calendar: utc)
        #expect(report.isEmpty)
    }

    @Test func earliestNeededCoversThePreviousPeriod() {
        #expect(InsightsRange.month.earliestNeeded(endingAt: at(12), calendar: utc) == at(0, day: -59))
        #expect(InsightsRange.day.earliestNeeded(endingAt: at(12), calendar: utc) == at(0, day: -14))
    }
}

@Suite("Bar labels")
struct BarLabelsTests {
    @Test func densityFollowsBarCount() {
        #expect(BarLabels.density(barCount: 7) == .roomy)
        #expect(BarLabels.density(barCount: 14) == .compact)
        #expect(BarLabels.density(barCount: 24) == .dense)
        #expect(BarLabels.density(barCount: 30) == .dense)
    }

    @Test func segmentLabelsSkipSingleTinyAndDense() {
        // Two segments, both big enough.
        #expect(BarLabels.showsSegmentLabel(5, in: [5, 3], tallest: 10, density: .roomy))
        #expect(BarLabels.showsSegmentLabel(3, in: [5, 3], tallest: 10, density: .compact))
        // Too small next to the tallest bar.
        #expect(!BarLabels.showsSegmentLabel(1, in: [8, 1], tallest: 10, density: .roomy))
        // Only one segment: the total says it already.
        #expect(!BarLabels.showsSegmentLabel(8, in: [8, 0, 0], tallest: 10, density: .roomy))
        // Zero, and dense charts.
        #expect(!BarLabels.showsSegmentLabel(0, in: [8, 0], tallest: 10, density: .roomy))
        #expect(!BarLabels.showsSegmentLabel(5, in: [5, 5], tallest: 10, density: .dense))
    }

    @Test func axisLeavesRoomForTotals() {
        #expect(BarLabels.axisTop(tallest: 10) > 10)
        #expect(BarLabels.axisTop(tallest: 0) == 1)
    }
}

@Suite("DateAxisLabels")
struct DateAxisLabelsTests {
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func days(_ count: Int) -> [Date] {
        let start = Date(timeIntervalSince1970: 1_800_000_000 - 1_800_000_000.truncatingRemainder(dividingBy: 86_400))
        return (0..<count).map { start.addingTimeInterval(Double($0) * 86_400) }
    }

    @Test func monthLabelsCountBackFromTodayAndStayInside() {
        let starts = days(30)
        let marks = DateAxisLabels.marks(bucketStarts: starts, range: .month, calendar: utc)
        #expect(marks.count == 6)
        #expect(marks.map(\.date) == [4, 9, 14, 19, 24, 29].map { starts[$0].addingTimeInterval(43_200) })
        #expect(marks.last?.alignment == .trailing)
        #expect(marks.dropLast().allSatisfy { $0.alignment == .center })
    }

    @Test func weekLabelsEveryDayAllCentered() {
        let marks = DateAxisLabels.marks(bucketStarts: days(7), range: .week, calendar: utc)
        #expect(marks.count == 7)
        #expect(marks.allSatisfy { $0.alignment == .center })
        let twoWeeks = DateAxisLabels.marks(bucketStarts: days(14), range: .twoWeeks, calendar: utc)
        #expect(twoWeeks.allSatisfy { $0.alignment == .center })
    }

    @Test func dayLabelsEveryFourHours() {
        let base = days(1)[0]
        let hours = (0..<24).map { base.addingTimeInterval(Double($0) * 3_600) }
        let marks = DateAxisLabels.marks(bucketStarts: hours, range: .day, calendar: utc)
        #expect(marks.map(\.date) == [3, 7, 11, 15, 19, 23].map { hours[$0].addingTimeInterval(1_800) })
        #expect(DateAxisLabels.marks(bucketStarts: [], range: .day, calendar: utc).isEmpty)
    }
}

@Suite("Tracked days")
struct TrackedDaysTests {
    @Test func averagesSkipDaysBeforeTheFirstFeed() {
        // Tracking began yesterday morning: 2 feeds yesterday, 2 so far today (now is noon).
        let entries = [
            breast(at(3, day: -1), left: 600, right: 0),
            breast(at(9, day: -1), left: 600, right: 0),
            breast(at(1), left: 600, right: 0),
            breast(at(5), left: 600, right: 0),
        ]
        let report = InsightsReport(entries: entries, range: .twoWeeks, now: at(12), trackingStart: at(3, day: -1), calendar: utc)
        #expect(approx(report.trackedDays, 1.5))
        #expect(approx(report.feedsPerDay.current, 4 / 1.5))
        #expect(!report.hasPreviousPeriod)
        #expect(report.feedsPerDay.previous == 0)
    }

    @Test func comparesOncePreviousPeriodHasTwoTrackedDays() {
        // Week range at noon: this period starts 6 days back, the previous one 13 days back.
        var entries: [FeedEntry] = []
        for day in -9...0 { entries.append(breast(at(1, day: day), left: 600, right: 0)) }
        let report = InsightsReport(entries: entries, range: .week, now: at(12), trackingStart: at(1, day: -9), calendar: utc)
        #expect(report.hasPreviousPeriod)
        // The previous period runs to noon on day -7: 3 feeds over its 2.5 tracked days.
        #expect(approx(report.feedsPerDay.previous, 3 / 2.5))

        let tooNew = InsightsReport(entries: entries, range: .week, now: at(12), trackingStart: at(1, day: -7), calendar: utc)
        #expect(!tooNew.hasPreviousPeriod)
    }

    @Test func noTrackingStartKeepsWholePeriods() {
        let report = InsightsReport(entries: [breast(at(1), left: 600, right: 0)], range: .week, now: at(12), calendar: utc)
        #expect(report.hasPreviousPeriod)
        #expect(approx(report.trackedDays, 6.5))
    }

    @Test func dayRangeNeedsTheWhole24HoursBefore() {
        let span = TrackedSpan(trackingStart: at(20, day: -2), calendar: utc)
        let before = DateInterval(start: at(12, day: -1), end: at(12))
        #expect(span.isComparable(before))
        let late = TrackedSpan(trackingStart: at(1), calendar: utc)
        #expect(!late.isComparable(before))
    }
}

@Suite("Pumping insights")
struct PumpInsightsTests {
    @Test func bucketsKeepSidesAndTotalOnlyApart() {
        let pumps = [
            PumpEntry(startedAt: at(2), leftML: 60, rightML: 40),
            PumpEntry(startedAt: at(6), totalML: 100),
            PumpEntry(startedAt: at(3, day: -1), leftML: 50, rightML: 50),
        ]
        let insights = PumpInsights(pumps: pumps, range: .week, now: at(12), calendar: utc)
        #expect(insights.buckets.count == 7)
        let today = insights.buckets.last!
        #expect(today.start == midnight)
        #expect(today.leftML == 60 && today.rightML == 40 && today.totalOnlyML == 100)
        #expect(today.totalML == 200)
        #expect(insights.buckets[5].totalML == 100)
        #expect(insights.totalML == 300)
        #expect(insights.sessionCount == 3)
        #expect(insights.averageSessionML == 100)
        #expect(insights.hasTotalOnly && insights.hasSided)
    }

    @Test func perDayUsesDaysSinceFirstPump() {
        let pumps = [
            PumpEntry(startedAt: at(3, day: -1), leftML: 100, rightML: 100),
            PumpEntry(startedAt: at(4), leftML: 50, rightML: 50),
        ]
        let insights = PumpInsights(pumps: pumps, range: .month, now: at(12), trackingStart: at(3, day: -1), calendar: utc)
        #expect(approx(insights.perDay.current, 300 / 1.5))
        #expect(!insights.hasPreviousPeriod)
    }

    @Test func comparesWithThePreviousWeek() {
        var pumps: [PumpEntry] = []
        for day in -13...0 { pumps.append(PumpEntry(startedAt: at(1, day: day), leftML: day < -6 ? 50 : 100, rightML: 0)) }
        let insights = PumpInsights(pumps: pumps, range: .week, now: at(12), trackingStart: at(1, day: -13), calendar: utc)
        #expect(insights.hasPreviousPeriod)
        #expect(insights.perDay.direction == .up)
    }

    @Test func dayRangeComparesPlainTotals() {
        let pumps = [
            PumpEntry(startedAt: at(2), leftML: 60, rightML: 60),
            PumpEntry(startedAt: at(20, day: -1), leftML: 40, rightML: 40),
            PumpEntry(startedAt: at(14, day: -2), leftML: 50, rightML: 50),
        ]
        let insights = PumpInsights(pumps: pumps, range: .day, now: at(12), calendar: utc)
        #expect(insights.perDay == Comparison(current: 200, previous: 100))
        #expect(insights.buckets.count == 25)
    }

    @Test func emptyRange() {
        let insights = PumpInsights(pumps: [], range: .week, now: at(12), calendar: utc)
        #expect(insights.sessionCount == 0)
        #expect(insights.averageSessionML == nil)
        #expect(insights.buckets.allSatisfy { $0.totalML == 0 })
    }
}
