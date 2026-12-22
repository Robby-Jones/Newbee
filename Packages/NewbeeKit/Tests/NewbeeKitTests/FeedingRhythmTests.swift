import Foundation
import Testing
@testable import NewbeeKit

@Suite("FeedingRhythm")
struct FeedingRhythmTests {
    private let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// `hour` after 2026-12-14 00:00 UTC.
    private func at(_ hour: Double) -> Date {
        utc.date(from: DateComponents(year: 2026, month: 12, day: 14))!.addingTimeInterval(hour * 3_600)
    }

    /// Feeds starting at these hours, each `minutes` long.
    private func feeds(_ hours: [Double], minutes: Double = 0) -> [FeedEntry] {
        hours.map { hour in
            FeedEntry(id: UUID(), start: at(hour), end: at(hour).addingTimeInterval(minutes * 60),
                      details: .bottle(BottleSummary(contents: .formula, amountML: 90)), source: .manual)
        }
    }

    private func rhythm(_ entries: [FeedEntry], now hour: Double, from basis: ReminderSettings.Basis = .start) -> FeedingRhythm? {
        FeedingRhythm(entries: entries, now: at(hour), countingFrom: basis, calendar: utc)
    }

    @Test func dayAndNightHaveTheirOwnGap() throws {
        // Every 2 h from 6 AM, then 10 PM, 2 AM and 6 AM: 4 h gaps at night.
        let hours = (0..<4).flatMap { day in
            [2, 6, 8, 10, 12, 14, 16, 18, 20, 22].map { Double(day * 24) + $0 }
        }
        let entries = feeds(hours)
        let day = try #require(rhythm(entries, now: 85))
        #expect(day.anchor == at(84))
        #expect(day.expected == at(86))
        #expect(day.progress(at: at(85)) == 0.5)
        #expect(day.progress(at: at(87)) == 1.5)
        #expect(day.progress(at: at(83)) == 0)

        let night = try #require(rhythm(entries, now: 95))
        #expect(night.anchor == at(94))
        #expect(night.expected == at(98))
    }

    @Test func aFewNightsAreNeededBeforeTheNightHasAMark() {
        let firstDay = feeds([6, 8, 10, 12, 14, 16, 18, 20])
        #expect(rhythm(firstDay, now: 21) != nil)
        #expect(rhythm(firstDay + feeds([22]), now: 23) == nil)
    }

    @Test func medianIgnoresOneOddGapAndAveragesTheMiddleTwo() {
        // Gaps 2, 2, 2, 2, 6.
        #expect(rhythm(feeds([6, 8, 10, 12, 14, 20]), now: 21)?.expected == at(22))
        // Gaps 2, 2, 2, 3, 3, 3.
        #expect(rhythm(feeds([6, 8, 10, 12, 15, 18, 21]), now: 21.5)?.expected == at(23.5))
    }

    @Test func needsFiveGaps() {
        #expect(rhythm([], now: 0) == nil)
        #expect(rhythm(feeds([6, 8, 10, 12, 14]), now: 15) == nil)
        #expect(rhythm(feeds([6, 8, 10, 12, 14, 16]), now: 17) != nil)
    }

    @Test func leavesOutOldFutureAndUnloggedStretches() {
        // Only the last 7 days count.
        let old = feeds([6, 8, 10, 12, 14, 16])
        #expect(rhythm(old + feeds([200]), now: 201) == nil)
        // A day without logging isn't a 26 h gap: four gaps are left, too few.
        #expect(rhythm(feeds([6, 8, 10, 36, 38, 40]), now: 41) == nil)
        // A feed in the future isn't the last feed.
        #expect(rhythm(old + feeds([19]), now: 17)?.anchor == at(16))
    }

    @Test func endsHalfADayAfterTheLastFeed() {
        let entries = feeds([6, 8, 10, 12, 14, 16])
        #expect(rhythm(entries, now: 28) != nil)
        #expect(rhythm(entries, now: 28.1) == nil)
    }

    @Test func countingFromTheEndKeepsTheSameMark() throws {
        let entries = feeds([6, 8, 10, 12, 14, 16], minutes: 30)
        let fromEnd = try #require(rhythm(entries, now: 17, from: .end))
        #expect(fromEnd.anchor == at(16.5))
        #expect(fromEnd.expected == at(18))
        // A last feed longer than the usual gap leaves nothing to show.
        let long = feeds([6, 7, 8, 9, 10]) + feeds([11], minutes: 90)
        #expect(rhythm(long, now: 13, from: .end) == nil)
    }

    @Test func roundsToTenMinutesOnTheLocalClock() throws {
        // Kathmandu is 5 h 45 min ahead of UTC, so rounding has to follow the local minutes.
        var kathmandu = Calendar(identifier: .gregorian)
        kathmandu.timeZone = try #require(TimeZone(identifier: "Asia/Kathmandu"))
        let entries = feeds([1, 3, 5, 7, 9, 11])
        let found = try #require(FeedingRhythm(entries: entries, now: at(12), calendar: kathmandu))
        let rounded = found.roundedExpected(calendar: kathmandu)
        let parts = kathmandu.dateComponents([.minute, .second], from: rounded)
        #expect(parts.minute.map { $0 % 10 } == 0)
        #expect(parts.second == 0)
        #expect(abs(rounded.timeIntervalSince(found.expected)) <= 300)
    }
}
