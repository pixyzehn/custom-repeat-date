@testable import CustomRepeatDate
import Foundation
import Testing

struct TimeZoneRegressionTests {
    private func calendar(_ timeZone: String) throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: timeZone))
        return calendar
    }

    private func date(_ calendar: Calendar, _ year: Int, _ month: Int, _ day: Int, hour: Int = 12, minute: Int = 0) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)))
    }

    @Test(arguments: [1, 2])
    func weeklyContinuesWhenFirstDayOfWeekIsSkipped(frequency: Int) throws {
        var calendar = try calendar("Pacific/Apia")
        calendar.firstWeekday = Weekday.friday.rawValue
        // Friday, December 30, 2011 did not exist in Apia.
        let start = try date(calendar, 2011, 12, 30 - 7 * frequency)
        let expected = try date(calendar, 2012, 1, 7 * frequency - 1)
        let option = CustomRepeatDateOption.weekly(frequency: frequency, weekdays: [.friday])

        #expect(calendar.nextDate(after: start, option: option) == expected)
    }

    @Test func weeklyKeepsOtherWeekdaysWhenFirstDayOfWeekIsSkipped() throws {
        var calendar = try calendar("Pacific/Apia")
        calendar.firstWeekday = Weekday.friday.rawValue
        let start = try date(calendar, 2011, 12, 29)
        let option = CustomRepeatDateOption.weekly(frequency: 1, weekdays: [.friday, .saturday])

        #expect(try calendar.nextDate(after: start, option: option) == date(calendar, 2011, 12, 31))
    }

    @Test func monthlyWeekdayPreservesTimeAcrossMonthStartGap() throws {
        let calendar = try calendar("Australia/Lord_Howe")
        let start = try date(calendar, 2023, 9, 10, hour: 2, minute: 15)
        let option = CustomRepeatDateOption.monthly(frequency: 1, option: .daysOfWeek(weekdayOrdinal: .second, weekday: .sunday))

        #expect(try calendar.nextDate(after: start, option: option) == date(calendar, 2023, 10, 8, hour: 2, minute: 15))
    }

    @Test(arguments: [8, 9, 10])
    func monthlyLastDayPreservesTimeAcrossMonthStartGap(month: Int) throws {
        let calendar = try calendar("Australia/Lord_Howe")
        let start = try date(calendar, 2023, month, 10, hour: 2, minute: 15)
        let lastDay = try #require(calendar.range(of: .day, in: .month, for: start)?.last)
        let expected = try date(calendar, 2023, month, lastDay, hour: 2, minute: 15)
        let option = CustomRepeatDateOption.monthly(frequency: 1, option: .daysOfMonth(days: [-1]))

        #expect(calendar.endOfMonth(for: start) == expected)
        #expect(calendar.nextDate(after: start, option: option) == expected)
        let nextMonth = try #require(calendar.date(byAdding: .month, value: 1, to: date(calendar, 2023, month, 1)))
        let nextLastDay = try #require(calendar.range(of: .day, in: .month, for: nextMonth)?.last)
        #expect(try calendar.nextDate(after: expected, option: option) == date(calendar, 2023, month + 1, nextLastDay, hour: 2, minute: 15))
    }

    @Test(arguments: [1, 3])
    func monthlyContinuesAfterSkippedDate(frequency: Int) throws {
        let calendar = try calendar("Pacific/Apia")
        let start = try date(calendar, 2011, 12 - frequency, 30)
        let option = CustomRepeatDateOption.monthly(frequency: frequency, option: .daysOfMonth(days: [30]))

        #expect(try calendar.nextDate(after: start, option: option) == date(calendar, 2012, frequency, 30))
    }

    @Test func monthlyConsidersOtherDaysWhenDateIsSkipped() throws {
        let calendar = try calendar("Pacific/Apia")
        let option = CustomRepeatDateOption.monthly(frequency: 1, option: .daysOfMonth(days: [30, 31]))

        #expect(try calendar.nextDate(after: date(calendar, 2011, 11, 30), option: option) == date(calendar, 2011, 12, 31))
    }

    @Test func monthlyRejectsNormalizedWeekday() throws {
        let calendar = try calendar("Pacific/Apia")
        let option = CustomRepeatDateOption.monthly(frequency: 1, option: .daysOfWeek(weekdayOrdinal: .last, weekday: .friday))

        #expect(try calendar.nextDate(after: date(calendar, 2011, 12, 1), option: option) == date(calendar, 2012, 1, 27))
    }

    @Test(arguments: [2017, 2018])
    func yearlyPreservesTimeAcrossYearStartGap(year: Int) throws {
        let calendar = try calendar("Africa/Sao_Tome")
        // January 1, 2018 skipped 01:15, but both June dates have that time.
        let start = try date(calendar, year, 6, 12, hour: 1, minute: 15)
        let expected = try date(calendar, year + 1, 6, 12, hour: 1, minute: 15)
        let option = CustomRepeatDateOption.yearly(frequency: 1, option: .daysOfYear(months: [6]))

        #expect(calendar.nextDate(after: start, option: option) == expected)
    }

    @Test func yearlyRejectsNormalizedWeekday() throws {
        let calendar = try calendar("Pacific/Apia")
        let option = CustomRepeatDateOption.yearly(frequency: 1, option: .daysOfWeek(months: [12], weekdayOrdinal: .last, weekday: .friday))

        #expect(try calendar.nextDate(after: date(calendar, 2011, 12, 1), option: option) == date(calendar, 2012, 12, 28))
    }
}
