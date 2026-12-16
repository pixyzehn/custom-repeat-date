import Foundation

public extension Calendar {
    /// Computes the next date which matches a given option.
    /// Daily and weekly rules skip missing local days and times that would
    /// roll into another day, without shifting the repeat interval.
    ///
    /// - parameter date: The starting date, within years 1 through 9999 CE (UTC).
    /// - parameter option: The custom repeat date option.
    /// - returns: A later date within the supported range, or `nil` if no result
    ///   exists, the input is invalid, or the calendar is not Gregorian.
    func nextDate(after date: Date, option: CustomRepeatDateOption) -> Date? {
        guard identifier == .gregorian, date.isSupportedRepeatDate,
              component(.era, from: date) == 1 else {
            return nil
        }
        guard let result = nextRepeatDate(after: date, option: option),
              result.isSupportedRepeatDate, result > date else {
            return nil
        }
        return result
    }

    private func nextRepeatDate(after date: Date, option: CustomRepeatDateOption) -> Date? {
        switch option {
        case let .daily(frequency):
            guard 1 ... 999 ~= frequency else { return nil }

            // Keep the full fraction even when Date has sub-nanosecond precision.
            let seconds = date.timeIntervalSinceReferenceDate
            let wholeSecond = seconds.rounded(.down)
            let start = Date(timeIntervalSinceReferenceDate: wholeSecond)
            let candidate = start.addingTimeInterval(Double(frequency) * 86_400)
            // With a constant offset, a civil day is exactly 24 hours. Across
            // a clock change, let the sequence resolve or skip the target day.
            let zone = timeZone
            if zone.secondsFromGMT(for: start) == zone.secondsFromGMT(for: candidate),
               zone.nextDaylightSavingTimeTransition(after: start).map({ $0 > candidate }) ?? true {
                return candidate.addingFractionalSecond(seconds - wholeSecond)
            }
            return recurrences(of: option, startingAt: start).first { $0 > start }?
                .addingFractionalSecond(seconds - wholeSecond)

        case .weekly:
            // Step through civil weeks even when the time zone skips the first weekday.
            return recurrences(of: option, startingAt: date).first { $0 > date }

        case let .monthly(frequency, option):
            guard 1 ... 999 ~= frequency else {
                return nil
            }

            switch option {
            case let .daysOfMonth(days):
                let lastDay = CustomRepeatDateOption.MonthlyOption.lastDay
                guard !days.isEmpty, days.allSatisfy({ ($0 >= 1 && $0 <= 31) || $0 == lastDay }) else {
                    return nil
                }

                var result = [Date]()
                let timeComponents = dateComponents([.hour, .minute, .second, .nanosecond], from: date)
                let maxMonthIterations = 4800 / gcd(4800, frequency)
                guard let currentMonth = dateInterval(of: .month, for: date)?.start else {
                    return nil
                }

                for day in Set(days) {
                    var targetMonth = currentMonth
                    // Include this month, then search one complete Gregorian cycle.
                    for _ in 0 ... maxMonthIterations {
                        let targetDay = day == lastDay
                            ? range(of: .day, in: .month, for: targetMonth)?.last
                            : day
                        if let targetDay,
                           let matchingDate = fixedDayDate(
                               year: component(.year, from: targetMonth),
                               month: component(.month, from: targetMonth),
                               day: targetDay,
                               timeComponents: timeComponents
                           ), matchingDate > date {
                            result.append(matchingDate)
                            break
                        }

                        // Missing dates, including timezone-skipped days, must not
                        // terminate the recurrence or change its frequency.
                        guard let nextMonth = self.date(byAdding: .month, value: frequency, to: targetMonth),
                              nextMonth > targetMonth, nextMonth.isSupportedRepeatDate else {
                            break
                        }
                        targetMonth = nextMonth
                    }
                }

                return result.min()

            case let .daysOfWeek(weekdayOrdinal, weekday):
                var result = [Date]()
                let timeComponents = dateComponents([.hour, .minute, .second, .nanosecond], from: date)
                let year = component(.year, from: date)
                let month = component(.month, from: date)

                if let matchingDate = weekdayOrdinalDate(
                    year: year,
                    month: month,
                    timeComponents: timeComponents,
                    weekdayOrdinal: weekdayOrdinal,
                    weekday: weekday
                ),
                    matchingDate > date {
                    result.append(matchingDate)
                }

                let maxMonthIterations = 4800 / gcd(4800, frequency)
                guard let monthStart = startOfMonth(for: date),
                      var afterDate = advancing(.month, by: frequency, from: monthStart) else {
                    return result.min()
                }

                for _ in 0 ..< maxMonthIterations {
                    let targetYear = component(.year, from: afterDate)
                    let targetMonth = component(.month, from: afterDate)
                    if let matchingDate = weekdayOrdinalDate(
                        year: targetYear,
                        month: targetMonth,
                        timeComponents: timeComponents,
                        weekdayOrdinal: weekdayOrdinal,
                        weekday: weekday
                    ) {
                        result.append(matchingDate)
                        break
                    }

                    guard let next = advancing(.month, by: frequency, from: afterDate) else { break }
                    afterDate = next
                }

                return result.sorted().first
            }

        case let .yearly(frequency, option):
            guard 1 ... 999 ~= frequency else {
                return nil
            }

            switch option {
            case let .daysOfYear(months):
                guard !months.isEmpty, months.allSatisfy({ $0 >= 1 && $0 <= 12 }) else {
                    return nil
                }

                var result = [Date]()
                let year = component(.year, from: date)
                let day = component(.day, from: date)
                let timeComponents = dateComponents([.hour, .minute, .second, .nanosecond], from: date)
                let afterDate = startOfYear(for: date).flatMap { advancing(.year, by: frequency, from: $0) }
                let maxYearIterations = 400 / gcd(400, frequency)

                for month in Set(months).sorted() {
                    if let matchingDate = fixedDayDate(
                        year: year,
                        month: month,
                        day: day,
                        timeComponents: timeComponents
                    ),
                        matchingDate > date {
                        result.append(matchingDate)
                    }

                    guard var targetDate = afterDate else { continue }
                    for _ in 0 ..< maxYearIterations {
                        if let matchingDate = fixedDayDate(
                            year: component(.year, from: targetDate),
                            month: month,
                            day: day,
                            timeComponents: timeComponents
                        ) {
                            result.append(matchingDate)
                            break
                        }

                        guard let next = advancing(.year, by: frequency, from: targetDate) else { break }
                        targetDate = next
                    }
                }

                return result.sorted().first

            case let .daysOfWeek(months, weekdayOrdinal, weekday):
                guard !months.isEmpty, months.allSatisfy({ $0 >= 1 && $0 <= 12 }) else {
                    return nil
                }

                var result = [Date]()
                let timeComponents = dateComponents([.hour, .minute, .second, .nanosecond], from: date)
                let year = component(.year, from: date)
                let sortedMonths = Set(months).sorted()

                for month in sortedMonths {
                    if let matchingDate = weekdayOrdinalDate(
                        year: year,
                        month: month,
                        timeComponents: timeComponents,
                        weekdayOrdinal: weekdayOrdinal,
                        weekday: weekday
                    ),
                        matchingDate > date {
                        result.append(matchingDate)
                    }
                }

                let maxYearIterations = 400 / gcd(400, frequency)
                guard let yearStart = startOfYear(for: date),
                      let baseAfterDate = advancing(.year, by: frequency, from: yearStart) else {
                    return result.min()
                }

                for month in sortedMonths {
                    var afterDate = baseAfterDate
                    for _ in 0 ..< maxYearIterations {
                        let targetYear = component(.year, from: afterDate)
                        if let matchingDate = weekdayOrdinalDate(
                            year: targetYear,
                            month: month,
                            timeComponents: timeComponents,
                            weekdayOrdinal: weekdayOrdinal,
                            weekday: weekday
                        ) {
                            result.append(matchingDate)
                            break
                        }

                        guard let next = advancing(.year, by: frequency, from: afterDate) else { break }
                        afterDate = next
                    }
                }

                return result.sorted().first
            }
        }
    }

    private func advancing(_ component: Calendar.Component, by value: Int, from date: Date) -> Date? {
        guard let next = self.date(byAdding: component, value: value, to: date),
              next.isSupportedRepeatDate, next > date else {
            return nil
        }
        return next
    }

    internal func weekdayOrdinalDate(
        year: Int,
        month: Int,
        timeComponents: DateComponents,
        weekdayOrdinal: WeekdayOrdinal,
        weekday: Weekday
    ) -> Date? {
        var dateComponents = DateComponents()
        dateComponents.year = year
        dateComponents.month = month
        dateComponents.hour = timeComponents.hour
        dateComponents.minute = timeComponents.minute
        dateComponents.second = timeComponents.second
        dateComponents.weekdayOrdinal = weekdayOrdinal.rawValue
        dateComponents.weekday = weekday.rawValue

        guard let matchingDate = self.date(from: dateComponents) else {
            return nil
        }

        guard component(.year, from: matchingDate) == year,
              component(.month, from: matchingDate) == month,
              component(.weekday, from: matchingDate) == weekday.rawValue else {
            return nil
        }

        return matchingDate.addingFractionalSecond(Double(timeComponents.nanosecond ?? 0) / 1_000_000_000)
    }

    internal func fixedDayDate(
        year: Int,
        month: Int,
        day: Int,
        timeComponents: DateComponents
    ) -> Date? {
        var dateComponents = DateComponents()
        dateComponents.year = year
        dateComponents.month = month
        dateComponents.day = day
        dateComponents.hour = timeComponents.hour
        dateComponents.minute = timeComponents.minute
        dateComponents.second = timeComponents.second

        guard let date = self.date(from: dateComponents) else {
            return nil
        }

        let resolvedComponents = self.dateComponents([.year, .month, .day], from: date)
        guard resolvedComponents.year == dateComponents.year,
              resolvedComponents.month == dateComponents.month,
              resolvedComponents.day == dateComponents.day else {
            return nil
        }

        return date.addingFractionalSecond(Double(timeComponents.nanosecond ?? 0) / 1_000_000_000)
    }
}

private extension Date {
    // Date loses precision farther from its reference date. Keep a fraction that
    // rounds up to the next second within the intended second, even at midnight.
    func addingFractionalSecond(_ fraction: TimeInterval) -> Date {
        guard fraction > 0 else { return self }
        let seconds = timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: min(seconds + fraction, (seconds + 1).nextDown))
    }
}

func gcd(_ lhs: Int, _ rhs: Int) -> Int {
    var a = lhs
    var b = rhs
    while b != 0 {
        let remainder = a % b
        a = b
        b = remainder
    }
    return a
}
