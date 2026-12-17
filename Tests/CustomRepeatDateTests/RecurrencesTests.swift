@testable import CustomRepeatDate
import Foundation
import Testing

struct RecurrencesTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.firstWeekday = Weekday.monday.rawValue
        return calendar
    }

    private func date(
        _ year: Int, _ month: Int, _ day: Int,
        hour: Int = 9, minute: Int = 0, calendar: Calendar
    ) throws -> Date {
        try #require(calendar.date(from: DateComponents(
            year: year, month: month, day: day, hour: hour, minute: minute
        )))
    }

    private func lastInstant(of date: Date) throws -> Date {
        let day = try #require(calendar.dateInterval(of: .day, for: date))
        return Date(timeIntervalSinceReferenceDate: day.end.timeIntervalSinceReferenceDate.nextDown)
    }

    @Test func rangeIncludesExactNextDateAcrossPrecisionChange() throws {
        let start = try date(2017, 12, 30, hour: 12, calendar: calendar).addingTimeInterval(0.789)
        let option = CustomRepeatDateOption.daily(frequency: 30)
        let next = try #require(calendar.nextDate(after: start, option: option))
        let upper = Date(timeIntervalSinceReferenceDate: next.timeIntervalSinceReferenceDate.nextUp)

        #expect(next == start.addingTimeInterval(30 * 86_400))
        #expect(Array(calendar.recurrences(of: option, startingAt: start).prefix(2)) == [start, next])
        #expect(Array(calendar.recurrences(of: option, startingAt: start, in: next ..< upper)) == [next])
        #expect(Array(calendar.recurrences(of: option, startingAt: start, in: start ..< next)) == [start])
    }

    @Test func endOfDayRecurrencesSurviveReducedDatePrecision() throws {
        let start = try lastInstant(of: date(2005, 1, 1, calendar: calendar))
        let january = try date(2026, 1, 1, hour: 0, calendar: calendar)
        let february = try date(2026, 2, 1, hour: 0, calendar: calendar)
        let cases: [(CustomRepeatDateOption, [Int])] = [
            (.daily(frequency: 1), Array(1 ... 31)),
            (.weekly(frequency: 1, weekdays: [.saturday]), [3, 10, 17, 24, 31]),
            (.monthly(frequency: 1, option: .daysOfMonth(days: [1])), [1]),
        ]

        for (option, days) in cases {
            let expected = try days.map { try lastInstant(of: date(2026, 1, $0, calendar: calendar)) }
            let dates = calendar.recurrences(of: option, startingAt: start, in: january ..< february)
            #expect(Array(dates) == expected)
        }
    }

    @Test func nextDateKeepsEndOfDayWhenPrecisionChanges() throws {
        // Both dates are the first Thursday in January.
        let start = try lastInstant(of: date(2004, 1, 1, calendar: calendar))
        let expected = try lastInstant(of: date(2026, 1, 1, calendar: calendar))
        let options: [CustomRepeatDateOption] = [
            .monthly(frequency: 264, option: .daysOfMonth(days: [1])),
            .yearly(frequency: 22, option: .daysOfYear(months: [1])),
            .yearly(frequency: 22, option: .daysOfWeek(months: [1], weekdayOrdinal: .first, weekday: .thursday)),
        ]
        for option in options {
            #expect(calendar.nextDate(after: start, option: option) == expected)
        }
    }

    @Test func dailyNextDateStaysOnTheFollowingDayWhenPrecisionChanges() throws {
        // Date's spacing doubles during July 4, 2009, at 2^28 seconds from its reference date.
        let start = try lastInstant(of: date(2009, 7, 3, calendar: calendar))
        let expected = try lastInstant(of: date(2009, 7, 4, calendar: calendar))

        #expect(calendar.nextDate(after: start, option: .daily(frequency: 1)) == expected)
    }

    @Test func rangeKeepsMonthlyCadenceAndUsesHalfOpenBounds() throws {
        let start = try date(2026, 1, 13, calendar: calendar)
        let february = try date(2026, 2, 1, calendar: calendar)
        let march = try date(2026, 3, 10, calendar: calendar)
        let may = try date(2026, 5, 12, calendar: calendar)
        let july = try date(2026, 7, 14, calendar: calendar)
        let option = CustomRepeatDateOption.monthly(frequency: 2, option: .daysOfWeek(weekdayOrdinal: .second, weekday: .tuesday))
        let all = calendar.recurrences(of: option, startingAt: start)
        let range = february ..< july

        #expect(Array(all.prefix(4)) == [start, march, may, july])
        #expect(Array(calendar.recurrences(of: option, startingAt: start, in: range)) == [march, may])
        #expect(Array(calendar.recurrences(of: option, startingAt: start, in: march ..< may)) == [march])
        #expect(Array(all.prefix(1)) == [start])

        let legacyNext = try date(2026, 2, 10, calendar: calendar)
        #expect(calendar.nextDate(after: february, option: option) == legacyNext)
    }

    @Test func weeklyRestoresOriginalLocalTimeAfterDaylightSavingGap() throws {
        var calendar = self.calendar
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let start = try date(2026, 3, 1, hour: 2, minute: 30, calendar: calendar)
        let shifted = try date(2026, 3, 8, hour: 3, minute: 30, calendar: calendar)
        let restored = try date(2026, 3, 15, hour: 2, minute: 30, calendar: calendar)
        let option = CustomRepeatDateOption.weekly(frequency: 1, weekdays: [.sunday])

        let dates = calendar.recurrences(of: option, startingAt: start).prefix(3)
        #expect(Array(dates) == [start, shifted, restored])

        let legacyNext = try date(2026, 3, 15, hour: 3, minute: 30, calendar: calendar)
        #expect(calendar.nextDate(after: start, option: option) == shifted)
        #expect(calendar.nextDate(after: shifted, option: option) == legacyNext)
    }

    @Test(arguments: [(Weekday.monday.rawValue, [11, 19, 25]), (Weekday.sunday.rawValue, [18, 19])])
    func weeklyRespectsFirstWeekdayAcrossInactiveWeeks(firstWeekday: Int, days: [Int]) throws {
        var calendar = self.calendar
        calendar.firstWeekday = firstWeekday
        let start = try date(2026, 1, 7, calendar: calendar)
        let end = try date(2026, 2, 1, calendar: calendar)
        let option = CustomRepeatDateOption.weekly(frequency: 2, weekdays: [.monday, .sunday, .monday])
        let expected = try days.map { try date(2026, 1, $0, calendar: calendar) }

        #expect(Array(calendar.recurrences(of: option, startingAt: start, in: start ..< end)) == expected)
    }

    @Test func dailyKeepsTimeShiftWithinTheSelectedDay() throws {
        var calendar = self.calendar
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let start = try date(2026, 3, 7, hour: 2, minute: 30, calendar: calendar)
        let shifted = try date(2026, 3, 8, hour: 3, minute: 30, calendar: calendar)

        #expect(calendar.nextDate(after: start, option: .daily(frequency: 1)) == shifted)
    }

    @Test func dailySkipsTimeThatWouldRollIntoTomorrow() throws {
        var calendar = self.calendar
        calendar.timeZone = try #require(TimeZone(identifier: "America/Nuuk"))
        let start = try date(2026, 3, 27, hour: 23, minute: 30, calendar: calendar)
        let next = try date(2026, 3, 29, hour: 23, minute: 30, calendar: calendar)
        let following = try date(2026, 3, 30, hour: 23, minute: 30, calendar: calendar)
        let option = CustomRepeatDateOption.daily(frequency: 1)

        #expect(calendar.nextDate(after: start, option: option) == next)
        #expect(calendar.nextDate(after: next, option: option) == following)
        #expect(Array(calendar.recurrences(of: option, startingAt: start).prefix(3)) == [start, next, following])
    }

    @Test func dailyPreservesIntervalAcrossMissingLocalDay() throws {
        var calendar = self.calendar
        calendar.timeZone = try #require(TimeZone(identifier: "Pacific/Apia"))
        let start = try date(2011, 12, 29, calendar: calendar)
        let next = try date(2011, 12, 31, calendar: calendar)
        let following = try date(2012, 1, 2, calendar: calendar)
        let option = CustomRepeatDateOption.daily(frequency: 2)

        #expect(calendar.nextDate(after: start, option: option) == next)
        #expect(calendar.nextDate(after: next, option: option) == following)
        #expect(Array(calendar.recurrences(of: option, startingAt: start).prefix(3)) == [start, next, following])
    }

    @Test func dailySkipsMissingLocalDayWithoutShiftingCadence() throws {
        var calendar = self.calendar
        calendar.timeZone = try #require(TimeZone(identifier: "Pacific/Apia"))
        let start = try date(2011, 12, 28, calendar: calendar)
        let januaryFirst = try date(2012, 1, 1, calendar: calendar)
        let januaryThird = try date(2012, 1, 3, calendar: calendar)
        let option = CustomRepeatDateOption.daily(frequency: 2)

        #expect(calendar.nextDate(after: start, option: option) == januaryFirst)
        #expect(Array(calendar.recurrences(of: option, startingAt: start).prefix(3)) == [start, januaryFirst, januaryThird])
    }

    @Test func rangeIncludesMidnightBeforeTheLocalDateRollsBack() throws {
        var calendar = self.calendar
        calendar.timeZone = try #require(TimeZone(identifier: "America/St_Johns"))
        let start = try date(2009, 10, 31, hour: 0, calendar: calendar)
        let novemberMidnight = try date(2009, 11, 1, hour: 2, minute: 30, calendar: self.calendar)
        let afterRollback = novemberMidnight.addingTimeInterval(60)
        let option = CustomRepeatDateOption.daily(frequency: 1)

        let dates = calendar.recurrences(of: option, startingAt: start, in: start ..< afterRollback)
        #expect(Array(dates) == [start, novemberMidnight])
    }

    @Test(arguments: [([31, -1, 31], 2, 28), ([31], 3, 31)])
    func monthlyHandlesMissingAndDuplicateDays(days: [Int], nextMonth: Int, nextDay: Int) throws {
        let start = try date(2026, 1, 31, calendar: calendar)
        let second = try date(2026, nextMonth, nextDay, calendar: calendar)
        let option = CustomRepeatDateOption.monthly(frequency: 1, option: .daysOfMonth(days: days))

        #expect(Array(calendar.recurrences(of: option, startingAt: start).prefix(2)) == [start, second])
    }

    @Test func yearlyUsesOriginalDayInEachSelectedMonth() throws {
        let start = try date(2024, 1, 29, calendar: calendar)
        let expected = try [(2024, 2), (2024, 4), (2025, 4), (2026, 4)].map { year, month in
            try date(year, month, 29, calendar: calendar)
        }
        let option = CustomRepeatDateOption.yearly(frequency: 1, option: .daysOfYear(months: [4, 2]))

        #expect(Array(calendar.recurrences(of: option, startingAt: start).prefix(4)) == expected)
    }

    @Test func yearlySupportsOrdinalWeekdays() throws {
        let start = try date(2026, 1, 1, calendar: calendar)
        let expected = try [(2026, 26), (2028, 23), (2030, 28)].map { year, day in
            try date(year, 11, day, calendar: calendar)
        }
        let option = CustomRepeatDateOption.yearly(
            frequency: 2, option: .daysOfWeek(months: [11], weekdayOrdinal: .fourth, weekday: .thursday)
        )

        #expect(Array(calendar.recurrences(of: option, startingAt: start).prefix(3)) == expected)
    }

    @Test func yearlySearchContinuesPastSkippedGregorianCycle() throws {
        var calendar = self.calendar
        calendar.timeZone = try #require(TimeZone(identifier: "Pacific/Apia"))
        // The last Friday in December fell on the 30th in all three years.
        // Samoa skipped that day in 2011.
        let start = try date(1611, 12, 30, hour: 12, calendar: calendar)
        let next = try date(2411, 12, 30, hour: 12, calendar: calendar)
        let options: [CustomRepeatDateOption] = [
            .yearly(frequency: 400, option: .daysOfYear(months: [12])),
            .yearly(frequency: 400, option: .daysOfWeek(months: [12], weekdayOrdinal: .last, weekday: .friday)),
        ]

        for option in options {
            #expect(calendar.nextDate(after: start, option: option) == next)
            #expect(Array(calendar.recurrences(of: option, startingAt: start).prefix(2)) == [start, next])
        }
    }

    @Test func ordinalWeekdaysCountOnlyExistingDatesDuringGregorianCutover() throws {
        let start = try date(1582, 10, 1, calendar: calendar)
        let end = try date(1582, 11, 1, calendar: calendar)
        // October 4 was followed by October 15. Only three Fridays existed.
        let cases: [(WeekdayOrdinal, Weekday, Int?)] = [
            (.first, .friday, 15), (.second, .friday, 22), (.third, .friday, 29),
            (.fourth, .friday, nil), (.fifth, .friday, nil), (.last, .friday, 29),
            (.first, .thursday, 4), (.second, .thursday, 21), (.last, .thursday, 28),
        ]

        for (ordinal, weekday, day) in cases {
            let expected = try day.map { try date(1582, 10, $0, calendar: calendar) }
            let options: [CustomRepeatDateOption] = [
                .monthly(frequency: 1, option: .daysOfWeek(weekdayOrdinal: ordinal, weekday: weekday)),
                .yearly(frequency: 1, option: .daysOfWeek(months: [10], weekdayOrdinal: ordinal, weekday: weekday)),
            ]
            for option in options {
                let next = try #require(calendar.nextDate(after: start, option: option))
                let dates = calendar.recurrences(of: option, startingAt: start, in: start ..< end)
                #expect(Array(dates) == (expected.map { [$0] } ?? []))
                if let expected {
                    #expect(next == expected)
                } else {
                    #expect(next >= end)
                }
            }
        }
    }

    @Test func sequenceEndsAtSupportedUpperBoundary() throws {
        let start = try date(9999, 12, 31, calendar: calendar)
        let firstUnsupportedDate = try date(10000, 1, 1, calendar: calendar)
        let option = CustomRepeatDateOption.daily(frequency: 1)

        #expect(Array(calendar.recurrences(of: option, startingAt: start)) == [start])
        #expect(Array(calendar.recurrences(of: option, startingAt: firstUnsupportedDate).prefix(1)).isEmpty)
    }

    @Test func impossibleMonthlyRuleChecksOnlyOneFebruary() throws {
        let start = try date(2026, 2, 1, calendar: calendar)
        let days = Array(repeating: 30, count: 5_000)
        let option = CustomRepeatDateOption.monthly(frequency: 12, option: .daysOfMonth(days: days))
        let plan = try #require(RecurrencePlan(option: option, startDayOfMonth: 1))

        #expect(plan.emptyPeriodLimit == 1)
        #expect(plan.option == .monthly(frequency: 12, option: .daysOfMonth(days: [30])))
        #expect(Array(calendar.recurrences(of: option, startingAt: start).prefix(1)).isEmpty)
    }

    @Test func impossibleYearlyRuleChecksOnlyOneYear() throws {
        let start = try date(2026, 1, 31, calendar: calendar)
        let option = CustomRepeatDateOption.yearly(frequency: 1, option: .daysOfYear(months: [2, 4, 6, 9, 11]))
        let plan = try #require(RecurrencePlan(option: option, startDayOfMonth: 31))

        #expect(plan.emptyPeriodLimit == 1)
        #expect(Array(calendar.recurrences(of: option, startingAt: start).prefix(1)).isEmpty)
    }

    @Test func leapDaySearchContinuesPastNonLeapCentury() throws {
        let start = try date(2096, 2, 29, calendar: calendar)
        let next = try date(2104, 2, 29, calendar: calendar)
        let options: [CustomRepeatDateOption] = [
            .monthly(frequency: 48, option: .daysOfMonth(days: [29])),
            .yearly(frequency: 4, option: .daysOfYear(months: [2])),
        ]
        for option in options {
            #expect(Array(calendar.recurrences(of: option, startingAt: start).prefix(2)) == [start, next])
        }
    }

    @Test func skippedLocalDateDoesNotEndAValidYearlyRule() throws {
        var calendar = self.calendar
        calendar.timeZone = try #require(TimeZone(identifier: "Pacific/Apia"))
        let start = try date(2011, 11, 30, calendar: calendar)
        let next = try date(2012, 12, 30, calendar: calendar)
        let option = CustomRepeatDateOption.yearly(frequency: 1, option: .daysOfYear(months: [12]))

        #expect(Array(calendar.recurrences(of: option, startingAt: start).prefix(1)) == [next])
    }

    @Test func invalidInputsProduceAnEmptySequence() throws {
        let start = try date(2026, 1, 1, calendar: calendar)
        let daily = CustomRepeatDateOption.daily(frequency: 1)
        let invalidDate = Date(timeIntervalSince1970: .infinity)

        #expect(Array(calendar.recurrences(of: .daily(frequency: 0), startingAt: start).prefix(1)).isEmpty)
        #expect(Array(calendar.recurrences(of: .weekly(frequency: 1, weekdays: []), startingAt: start).prefix(1)).isEmpty)
        #expect(Array(calendar.recurrences(of: daily, startingAt: invalidDate).prefix(1)).isEmpty)
        #expect(Array(calendar.recurrences(of: daily, startingAt: start, in: start ..< start)).isEmpty)
        #expect(Array(Calendar(identifier: .hebrew).recurrences(of: daily, startingAt: start).prefix(1)).isEmpty)
    }

    @Test func existingCodableRepresentationRoundTrips() throws {
        let json = #"{"monthly":{"frequency":3,"option":{"daysOfWeek":{"weekday":3,"weekdayOrdinal":2}}}}"#
        let option = try JSONDecoder().decode(CustomRepeatDateOption.self, from: Data(json.utf8))
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys

        #expect(option == .monthly(frequency: 3, option: .daysOfWeek(weekdayOrdinal: .second, weekday: .tuesday)))
        #expect(try encoder.encode(option) == Data(json.utf8))
    }
}
