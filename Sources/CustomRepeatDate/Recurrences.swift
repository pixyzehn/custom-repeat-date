import Foundation

public extension Calendar {
    /// Lazily generates the dates that match a rule anchored to the original start date.
    ///
    /// The start defines the first active period, the local time, and the day of the
    /// month for yearly rules that select months. It is included if it matches the rule.
    /// Weekly periods use this calendar's first weekday. Missing calendar days are
    /// skipped. If a daylight saving gap shifts an occurrence within its day, later
    /// occurrences still use the original local time.
    ///
    /// - Parameters:
    ///   - option: The custom repeat date option.
    ///   - start: The original start date, within years 1 through 9999 CE (UTC).
    ///   - range: An optional half-open range of results. It does not reset the schedule.
    /// - Returns: Dates in increasing order. Invalid inputs and non-Gregorian
    ///   calendars produce an empty sequence. Use a range or prefix to limit the results.
    func recurrences(
        of option: CustomRepeatDateOption,
        startingAt start: Date,
        in range: Range<Date>? = nil
    ) -> some Sequence<Date> {
        guard identifier == .gregorian, start.isSupportedRepeatDate, component(.era, from: start) == 1 else {
            return AnySequence<Date>([])
        }

        let limit = Date(timeIntervalSince1970: Date.repeatDateUpperLimit)
        let lowerBound = max(start, range?.lowerBound ?? start)
        let upperBound = min(limit, range?.upperBound ?? limit)
        guard lowerBound < upperBound else { return AnySequence<Date>([]) }

        // Step through civil dates in UTC, then resolve each date in the caller's
        // time zone. A skipped day or midnight cannot shift the period grid.
        var civilCalendar = self
        civilCalendar.timeZone = .gmt
        let startDayComponents = dateComponents([.era, .year, .month, .day], from: start)
        guard let startDayOfMonth = startDayComponents.day,
              let plan = RecurrencePlan(option: option, startDayOfMonth: startDayOfMonth) else {
            return AnySequence<Date>([])
        }
        let unit = plan.unit
        let interval = plan.interval

        // Pad the UTC search bounds to cover all possible local dates, even
        // when a clock change rolls the local date back into the previous day.
        let earliestDay = lowerBound.addingTimeInterval(-86_400)
        let latestDay = upperBound.addingTimeInterval(86_400)
        guard let startDay = civilCalendar.date(from: startDayComponents),
              let anchorPeriod = civilCalendar.dateInterval(of: unit, for: startDay)?.start,
              let lowerPeriod = civilCalendar.dateInterval(of: unit, for: earliestDay)?.start,
              let lastPeriod = civilCalendar.dateInterval(of: unit, for: latestDay)?.start,
              let distance = civilCalendar.dateComponents([unit], from: anchorPeriod, to: lowerPeriod).value(for: unit),
              let firstPeriod = civilCalendar.date(byAdding: unit, value: max(0, distance) / interval * interval, to: anchorPeriod) else {
            return AnySequence<Date>([])
        }

        let (wholeSecond, fraction) = start.repeatDateParts
        let startTime = dateComponents([.hour, .minute, .second], from: wholeSecond)
        return AnySequence {
            var period: Date? = firstPeriod
            var emptyPeriods = 0
            var occurrences = [Date]().makeIterator()

            return AnyIterator<Date> {
                while true {
                    if let occurrence = occurrences.next() { return occurrence }
                    guard let currentPeriod = period, currentPeriod <= lastPeriod else { return nil }
                    period = civilCalendar.date(byAdding: unit, value: interval, to: currentPeriod)

                    let dates = civilCalendar.recurrenceDays(in: currentPeriod, option: plan.option, startDayOfMonth: startDayOfMonth)
                    // Only count missing civil dates after the Gregorian cutover.
                    // Time zone gaps and range filtering do not repeat on this cycle.
                    if dates.isEmpty {
                        if civilCalendar.component(.year, from: currentPeriod) >= 1583 {
                            emptyPeriods += 1
                            if emptyPeriods == plan.emptyPeriodLimit {
                                period = nil
                                return nil
                            }
                        }
                        continue
                    }
                    emptyPeriods = 0
                    let matches = dates.compactMap { day -> Date? in
                        if day == startDay { return start }
                        guard civilCalendar.component(.era, from: day) == 1 else { return nil }
                        return fixedDayDate(
                            year: civilCalendar.component(.year, from: day),
                            month: civilCalendar.component(.month, from: day),
                            day: civilCalendar.component(.day, from: day),
                            timeComponents: startTime
                        )?.addingFractionalSecond(fraction)
                    }
                    occurrences = Set(matches.filter { lowerBound <= $0 && $0 < upperBound }).sorted().makeIterator()
                }
            }
        }
    }
}

private extension Calendar {
    // Work in UTC so adding a week counts actual civil days, including
    // across the jump from October 4 to October 15, 1582.
    func weekdayOrdinalDate(year: Int, month: Int, weekdayOrdinal: WeekdayOrdinal, weekday: Weekday) -> Date? {
        guard let first = date(from: DateComponents(year: year, month: month, day: 1)),
              let end = date(byAdding: .month, value: 1, to: first) else { return nil }

        let firstOffset = (weekday.rawValue - component(.weekday, from: first) + 7) % 7
        let dayCount = Int(end.timeIntervalSince(first) / 86_400)
        let week = weekdayOrdinal == .last ? (dayCount - 1 - firstOffset) / 7 : weekdayOrdinal.rawValue - 1
        let offset = firstOffset + week * 7
        guard offset < dayCount else { return nil }
        return date(byAdding: .day, value: offset, to: first)
    }

    func fixedDayDate(year: Int, month: Int, day: Int, timeComponents: DateComponents = DateComponents()) -> Date? {
        var components = timeComponents
        components.year = year
        components.month = month
        components.day = day
        guard let date = date(from: components) else { return nil }
        let resolved = dateComponents([.year, .month, .day], from: date)
        guard resolved.year == year, resolved.month == month, resolved.day == day else { return nil }
        return date
    }

    func recurrenceDays(in period: Date, option: CustomRepeatDateOption, startDayOfMonth: Int) -> [Date] {
        let year = component(.year, from: period)

        switch option {
        case .daily:
            return [period]
        case let .weekly(_, weekdays):
            return weekdays.compactMap { weekday in
                let offset = (weekday.rawValue - firstWeekday + 7) % 7
                return date(byAdding: .day, value: offset, to: period)
            }
        case let .monthly(_, .daysOfMonth(days)):
            let month = component(.month, from: period)
            let lastDay = range(of: .day, in: .month, for: period)?.last
            return days.compactMap { day in
                guard let day = day == CustomRepeatDateOption.MonthlyOption.lastDay ? lastDay : day else { return nil }
                return fixedDayDate(year: year, month: month, day: day)
            }
        case let .monthly(_, .daysOfWeek(ordinal, weekday)):
            let month = component(.month, from: period)
            return weekdayOrdinalDate(year: year, month: month, weekdayOrdinal: ordinal, weekday: weekday)
                .map { [$0] } ?? []
        case let .yearly(_, .daysOfYear(months)):
            return months.compactMap { month in
                fixedDayDate(year: year, month: month, day: startDayOfMonth)
            }
        case let .yearly(_, .daysOfWeek(months, ordinal, weekday)):
            return months.compactMap { month in
                weekdayOrdinalDate(year: year, month: month, weekdayOrdinal: ordinal, weekday: weekday)
            }
        }
    }
}

struct RecurrencePlan {
    let option: CustomRepeatDateOption
    let unit: Calendar.Component
    let interval: Int
    let emptyPeriodLimit: Int

    init?(option: CustomRepeatDateOption, startDayOfMonth: Int) {
        // Gregorian weekdays and leap days repeat every 400 years. For the
        // 30th and 31st, only the month matters. Count only reachable periods.
        let cycle: Int
        switch option {
        case let .daily(frequency):
            self.option = option
            unit = .day
            interval = frequency
            cycle = 1
        case let .weekly(frequency, weekdays) where !weekdays.isEmpty:
            self.option = .weekly(frequency: frequency, weekdays: Array(Set(weekdays)))
            unit = .weekOfYear
            interval = frequency
            cycle = 1
        case let .monthly(frequency, .daysOfMonth(days))
            where !days.isEmpty && days.allSatisfy({ 1 ... 31 ~= $0 || $0 == CustomRepeatDateOption.MonthlyOption.lastDay }):
            self.option = .monthly(frequency: frequency, option: .daysOfMonth(days: Array(Set(days))))
            unit = .month
            interval = frequency
            cycle = days.contains(29) ? 4800 : 12
        case let .monthly(frequency, .daysOfWeek):
            self.option = option
            unit = .month
            interval = frequency
            cycle = 4800
        case let .yearly(frequency, .daysOfYear(months)):
            guard !months.isEmpty, months.allSatisfy({ 1 ... 12 ~= $0 }) else { return nil }
            self.option = .yearly(frequency: frequency, option: .daysOfYear(months: Array(Set(months))))
            unit = .year
            interval = frequency
            cycle = startDayOfMonth == 29 ? 400 : 1
        case let .yearly(frequency, .daysOfWeek(months, ordinal, weekday)):
            guard !months.isEmpty, months.allSatisfy({ 1 ... 12 ~= $0 }) else { return nil }
            self.option = .yearly(frequency: frequency, option: .daysOfWeek(
                months: Array(Set(months)), weekdayOrdinal: ordinal, weekday: weekday
            ))
            unit = .year
            interval = frequency
            cycle = 400
        default:
            return nil
        }
        guard 1 ... 999 ~= interval else { return nil }
        emptyPeriodLimit = cycle / gcd(cycle, interval)
    }
}

private func gcd(_ lhs: Int, _ rhs: Int) -> Int {
    var a = lhs
    var b = rhs
    while b != 0 {
        let remainder = a % b
        a = b
        b = remainder
    }
    return a
}
