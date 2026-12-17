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
        if case let .daily(frequency) = option {
            guard identifier == .gregorian, date.isSupportedRepeatDate,
                  component(.era, from: date) == 1, 1 ... 999 ~= frequency else { return nil }

            // With a constant offset, a civil day is exactly 24 hours.
            let (start, fraction) = date.repeatDateParts
            let candidate = start.addingTimeInterval(Double(frequency) * 86_400)
            let zone = timeZone
            if zone.secondsFromGMT(for: start) == zone.secondsFromGMT(for: candidate),
               zone.nextDaylightSavingTimeTransition(after: start).map({ $0 > candidate }) ?? true {
                let result = candidate.addingFractionalSecond(fraction)
                return result.isSupportedRepeatDate ? result : nil
            }
        }

        // The sequence bounds searches by missing civil dates, so a skipped
        // local day cannot prematurely exhaust a monthly or yearly schedule.
        return recurrences(of: option, startingAt: date).first { $0 > date }
    }
}

extension Date {
    // Keep the exact fraction. Converting to integer nanoseconds can move an
    // occurrence across a range boundary when Date's precision changes.
    var repeatDateParts: (wholeSecond: Date, fraction: TimeInterval) {
        let seconds = timeIntervalSinceReferenceDate
        let wholeSecond = seconds.rounded(.down)
        return (Date(timeIntervalSinceReferenceDate: wholeSecond), seconds - wholeSecond)
    }

    // Date loses precision farther from its reference date. Keep a fraction that
    // rounds up to the next second within the intended second, even at midnight.
    func addingFractionalSecond(_ fraction: TimeInterval) -> Date {
        guard fraction > 0 else { return self }
        let seconds = timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: min(seconds + fraction, (seconds + 1).nextDown))
    }
}
