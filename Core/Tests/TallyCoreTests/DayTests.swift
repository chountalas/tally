import Testing
@testable import TallyCore

struct DayTests {
    @Test func monthEndBillingReturnsToTheThirtyFirst() {
        let february = Day(2026, 1, 31).adding(months: 1, anchor: 31)
        #expect(february == Day(2026, 2, 28))
        #expect(february.adding(months: 1, anchor: 31) == Day(2026, 3, 31))
        #expect(Day(2028, 2, 29).components == (2028, 2, 29))
    }

    @Test func upcomingSkipsMissedPeriods() {
        #expect(Cadence.monthly.upcoming(after: Day(2026, 1, 20), onOrAfter: today) == Day(2026, 6, 20))
        // Months average more than 30 days, which adds up over the years.
        #expect(Cadence.monthly.upcoming(after: Day(2010, 1, 20), onOrAfter: today) == Day(2026, 6, 20))
        #expect(Cadence.annual.upcoming(after: Day(2024, 7, 1), onOrAfter: today) == Day(2026, 7, 1))
    }
}
