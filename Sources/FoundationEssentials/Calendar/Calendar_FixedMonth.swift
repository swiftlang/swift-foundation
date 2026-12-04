//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//

#if !hasFeature(Embedded)

// One class for Coptic, the two Ethiopic calendars, Persian, Indian, the four Islamic calendars and the four Hindu solar calendars. `Arithmetic` holds the arithmetic of each. `Docs/Fixed_Month_Calendars.md` explains the rules.
internal final class _CalendarFixedMonth: _CalendarProtocol, Sendable {

    init(identifier: Calendar.Identifier, timeZone: TimeZone?, locale: Locale?, firstWeekday: Int?, minimumDaysInFirstWeek: Int?, gregorianStartDate: Date?) {
        let resolvedTimeZone: TimeZone = timeZone ?? .default
        guard let rules = Arithmetic(identifier: identifier, timeZone: resolvedTimeZone, locale: locale) else {
            preconditionFailure("_CalendarFixedMonth does not handle this identifier")
        }
        self.rules = rules
        self.identifier = identifier
        self.timeZone = resolvedTimeZone
        self.locale = locale
        _firstWeekday = _CalendarUtility.storedFirstWeekday(firstWeekday)
        _minimumDaysInFirstWeek = minimumDaysInFirstWeek.map(_CalendarUtility.clampedMinimumDaysInFirstWeek)
    }

    let identifier: Calendar.Identifier
    let rules: Arithmetic
    let locale: Locale?
    let timeZone: TimeZone

    let _firstWeekday: Int?
    var firstWeekday: Int {
        _CalendarUtility.resolveFirstWeekday(stored: _firstWeekday, locale: locale)
    }

    let _minimumDaysInFirstWeek: Int?
    var minimumDaysInFirstWeek: Int {
        _CalendarUtility.resolveMinimumDaysInFirstWeek(stored: _minimumDaysInFirstWeek, locale: locale)
    }

    func copy(changingLocale: Locale?, changingTimeZone: TimeZone?, changingFirstWeekday: Int?, changingMinimumDaysInFirstWeek: Int?) -> _CalendarProtocol {
        let args = _CalendarUtility.resolvedCopyArgs(
            currentTimeZone: timeZone, changingTimeZone: changingTimeZone,
            currentLocale: locale, changingLocale: changingLocale,
            currentFirstWeekday: _firstWeekday, changingFirstWeekday: changingFirstWeekday,
            currentMinimumDaysInFirstWeek: _minimumDaysInFirstWeek, changingMinimumDaysInFirstWeek: changingMinimumDaysInFirstWeek
        )
        return _CalendarFixedMonth(identifier: identifier, timeZone: args.timeZone, locale: args.locale, firstWeekday: args.firstWeekday, minimumDaysInFirstWeek: args.minimumDaysInFirstWeek, gregorianStartDate: nil)
    }

    // MARK: Helpers

    // The extended years that the class supports. The class resolves a date to a rata die first, so a year outside this range has no date.
    private static let extendedYearLimit = 5_000_000

    // The largest day number (rata die, day 1 is 0001-01-01) that the class handles, about 5.5 million years. It is above the last day of the supported years and below `Int32.max`.
    private static let rataDieLimit = 2_000_000_000

    private static func isSupported(extendedYear: Int) -> Bool {
        extendedYear >= -extendedYearLimit && extendedYear <= extendedYearLimit
    }

    // 0 for the first weekday of the week, up to 6.
    private func relativeWeekday(ofRataDie rataDie: Int) -> Int {
        _CalendarUtility.relativeWeekday(ofRataDie: rataDie, firstWeekday: firstWeekday)
    }

    private func relativeWeekday(of weekday: Int) -> Int {
        _CalendarUtility.relativeWeekday(of: weekday, firstWeekday: firstWeekday)
    }

    // The days from a day to the next first weekday, 0 if the day is one.
    private func daysToWeekStart(from rataDie: Int) -> Int {
        (7 - relativeWeekday(ofRataDie: rataDie)) % 7
    }

    // Moves a month number outside the range into the right year. Returns nil if the class does not support the year.
    private func carriedMonth(year: Int, month: Int) -> (year: Int, month: Int)? {
        guard let carry = _CalendarUtility.carriedMonth(month, monthsInYear: rules.monthsInYear) else { return nil }
        let (newYear, yearOverflow) = year.addingReportingOverflow(carry.yearsCarried)
        guard !yearOverflow, Self.isSupported(extendedYear: newYear) else { return nil }
        return (newYear, carry.month)
    }

    private func offset(_ rataDie: Int, by days: Int) -> Int? {
        let (sum, overflow) = rataDie.addingReportingOverflow(days)
        guard !overflow, sum > -Self.rataDieLimit, sum < Self.rataDieLimit else { return nil }
        return sum
    }

    // The first day of week 1 of a year that `.yearForWeekOfYear` counts.
    private func firstDayOfWeekYear(_ extendedYear: Int) -> Int {
        _CalendarUtility.firstDayOfWeekYear(yearStart: rules.startOfYear(extendedYear), firstWeekday: firstWeekday, minimumDaysInFirstWeek: minimumDaysInFirstWeek)
    }

    private struct DayFields {
        var rataDie: Int
        var secondsInDay: Double
        var year: Int
        var month: Int
        var day: Int
        var dayOfYear: Int
    }

    private func dayFields(for date: Date, in timeZone: TimeZone) -> DayFields {
        dayFields(localSeconds: date.timeIntervalSinceReferenceDate + Double(timeZone.secondsFromGMT(for: date)))
    }

    private func dayFields(localSeconds: Double) -> DayFields {
        let (rataDie, secondsInDay): (Int, Double) = _CalendarUtility.rataDieAndSecondsInDay(localSeconds: localSeconds)
        let fields = rules.fields(rataDie: rataDie)
        return DayFields(rataDie: rataDie, secondsInDay: secondsInDay, year: fields.year, month: fields.month, day: fields.day, dayOfYear: fields.dayOfYear)
    }

    // The `.yearForWeekOfYear` of a day and the week number inside it.
    private func weekYearAndWeek(rataDie: Int, year: Int) -> (weekYear: Int, week: Int) {
        _CalendarUtility.weekYearAndWeek(rataDie: rataDie, year: year) { firstDayOfWeekYear($0) }
    }

    // MARK: Range

    func minimumRange(of component: Calendar.Component) -> Range<Int>? {
        switch component {
        case .era: return rules.eraRange
        case .year: return rules.yearRange
        case .month: return 1..<rules.monthsInYear + 1
        case .day: return rules.minimumDayRange
        case .hour: return 0..<24
        case .minute: return 0..<60
        case .second: return 0..<60
        case .weekday: return 1..<8
        case .weekdayOrdinal: return rules.minimumWeekdayOrdinalRange
        case .quarter: return 1..<5
        case .weekOfMonth: return 1..<(rules.minimumDayRange.upperBound + 6 - minimumDaysInFirstWeek) / 7 + 1
        case .weekOfYear: return 1..<rules.yearLengths.lowerBound / 7 + 1
        case .yearForWeekOfYear: return rules.firstYearForWeekOfYear..<Self.extendedYearLimit + 1
        case .nanosecond: return 0..<1_000_000_000
        case .isLeapMonth: return 0..<1
        case .isRepeatedDay: return 0..<1
        case .dayOfYear: return 1..<rules.yearLengths.lowerBound + 1
        case .calendar, .timeZone:
            return nil
        }
    }

    func maximumRange(of component: Calendar.Component) -> Range<Int>? {
        switch component {
        case .day: return rules.maximumDayRange
        case .weekdayOrdinal: return rules.maximumWeekdayOrdinalRange
        case .weekOfMonth: return (minimumDaysInFirstWeek == 1 ? 1 : 0)..<(rules.maximumDayRange.upperBound + 12 - minimumDaysInFirstWeek) / 7 + 1
        case .weekOfYear: return 1..<rules.yearLengths.upperBound / 7 + 2
        case .dayOfYear: return 1..<rules.yearLengths.upperBound + 1
        default: return minimumRange(of: component)
        }
    }

    func range(of smaller: Calendar.Component, in larger: Calendar.Component, for date: Date) -> Range<Int>? {
        if larger == .calendar || larger == .timeZone || larger == .weekdayOrdinal || larger == .nanosecond { return nil }
        if let notLarger = _CalendarUtility.unitsNotLarger(than: smaller) {
            return notLarger.contains(Calendar.ComponentSet(single: larger)) ? nil : maximumRange(of: smaller)
        }
        let fields = dayFields(for: date, in: timeZone)
        switch (smaller, larger) {
        case (.month, .year):
            return 1..<rules.monthsInYear + 1
        case (.day, .month):
            return 1..<rules.daysInMonth(year: fields.year, month: fields.month) + 1
        case (.day, .year), (.dayOfYear, .year):
            return 1..<rules.daysInYear(fields.year) + 1
        case (.month, .quarter):
            let quarter = rules.quarter(ofMonth: fields.month)
            return rules.firstMonth(ofQuarter: quarter)..<rules.lastMonth(ofQuarter: quarter) + 1
        case (.day, .quarter):
            let bounds = rules.quarterBounds(year: fields.year, quarter: rules.quarter(ofMonth: fields.month))
            return 1..<bounds.end - bounds.start + 1
        case (.day, .weekOfMonth):
            // The days of the month that this week covers. A week can start before or end after the month, so clip both ends.
            let monthLength = rules.daysInMonth(year: fields.year, month: fields.month)
            let weekStart = fields.rataDie - relativeWeekday(ofRataDie: fields.rataDie)
            let monthStart = fields.rataDie - fields.day + 1
            let firstDay = max(1, weekStart - monthStart + 1)
            let lastDay = min(monthLength, weekStart - monthStart + 7)
            return firstDay..<lastDay + 1
        default:
            break
        }
        // The other pairs follow one rule for each larger unit. Most count the smaller unit at the two ends of the larger one.
        switch larger {
        case .era:
            switch smaller {
            case .year, .quarter, .month, .weekOfYear, .weekOfMonth, .day: return maximumRange(of: smaller)
            case .weekdayOrdinal: return maximumRange(of: .day).map { 1..<($0.upperBound + 5) / 7 + 1 }
            default: return nil
            }
        case .year:
            switch smaller {
            case .quarter, .weekOfYear: return _CalendarUtility.rangeAtEnds(of: smaller, in: larger, counting: larger, for: date, in: self)
            case .weekOfMonth, .weekdayOrdinal: return _CalendarUtility.rangeOverMonths(of: smaller, in: larger, for: date, in: self)
            default: return nil
            }
        case .yearForWeekOfYear:
            switch smaller {
            case .quarter, .month, .weekOfYear: return _CalendarUtility.rangeAtEnds(of: smaller, in: larger, counting: larger, for: date, in: self)
            case .day, .weekdayOrdinal: return _CalendarUtility.rangeOverMonths(of: smaller, in: larger, for: date, in: self)
            default: return nil
            }
        case .quarter:
            switch smaller {
            case .weekOfYear: return _CalendarUtility.rangeAtEnds(of: smaller, in: larger, counting: .year, for: date, in: self)
            case .weekOfMonth, .weekdayOrdinal: return _CalendarUtility.rangeOverMonths(of: smaller, in: larger, for: date, in: self)
            default: return nil
            }
        case .month:
            switch smaller {
            case .weekOfYear: return _CalendarUtility.rangeAtEnds(of: smaller, in: larger, counting: .year, for: date, in: self)
            case .weekOfMonth, .weekdayOrdinal: return _CalendarUtility.rangeAtEnds(of: smaller, in: larger, counting: larger, for: date, in: self)
            default: return nil
            }
        default:
            return nil
        }
    }

    // MARK: Ordinality

    func ordinality(of smaller: Calendar.Component, in larger: Calendar.Component, for date: Date) -> Int? {
        let fields = dayFields(for: date, in: timeZone)
        switch (smaller, larger) {
        case (.hour, _), (.minute, _), (.second, _), (.nanosecond, _):
            return _CalendarUtility.timeOrdinality(of: smaller, in: larger, secondsInDay: fields.secondsInDay, date: date) { ordinality(of: .day, in: $0, for: date) }
        case (.day, .era), (.day, .year), (.dayOfYear, .year), (.day, .yearForWeekOfYear), (.day, .month):
            return startRataDie(of: larger, fields: fields, date: date).map { fields.rataDie - $0 + 1 }
        case (.day, .quarter):
            // The quarter counts elapsed 24 hour blocks from its start, so a change of the offset inside it moves the count.
            guard let interval = dateInterval(of: .quarter, for: date) else { return nil }
            return Int((date.timeIntervalSince(interval.start) / Double(Calendar._secondsInDay)).rounded(.down)) + 1
        case (.month, .year):
            return fields.month
        case (.quarter, .year):
            return rules.quarter(ofMonth: fields.month)
        case (.month, .quarter):
            return fields.month - rules.firstMonth(ofQuarter: rules.quarter(ofMonth: fields.month)) + 1
        case (.year, .era):
            return rules.eraAndYear(extendedYear: fields.year).year
        case (.yearForWeekOfYear, .era):
            return weekYearAndWeek(rataDie: fields.rataDie, year: fields.year).weekYear
        case (.quarter, .era):
            return 4 * (rules.eraAndYear(extendedYear: fields.year).year - 1) + rules.quarter(ofMonth: fields.month)
        case (.month, .era):
            guard let start = startRataDie(of: .era, fields: fields, date: date) else { return nil }
            let first = rules.fields(rataDie: start)
            return (fields.year - first.year) * rules.monthsInYear + fields.month - first.month + (fields.day < first.day ? 0 : 1)
        case (.weekOfYear, .year):
            return _CalendarUtility.weekNumber(desiredDay: fields.dayOfYear, dayOfPeriod: fields.dayOfYear, weekday: _CalendarUtility.weekday(ofRataDie: fields.rataDie), firstWeekday: firstWeekday, minimumDaysInFirstWeek: minimumDaysInFirstWeek)
        case (.weekOfYear, .yearForWeekOfYear):
            return weekYearAndWeek(rataDie: fields.rataDie, year: fields.year).week
        case (.weekOfMonth, .month):
            return _CalendarUtility.weekNumber(desiredDay: fields.day, dayOfPeriod: fields.day, weekday: _CalendarUtility.weekday(ofRataDie: fields.rataDie), firstWeekday: firstWeekday, minimumDaysInFirstWeek: minimumDaysInFirstWeek)
        case (.weekOfYear, .era), (.weekOfMonth, .era):
            // The first week of the era is the week that holds its first day, if enough of it belongs to the era.
            guard let start = startRataDie(of: .era, fields: fields, date: date) else { return nil }
            let daysBeforeWeek = daysToWeekStart(from: start)
            let firstWeekStart = start + daysBeforeWeek - (minimumDaysInFirstWeek <= daysBeforeWeek ? 7 : 0)
            return _CalendarUtility.floorDiv(fields.rataDie - firstWeekStart, 7) + 1
        case (.weekOfYear, .quarter), (.weekOfMonth, .quarter):
            // The week numbers of the year, counted from the first week that starts in the quarter.
            guard let start = startRataDie(of: .quarter, fields: fields, date: date) else { return nil }
            let daysBeforeWeek = daysToWeekStart(from: start)
            let firstWeekStart = start + daysBeforeWeek
            let firstDayOfYear = firstWeekStart - rules.startOfYear(fields.year) + 1
            let firstWeek = _CalendarUtility.weekNumber(desiredDay: firstDayOfYear, dayOfPeriod: firstDayOfYear, weekday: _CalendarUtility.weekday(ofRataDie: firstWeekStart), firstWeekday: firstWeekday, minimumDaysInFirstWeek: minimumDaysInFirstWeek) - (minimumDaysInFirstWeek <= daysBeforeWeek ? 1 : 0)
            return _CalendarUtility.weekNumber(desiredDay: fields.dayOfYear, dayOfPeriod: fields.dayOfYear, weekday: _CalendarUtility.weekday(ofRataDie: fields.rataDie), firstWeekday: firstWeekday, minimumDaysInFirstWeek: minimumDaysInFirstWeek) - firstWeek + 1
        case (.day, .weekOfYear), (.day, .weekOfMonth), (.weekday, .weekOfYear), (.weekday, .weekOfMonth):
            // Position of the day inside its week, counting from firstWeekday.
            return relativeWeekday(ofRataDie: fields.rataDie) + 1
        case (.weekday, _), (.weekdayOrdinal, _):
            // The count of that weekday since the start of the larger unit.
            return startRataDie(of: larger, fields: fields, date: date).map { (fields.rataDie - $0) / 7 + 1 }
        default:
            return nil
        }
    }

    // The first day of the unit that holds the day. Units that start in the middle of a day have none.
    private func startRataDie(of larger: Calendar.Component, fields: DayFields, date: Date) -> Int? {
        switch larger {
        case .era:
            if let startYear = rules.eraStartYear(extendedYear: fields.year) { return rules.startOfYear(startYear) }
            // Coptic era 0 has no first day. Its interval starts a fixed distance before era 1, and the days count as whole elapsed days from that moment.
            guard rules == .coptic, let interval = eraInterval(extendedYear: fields.year, in: timeZone) else { return nil }
            return fields.rataDie - Int((date.timeIntervalSince(interval.start) / Double(Calendar._secondsInDay)).rounded(.down))
        case .year: return rules.startOfYear(fields.year)
        case .yearForWeekOfYear: return firstDayOfWeekYear(weekYearAndWeek(rataDie: fields.rataDie, year: fields.year).weekYear)
        case .quarter: return rules.quarterBounds(year: fields.year, quarter: rules.quarter(ofMonth: fields.month)).start
        case .month: return fields.rataDie - fields.day + 1
        default: return nil
        }
    }

    // MARK: Date intervals

    func dateInterval(of component: Calendar.Component, for date: Date) -> DateInterval? {
        let timeZone = self.timeZone
        let fields = dayFields(for: date, in: timeZone)

        switch component {
        case .era:
            return eraInterval(extendedYear: fields.year, in: timeZone)
        case .year:
            return _CalendarUtility.interval(fromRataDie: rules.startOfYear(fields.year), toRataDie: rules.startOfYear(fields.year + 1), in: timeZone)
        case .yearForWeekOfYear:
            // The year that owns a week, which can differ from the calendar year at either end of a year.
            let (weekYear, _) = weekYearAndWeek(rataDie: fields.rataDie, year: fields.year)
            return _CalendarUtility.interval(fromRataDie: firstDayOfWeekYear(weekYear), toRataDie: firstDayOfWeekYear(weekYear + 1), in: timeZone)
        case .quarter:
            let bounds = rules.quarterBounds(year: fields.year, quarter: rules.quarter(ofMonth: fields.month))
            return _CalendarUtility.interval(fromRataDie: bounds.start, toRataDie: bounds.end, in: timeZone)
        case .month:
            let monthStart = fields.rataDie - fields.day + 1
            return _CalendarUtility.interval(fromRataDie: monthStart, toRataDie: monthStart + rules.daysInMonth(year: fields.year, month: fields.month), in: timeZone)
        case .weekOfYear, .weekOfMonth:
            let weekStart = fields.rataDie - relativeWeekday(ofRataDie: fields.rataDie)
            return _CalendarUtility.interval(fromRataDie: weekStart, toRataDie: weekStart + 7, in: timeZone)
        case .day, .weekday, .weekdayOrdinal, .dayOfYear:
            return _CalendarUtility.interval(fromRataDie: fields.rataDie, toRataDie: fields.rataDie + 1, in: timeZone)
        case .hour, .minute, .second, .nanosecond:
            return _CalendarUtility.timeUnitInterval(of: component, for: date, in: timeZone)
        case .isLeapMonth, .isRepeatedDay, .calendar, .timeZone:
            return nil
        }
    }

    // An era runs for the longest interval Foundation allows, from the first day of year 1. Era 0 ends where era 1 starts.
    private func eraInterval(extendedYear: Int, in timeZone: TimeZone) -> DateInterval? {
        let (era, _) = rules.eraAndYear(extendedYear: extendedYear)
        let duration = Calendar._maxDateIntervalDuration
        switch rules {
        case .coptic, .ethiopicAmeteMihret:
            let secondEraStart = _CalendarUtility.localMidnight(rataDie: rules.startOfYear(1), in: timeZone)
            if era == 1 {
                return DateInterval(start: secondEraStart, duration: duration)
            }
            if rules == .coptic {
                return DateInterval(start: secondEraStart - duration, end: secondEraStart)
            }
            // The era before the first one starts on the first day of the Amete Alem calendar.
            let firstEraStart = _CalendarUtility.localMidnight(rataDie: rules.startOfYear(1 - rules.ameteAlemOffset), in: timeZone)
            return DateInterval(start: firstEraStart, end: secondEraStart)
        case .ethiopicAmeteAlem:
            return DateInterval(start: _CalendarUtility.localMidnight(rataDie: rules.startOfYear(1), in: timeZone), duration: duration)
        case .persian, .indian, .islamicCivil, .islamicTabular, .islamicUmmAlQura, .islamic, .hinduSolar:
            guard extendedYear >= 1 else { return nil }
            return DateInterval(start: _CalendarUtility.localMidnight(rataDie: rules.startOfYear(1), in: timeZone), duration: duration)
        }
    }

    // MARK: Date and components

    private func rataDie(from components: DateComponents) -> Int? {
        let form = _CalendarUtility.DateForm(components)

        // The `.yearForWeekOfYear` of a week-based form is an extended year. Every other form takes its year from the era and the year.
        let extendedYear: Int
        if case .weekOfYear = form, let weekYear = components.yearForWeekOfYear {
            extendedYear = weekYear
        } else if let year = rules.extendedYear(era: components.era, year: components.year) {
            extendedYear = year
        } else {
            return nil
        }
        guard Self.isSupported(extendedYear: extendedYear) else { return nil }

        // The month that the components name, its first day, and the position of that day in the week.
        func namedMonth() -> (year: Int, month: Int, start: Int, startOffset: Int)? {
            guard let (year, month) = carriedMonth(year: extendedYear, month: components.month ?? 1) else { return nil }
            let start = rules.rataDie(year: year, month: month, day: 1)
            return (year, month, start, relativeWeekday(ofRataDie: start))
        }
        func weekdayOffset(_ weekday: Int?) -> Int { weekday.map { relativeWeekday(of: $0) } ?? 0 }

        switch form {
        case .day(let day):
            guard let (year, month) = carriedMonth(year: extendedYear, month: components.month ?? 1) else { return nil }
            let dayValue = day ?? 1
            guard dayValue > -Self.rataDieLimit, dayValue < Self.rataDieLimit else { return nil }
            return offset(rules.rataDie(year: year, month: month, day: 1), by: dayValue - 1)

        case .weekdayOrdinal(let ordinal, let weekday):
            guard ordinal.magnitude <= _CalendarUtility.fieldLimit, let month = namedMonth() else { return nil }
            let day = _CalendarUtility.dayOfMonth(weekdayOrdinal: ordinal, weekdayOffset: weekdayOffset(weekday), monthStartOffset: month.startOffset, monthLength: rules.daysInMonth(year: month.year, month: month.month))
            return offset(month.start, by: day - 1)

        case .weekOfYear(let week, let weekday):
            // A `.yearForWeekOfYear` without a `.weekOfYear` means week 0.
            let weekValue = week ?? 0
            guard weekValue.magnitude <= _CalendarUtility.fieldLimit else { return nil }
            return offset(firstDayOfWeekYear(extendedYear), by: weekdayOffset(weekday) + (weekValue - 1) * 7)

        case .weekOfMonth(let week, let weekday):
            guard week.magnitude <= _CalendarUtility.fieldLimit, let month = namedMonth() else { return nil }
            let day = _CalendarUtility.dayOfMonth(weekOfMonth: week, weekdayOffset: weekdayOffset(weekday), monthStartOffset: month.startOffset, minimumDaysInFirstWeek: minimumDaysInFirstWeek)
            return offset(month.start, by: day - 1)

        case .dayOfYear(let dayOfYear):
            guard dayOfYear > -Self.rataDieLimit, dayOfYear < Self.rataDieLimit else { return nil }
            return offset(rules.startOfYear(extendedYear), by: dayOfYear - 1)
        }
    }

    func date(from components: DateComponents) -> Date? {
        let secondsInDay = _CalendarUtility.secondsInDay(of: components)
        let timeZone = components.timeZone ?? self.timeZone
        guard let resolvedDay = rataDie(from: components) else { return nil }
        return _CalendarUtility.utcDate(fromRataDie: resolvedDay, secondsInDay: secondsInDay, in: timeZone, repeatedTimePolicy: .former, skippedTimePolicy: .former)
    }

    func dateComponents(_ components: Calendar.ComponentSet, from date: Date, in timeZone: TimeZone) -> DateComponents {
        let localSeconds = date.timeIntervalSinceReferenceDate + Double(timeZone.secondsFromGMT(for: date))
        let fields = dayFields(localSeconds: localSeconds)
        let secondsInDay = fields.secondsInDay

        var result = DateComponents()

        if components.contains(.era) || components.contains(.year) {
            let (era, year) = rules.eraAndYear(extendedYear: fields.year)
            if components.contains(.era) { result.era = era }
            if components.contains(.year) { result.year = year }
        }
        if components.contains(.month) { result.month = fields.month }
        if components.contains(.day) { result.day = fields.day }
        if components.contains(.dayOfYear) { result.dayOfYear = fields.dayOfYear }
        // None of these calendars has a leap month, but `isLeapMonth` still has a value when the caller asks for a month.
        if components.contains(.month) || components.contains(.isLeapMonth) {
            result.isLeapMonth = false
        }

        _CalendarUtility.setTimeFields(components, secondsInDay: secondsInDay, localSeconds: localSeconds, in: &result)

        if components.contains(.weekday) {
            result.weekday = _CalendarUtility.weekday(ofRataDie: fields.rataDie)
        }

        if components.contains(.timeZone) {
            result.timeZone = timeZone
        }

        if components.contains(.weekdayOrdinal) {
            result.weekdayOrdinal = (fields.day - 1) / 7 + 1
        }
        if components.contains(.weekOfMonth) {
            result.weekOfMonth = _CalendarUtility.weekNumber(desiredDay: fields.day, dayOfPeriod: fields.day, weekday: _CalendarUtility.weekday(ofRataDie: fields.rataDie), firstWeekday: firstWeekday, minimumDaysInFirstWeek: minimumDaysInFirstWeek)
        }
        if components.contains(.weekOfYear) || components.contains(.yearForWeekOfYear) {
            let (weekYear, week) = weekYearAndWeek(rataDie: fields.rataDie, year: fields.year)
            if components.contains(.weekOfYear) { result.weekOfYear = week }
            if components.contains(.yearForWeekOfYear) { result.yearForWeekOfYear = weekYear }
        }

        // The quarter is always 0 here, as in every other calendar.
        if components.contains(.quarter) {
            result.quarter = 0
        }

        return result
    }

    func dateComponents(_ components: Calendar.ComponentSet, from date: Date) -> DateComponents {
        dateComponents(components, from: date, in: self.timeZone)
    }

    // MARK: Adding

    func date(byAdding components: DateComponents, to date: Date, wrappingComponents: Bool) -> Date? {
        if wrappingComponents {
            return self.date(rollingBy: components, from: date)
        }

        var result = date
        let timeZone = self.timeZone

        let yearsToAdd = components.year ?? 0
        let monthsToAdd = components.month ?? 0

        if yearsToAdd != 0 {
            let fields = dayFields(for: result, in: timeZone)
            let (newYear, overflow) = fields.year.addingReportingOverflow(yearsToAdd)
            guard !overflow, Self.isSupported(extendedYear: newYear) else { return nil }
            result = rebuilt(year: newYear, month: fields.month, day: fields.day, secondsInDay: fields.secondsInDay, forward: yearsToAdd > 0, in: timeZone)
        }

        // Moves by whole years of `.yearForWeekOfYear`, after the years and before the months. The distance is the sum of the week counts in between.
        if let weekYears = components.yearForWeekOfYear, weekYears != 0 {
            let fields = dayFields(for: result, in: timeZone)
            let (weekYear, _) = weekYearAndWeek(rataDie: fields.rataDie, year: fields.year)
            let (target, overflow) = weekYear.addingReportingOverflow(weekYears)
            guard !overflow, Self.isSupported(extendedYear: target) else { return nil }
            guard let moved = _CalendarUtility.date(byAddingDays: firstDayOfWeekYear(target) - firstDayOfWeekYear(weekYear), to: result, in: timeZone) else { return nil }
            result = moved
        }

        if monthsToAdd != 0 {
            let fields = dayFields(for: result, in: timeZone)
            let (newMonth, overflow) = fields.month.addingReportingOverflow(monthsToAdd)
            guard !overflow, let (year, month) = carriedMonth(year: fields.year, month: newMonth) else { return nil }
            result = rebuilt(year: year, month: month, day: fields.day, secondsInDay: fields.secondsInDay, forward: monthsToAdd > 0, in: timeZone)
        }

        guard let daysToAdd = _CalendarUtility.dayCount(of: components) else { return nil }

        if daysToAdd != 0 {
            guard let moved = _CalendarUtility.date(byAddingDays: daysToAdd, to: result, in: timeZone) else { return nil }
            result = moved
        }

        return _CalendarUtility.adding(timeUnitsOf: components, to: result)
    }

    // The day of a month that is too short for it moves to the last day of the month.
    private func rebuilt(year: Int, month: Int, day: Int, secondsInDay: Double, forward: Bool, in timeZone: TimeZone) -> Date {
        let clampedDay = min(day, rules.daysInMonth(year: year, month: month))
        return _CalendarUtility.utcDate(fromRataDie: rules.rataDie(year: year, month: month, day: clampedDay), secondsInDay: secondsInDay, in: timeZone, repeatedTimePolicy: forward ? .former : .latter, skippedTimePolicy: .former)
    }

    // Each field wraps inside the larger field that holds it. The fields go from the largest to the smallest, as in a plain add.
    private func date(rollingBy components: DateComponents, from date: Date) -> Date? {
        var result = date
        func roll(_ field: Calendar.Component, _ amount: Int?) -> Bool {
            guard let amount, amount != 0 else { return true }
            guard let newDate = rolled(field, by: amount, from: result) else { return false }
            result = newDate
            return true
        }
        guard roll(.year, components.year),
              roll(.yearForWeekOfYear, components.yearForWeekOfYear),
              roll(.month, components.month),
              roll(.weekOfYear, components.weekOfYear),
              roll(.weekOfMonth, components.weekOfMonth),
              roll(.weekdayOrdinal, components.weekdayOrdinal),
              roll(.day, components.day),
              roll(.dayOfYear, components.dayOfYear),
              roll(.weekday, components.weekday),
              roll(.hour, components.hour),
              roll(.minute, components.minute),
              roll(.second, components.second) else { return nil }
        if let nanoseconds = components.nanosecond, nanoseconds != 0 { result += Double(nanoseconds) / 1_000_000_000 }
        return result
    }

    private func rolled(_ field: Calendar.Component, by amount: Int, from date: Date) -> Date? {
        let timeZone = self.timeZone
        let fields = dayFields(for: date, in: timeZone)

        func dateAt(rataDie: Int) -> Date {
            _CalendarUtility.utcDate(fromRataDie: rataDie, secondsInDay: fields.secondsInDay, in: timeZone, repeatedTimePolicy: amount > 0 ? .former : .latter, skippedTimePolicy: .former)
        }

        // Rolls of the day of the year and of the weekday count elapsed days.
        func elapsed(days: Int) -> Date { _CalendarUtility.moved(date, byElapsedDays: days, forward: amount > 0, in: timeZone) }

        switch field {
        case .year:
            // Years stay in their era and stop at the first year. The years of the era before the first one count backward in a calendar that has such an era.
            let (era, displayedYear) = rules.eraAndYear(extendedYear: fields.year)
            let (step, negationOverflow) = (era == 0 && rules.yearsCountBackwardInEraZero) ? 0.subtractingReportingOverflow(amount) : (amount, false)
            let (sum, overflow) = displayedYear.addingReportingOverflow(step)
            guard !negationOverflow, !overflow else { return nil }
            var newYear = sum
            if era > 0 || newYear >= 1 {
                if newYear < 1 { newYear = 1 }
            } else if era == 0 && rules.yearsCountBackwardInEraZero {
                newYear = 1
            }
            guard let extendedYear = rules.extendedYear(era: era, year: newYear), Self.isSupported(extendedYear: extendedYear) else { return nil }
            return rebuilt(year: extendedYear, month: fields.month, day: fields.day, secondsInDay: fields.secondsInDay, forward: amount > 0, in: timeZone)

        case .yearForWeekOfYear:
            // The roll adds to `.yearForWeekOfYear`. In an era after 0 it stops at 1, as the roll of `.year` stops at year 1.
            var components = DateComponents()
            components.yearForWeekOfYear = amount
            if rules.eraAndYear(extendedYear: fields.year).era > 0 {
                components.yearForWeekOfYear = max(amount, 1 - weekYearAndWeek(rataDie: fields.rataDie, year: fields.year).weekYear)
            }
            return self.date(byAdding: components, to: date, wrappingComponents: false)

        case .month:
            let newMonth = _CalendarUtility.wrapped(fields.month - 1, by: amount, count: rules.monthsInYear) + 1
            return rebuilt(year: fields.year, month: newMonth, day: fields.day, secondsInDay: fields.secondsInDay, forward: amount > 0, in: timeZone)

        case .day:
            let monthLength = rules.daysInMonth(year: fields.year, month: fields.month)
            let newDay = _CalendarUtility.wrapped(fields.day - 1, by: amount, count: monthLength) + 1
            return dateAt(rataDie: fields.rataDie - fields.day + newDay)

        case .dayOfYear, .weekday, .weekdayOrdinal:
            let days = _CalendarUtility.daysToRoll(field, by: amount, weekdayOffset: relativeWeekday(ofRataDie: fields.rataDie), dayOfMonth: fields.day, monthLength: rules.daysInMonth(year: fields.year, month: fields.month), dayOfYear: fields.dayOfYear, yearLength: rules.daysInYear(fields.year))
            return days.map { elapsed(days: $0) }

        case .weekOfMonth:
            // A short month whose only week does not count has no weeks to roll over.
            let monthLength = rules.daysInMonth(year: fields.year, month: fields.month)
            guard let newDay = _CalendarUtility.rolledWeekPosition(fields.day, length: monthLength, weekdayOffset: relativeWeekday(ofRataDie: fields.rataDie), by: amount, minimumDaysInFirstWeek: minimumDaysInFirstWeek) else { return nil }
            return dateAt(rataDie: fields.rataDie - fields.day + newDay)

        case .weekOfYear:
            let yearLength = rules.daysInYear(fields.year)
            guard let newDayOfYear = _CalendarUtility.rolledWeekPosition(fields.dayOfYear, length: yearLength, weekdayOffset: relativeWeekday(ofRataDie: fields.rataDie), by: amount, minimumDaysInFirstWeek: minimumDaysInFirstWeek) else { return nil }
            return dateAt(rataDie: fields.rataDie - fields.dayOfYear + newDayOfYear)

        case .hour, .minute, .second:
            return _CalendarUtility.rolledTimeUnit(field, by: amount, from: date, in: timeZone)

        case .era, .quarter, .nanosecond, .calendar, .timeZone, .isLeapMonth, .isRepeatedDay:
            return date
        }
    }

    // MARK: Difference

    func dateComponents(_ components: Calendar.ComponentSet, from start: Date, to end: Date) -> DateComponents {
        _CalendarUtility.dateComponents(components, from: start, to: end, in: self, era: { start, end in
            // Only the count of eras. The start date does not move into the era of the end date.
            let startEra = rules.eraAndYear(extendedYear: dayFields(for: start, in: timeZone).year).era
            let endEra = rules.eraAndYear(extendedYear: dayFields(for: end, in: timeZone).year).era
            return (endEra - startEra, start)
        })
    }
}

// MARK: - Arithmetic of each calendar

extension _CalendarFixedMonth {
    /// The arithmetic of one calendar. Every function works on the extended year, which counts years across all eras.
    /// A rata die is the number of days since 0001-01-01, where that day is day 1.
    enum Arithmetic: Sendable, Equatable {
        case coptic
        case ethiopicAmeteMihret
        case ethiopicAmeteAlem
        case persian
        case indian
        case islamicCivil
        case islamicTabular
        case islamicUmmAlQura
        case islamic
        // The Hindu solar calendars take their months from the sun, so they depend on the observer's location.
        case hinduSolar(HinduSolar.Kind, _CalendarLocation)

        init?(identifier: Calendar.Identifier, timeZone: TimeZone, locale: Locale?) {
            switch identifier {
            case .coptic: self = .coptic
            case .ethiopicAmeteMihret: self = .ethiopicAmeteMihret
            case .ethiopicAmeteAlem: self = .ethiopicAmeteAlem
            case .persian: self = .persian
            case .indian: self = .indian
            case .islamicCivil: self = .islamicCivil
            case .islamicTabular: self = .islamicTabular
            case .islamicUmmAlQura: self = .islamicUmmAlQura
            case .islamic: self = .islamic
            case .tamil: self = .hinduSolar(.tamil, HinduSolar.location(timeZone: timeZone, locale: locale))
            case .bangla: self = .hinduSolar(.bangla, HinduSolar.location(timeZone: timeZone, locale: locale))
            case .odia: self = .hinduSolar(.odia, HinduSolar.location(timeZone: timeZone, locale: locale))
            case .malayalam: self = .hinduSolar(.malayalam, HinduSolar.location(timeZone: timeZone, locale: locale))
            default: return nil
            }
        }

        var monthsInYear: Int {
            switch self {
            case .coptic, .ethiopicAmeteMihret, .ethiopicAmeteAlem: return 13
            case .persian, .indian, .islamicCivil, .islamicTabular, .islamicUmmAlQura, .islamic, .hinduSolar: return 12
            }
        }

        // MARK: Ranges

        var eraRange: Range<Int> {
            switch self {
            case .coptic, .ethiopicAmeteMihret: return 0..<2
            case .ethiopicAmeteAlem, .persian, .indian, .islamicCivil, .islamicTabular, .islamicUmmAlQura, .islamic, .hinduSolar: return 0..<1
            }
        }

        var yearRange: Range<Int> {
            switch self {
            case .coptic, .ethiopicAmeteMihret, .ethiopicAmeteAlem, .islamicCivil, .islamicTabular, .islamicUmmAlQura, .islamic: return 1..<_CalendarFixedMonth.extendedYearLimit + 1
            case .persian, .indian, .hinduSolar: return -_CalendarFixedMonth.extendedYearLimit..<_CalendarFixedMonth.extendedYearLimit + 1
            }
        }

        var firstYearForWeekOfYear: Int {
            switch self {
            case .coptic, .ethiopicAmeteMihret, .ethiopicAmeteAlem, .persian, .indian, .hinduSolar: return -_CalendarFixedMonth.extendedYearLimit
            case .islamicCivil, .islamicTabular, .islamicUmmAlQura, .islamic: return 1
            }
        }

        // `.islamic` has a few years of 353 days. It keeps 354...355, the values that these calendars always reported.
        var yearLengths: ClosedRange<Int> {
            switch self {
            case .coptic, .ethiopicAmeteMihret, .ethiopicAmeteAlem, .persian, .indian, .hinduSolar: return 365...366
            case .islamicCivil, .islamicTabular, .islamicUmmAlQura, .islamic: return 354...355
            }
        }

        var minimumDayRange: Range<Int> {
            switch self {
            case .coptic, .ethiopicAmeteMihret, .ethiopicAmeteAlem: return 1..<6
            case .persian, .islamicCivil, .islamicTabular, .islamicUmmAlQura, .islamic, .hinduSolar: return 1..<30
            case .indian: return 1..<31
            }
        }

        // The Islamic months have at most 30 days. `maximumRange(of: .day)` keeps 31, the value that these calendars always reported, so that callers see no change.
        var maximumDayRange: Range<Int> {
            switch self {
            case .coptic, .ethiopicAmeteMihret, .ethiopicAmeteAlem: return 1..<31
            case .persian, .indian, .islamicCivil, .islamicTabular, .islamicUmmAlQura, .islamic: return 1..<32
            case .hinduSolar: return 1..<33
            }
        }

        var minimumWeekdayOrdinalRange: Range<Int> {
            switch self {
            case .coptic, .ethiopicAmeteMihret, .ethiopicAmeteAlem: return -1..<2
            case .persian: return 1..<6
            case .indian, .islamicCivil, .islamicTabular, .islamicUmmAlQura, .islamic, .hinduSolar: return -1..<6
            }
        }

        var maximumWeekdayOrdinalRange: Range<Int> {
            switch self {
            case .coptic, .ethiopicAmeteMihret, .ethiopicAmeteAlem: return -1..<6
            case .persian: return 1..<6
            case .indian, .islamicCivil, .islamicTabular, .islamicUmmAlQura, .islamic, .hinduSolar: return -1..<6
            }
        }

        // MARK: Eras

        // The difference between the years of the Amete Alem calendar and the years of the Amete Mihret calendar.
        var ameteAlemOffset: Int { 5500 }

        // Whether the years of era 0 count backward, so that year 1 of era 0 is the year before year 1 of era 1.
        var yearsCountBackwardInEraZero: Bool { self == .coptic }

        func eraAndYear(extendedYear: Int) -> (era: Int, year: Int) {
            switch self {
            case .coptic:
                return extendedYear > 0 ? (1, extendedYear) : (0, 1 - extendedYear)
            case .ethiopicAmeteMihret:
                return extendedYear > 0 ? (1, extendedYear) : (0, extendedYear + ameteAlemOffset)
            case .ethiopicAmeteAlem, .persian, .indian, .islamicCivil, .islamicTabular, .islamicUmmAlQura, .islamic, .hinduSolar:
                return (0, extendedYear)
            }
        }

        // The extended year for an era and a year. A missing era is the current one, a missing year is year 1. Returns nil for an era that the calendar does not have.
        func extendedYear(era: Int?, year: Int?) -> Int? {
            let year = year ?? 1
            switch self {
            case .coptic:
                switch era ?? 1 {
                case 1: return year
                case 0:
                    let (result, overflow) = 1.subtractingReportingOverflow(year)
                    return overflow ? nil : result
                default: return nil
                }
            case .ethiopicAmeteMihret:
                if (era ?? 1) == 1 { return year }
                let (result, overflow) = year.subtractingReportingOverflow(ameteAlemOffset)
                return overflow ? nil : result
            case .ethiopicAmeteAlem, .persian, .indian, .islamicCivil, .islamicTabular, .islamicUmmAlQura, .islamic, .hinduSolar:
                return year
            }
        }

        // MARK: Quarters

        // The last quarter takes the thirteenth month of the Coptic and Ethiopic calendars.
        func quarter(ofMonth month: Int) -> Int { min((month - 1) / 3, 3) + 1 }
        func firstMonth(ofQuarter quarter: Int) -> Int { 3 * (quarter - 1) + 1 }
        func lastMonth(ofQuarter quarter: Int) -> Int { quarter == 4 ? monthsInYear : 3 * quarter }

        // The first day of a quarter and the first day after it.
        func quarterBounds(year: Int, quarter: Int) -> (start: Int, end: Int) {
            let yearStart = startOfYear(year)
            return (yearStart + daysBeforeMonth(year: year, month: firstMonth(ofQuarter: quarter)), yearStart + daysBeforeMonth(year: year, month: lastMonth(ofQuarter: quarter) + 1))
        }

        // MARK: Years and months

        // The rata die of the first day of year 0 of the Coptic and Ethiopic calendars, and of year 1 of the Islamic calendars.
        // Islamic tabular starts one day earlier than civil, on Thursday 15 July 622 (Julian).
        private var epochRataDie: Int {
            switch self {
            case .coptic: return 103_240
            case .ethiopicAmeteMihret: return 2_431
            case .ethiopicAmeteAlem: return -2_006_444
            case .persian, .indian, .hinduSolar: return 0
            case .islamicCivil, .islamicUmmAlQura, .islamic: return 227_015
            case .islamicTabular: return 227_014
            }
        }

        // The rata die of the first day of the year.
        func startOfYear(_ year: Int) -> Int {
            switch self {
            case .coptic, .ethiopicAmeteMihret, .ethiopicAmeteAlem:
                return epochRataDie + 365 * year + _CalendarUtility.floorDiv(year, 4)
            case .islamicCivil, .islamicTabular:
                return epochRataDie + 354 * (year - 1) + _CalendarUtility.floorDiv(11 * year + 3, 30)
            case .islamicUmmAlQura:
                guard let entry = tableEntry(year) else { return Self.islamicCivil.startOfYear(year) }
                return epochRataDie + Self.tableYearStart(year, entry)
            case .islamic:
                return epochRataDie + Self.islamicMonthStart(12 * (year - 1))
            case .persian:
                // Each year in the correction table is one day shorter than the 33 year rule says. The year after it starts one day earlier.
                func isCorrected(_ year: Int) -> Bool {
                    let table = Self.persianCorrectedYears
                    guard year >= Int(table[0]), year <= Int(table[table.count - 1]) else { return false }
                    var low = 0
                    var high = table.count - 1
                    while low <= high {
                        let middle = (low + high) / 2
                        let value = Int(table[middle])
                        if value == year { return true }
                        if value < year { low = middle + 1 } else { high = middle - 1 }
                    }
                    return false
                }
                let corrected = isCorrected(year - 1)
                return 226_895 + 365 * (year - 1) + _CalendarUtility.floorDiv(8 * year + 21, 33) - (corrected ? 1 : 0)
            case .indian:
                let gregorianYear = year + 78
                return _CalendarAstronomy.gregorianRataDie(gregorianYear, 3, _CalendarGregorian.isLeapYear(gregorianYear) ? 21 : 22)
            case .hinduSolar(let kind, let location):
                return HinduSolar.monthStart(month: 1, year: year, kind, at: location)
            }
        }

        func daysInYear(_ year: Int) -> Int {
            startOfYear(year + 1) - startOfYear(year)
        }

        func daysInMonth(year: Int, month: Int) -> Int {
            switch self {
            case .coptic, .ethiopicAmeteMihret, .ethiopicAmeteAlem:
                return month < 13 ? 30 : daysInYear(year) - 360
            case .persian:
                if month <= 6 { return 31 }
                return month <= 11 ? 30 : daysInYear(year) - 336
            case .indian:
                if month == 1 { return _CalendarGregorian.isLeapYear(year + 78) ? 31 : 30 }
                return month <= 6 ? 31 : 30
            case .islamicCivil, .islamicTabular:
                // The months have 30 and 29 days in turn, so the first 11 months have 325 days. The last month has 30 days in a leap year.
                if month == 12 { return daysInYear(year) - 325 }
                return month % 2 == 1 ? 30 : 29
            case .islamicUmmAlQura:
                guard let entry = tableEntry(year) else { return Self.islamicCivil.daysInMonth(year: year, month: month) }
                return 29 + Int((entry >> (month - 1)) & 1)
            case .islamic:
                let monthIndex = 12 * (year - 1) + month - 1
                return Self.islamicMonthStart(monthIndex + 1) - Self.islamicMonthStart(monthIndex)
            case .hinduSolar(let kind, let location):
                let next = month == 12 ? HinduSolar.monthStart(month: 1, year: year + 1, kind, at: location) : HinduSolar.monthStart(month: month + 1, year: year, kind, at: location)
                return next - HinduSolar.monthStart(month: month, year: year, kind, at: location)
            }
        }

        // The number of days in the year before the month. The month after the last one stands for the end of the year.
        func daysBeforeMonth(year: Int, month: Int) -> Int {
            if month > monthsInYear { return daysInYear(year) }
            switch self {
            case .coptic, .ethiopicAmeteMihret, .ethiopicAmeteAlem:
                return 30 * (month - 1)
            case .persian:
                return Self.persianDaysBeforeMonth[month - 1]
            case .indian:
                if month == 1 { return 0 }
                let firstMonthLength = daysInMonth(year: year, month: 1)
                return firstMonthLength + 31 * (min(month, 7) - 2) + (month >= 8 ? 30 * (month - 7) : 0)
            case .islamicCivil, .islamicTabular:
                return (59 * (month - 1) + 1) / 2
            case .islamicUmmAlQura:
                guard let entry = tableEntry(year) else { return Self.islamicCivil.daysBeforeMonth(year: year, month: month) }
                return Self.tableDaysBeforeMonth(month, entry)
            case .islamic:
                return Self.islamicMonthStart(12 * (year - 1) + month - 1) - Self.islamicMonthStart(12 * (year - 1))
            case .hinduSolar(let kind, let location):
                return HinduSolar.monthStart(month: month, year: year, kind, at: location) - startOfYear(year)
            }
        }

        func rataDie(year: Int, month: Int, day: Int) -> Int {
            startOfYear(year) + daysBeforeMonth(year: year, month: month) + day - 1
        }

        // The year that starts the era, or nil for Coptic era 0, which has no first year, and for the days before year 1 of Persian, Indian and the Islamic calendars.
        func eraStartYear(extendedYear: Int) -> Int? {
            let (era, _) = eraAndYear(extendedYear: extendedYear)
            switch self {
            case .coptic: return era == 1 ? 1 : nil
            case .ethiopicAmeteMihret: return era == 1 ? 1 : 1 - ameteAlemOffset
            case .ethiopicAmeteAlem: return 1
            case .persian, .indian, .islamicCivil, .islamicTabular, .islamicUmmAlQura, .islamic, .hinduSolar: return extendedYear >= 1 ? 1 : nil
            }
        }

        // The year, month, day and day of the year of a rata die.
        func fields(rataDie: Int) -> (year: Int, month: Int, day: Int, dayOfYear: Int) {
            switch self {
            case .coptic, .ethiopicAmeteMihret, .ethiopicAmeteAlem:
                // Four years make a cycle of 1461 days. Within a cycle, the last year is the long one.
                let days = rataDie - epochRataDie
                let cycle = _CalendarUtility.floorDiv(days, 1461)
                let dayOfCycle = days - cycle * 1461
                let year = 4 * cycle + (dayOfCycle / 365 - dayOfCycle / 1460)
                let dayIndex = dayOfCycle == 1460 ? 365 : dayOfCycle % 365
                return (year, dayIndex / 30 + 1, dayIndex % 30 + 1, dayIndex + 1)
            case .persian:
                // The average length of 33 years (12,053 days) gives the year. Near a year start it can be one year off, so the two loops step to the year that holds the day.
                var year = Int(_CalendarUtility.floorDiv(Int64(rataDie - 226_895) * 33 + 3, 12_053)) + 1
                while rataDie < startOfYear(year) { year -= 1 }
                while rataDie >= startOfYear(year + 1) { year += 1 }
                let dayIndex = rataDie - startOfYear(year)
                let monthIndex = dayIndex < 216 ? dayIndex / 31 : (dayIndex - 6) / 30
                return (year, monthIndex + 1, dayIndex - Self.persianDaysBeforeMonth[monthIndex] + 1, dayIndex + 1)
            case .indian:
                // The year starts in March of the Gregorian year that is 78 years later.
                var year = _CalendarAstronomy.gregorianYear(ofRataDie: rataDie) - 78
                if rataDie < startOfYear(year) { year -= 1 }
                let dayIndex = rataDie - startOfYear(year)
                let firstMonthLength = daysInMonth(year: year, month: 1)
                if dayIndex < firstMonthLength { return (year, 1, dayIndex + 1, dayIndex + 1) }
                var remainder = dayIndex - firstMonthLength
                if remainder < 31 * 5 { return (year, remainder / 31 + 2, remainder % 31 + 1, dayIndex + 1) }
                remainder -= 31 * 5
                return (year, remainder / 30 + 7, remainder % 30 + 1, dayIndex + 1)
            case .islamic:
                // The mean month gives the month that holds the day or the month before it.
                let days = rataDie - epochRataDie
                var monthIndex = Int((Double(days) / _CalendarAstronomy.SimpleMoon.meanDaysBetweenNewMoons).rounded(.down))
                while Self.islamicMonthStart(monthIndex + 1) <= days { monthIndex += 1 }
                let year = _CalendarUtility.floorDiv(monthIndex, 12) + 1
                return (year, monthIndex - 12 * (year - 1) + 1, days - Self.islamicMonthStart(monthIndex) + 1, days - Self.islamicMonthStart(12 * (year - 1)) + 1)
            case .islamicCivil, .islamicTabular, .islamicUmmAlQura:
                var year = Int(_CalendarUtility.floorDiv(Int64(rataDie - epochRataDie) * 30 + 10_646, 10_631))
                while rataDie < startOfYear(year) { year -= 1 }
                while rataDie >= startOfYear(year + 1) { year += 1 }
                let dayIndex = rataDie - startOfYear(year)
                if self == .islamicUmmAlQura, tableEntry(year) != nil {
                    var month = 1
                    while month < 12, dayIndex >= daysBeforeMonth(year: year, month: month + 1) { month += 1 }
                    return (year, month, dayIndex - daysBeforeMonth(year: year, month: month) + 1, dayIndex + 1)
                }
                let monthIndex = min(2 * dayIndex / 59, 11)
                return (year, monthIndex + 1, dayIndex - daysBeforeMonth(year: year, month: monthIndex + 1) + 1, dayIndex + 1)
            case .hinduSolar(let kind, let location):
                let fields = HinduSolar.fields(ofDay: rataDie, kind, at: location)
                return (fields.year, fields.month, fields.day, rataDie - startOfYear(fields.year) + 1)
            }
        }

        private static let persianDaysBeforeMonth = [0, 31, 62, 93, 124, 155, 186, 216, 246, 276, 306, 336]

        // The Persian years where the 33 year rule puts a leap day too early. Sorted, for a binary search.
        private static let persianCorrectedYears: [Int16] = [
            1502, 1601, 1634, 1667, 1700, 1733, 1766, 1799, 1832, 1865, 1898, 1931, 1964, 1997, 2030, 2059,
            2063, 2096, 2129, 2158, 2162, 2191, 2195, 2224, 2228, 2257, 2261, 2290, 2294, 2323, 2327, 2356,
            2360, 2389, 2393, 2422, 2426, 2455, 2459, 2488, 2492, 2521, 2525, 2554, 2558, 2587, 2591, 2620,
            2624, 2653, 2657, 2686, 2690, 2719, 2723, 2748, 2752, 2756, 2781, 2785, 2789, 2818, 2822, 2847,
            2851, 2855, 2880, 2884, 2888, 2913, 2917, 2921, 2946, 2950, 2954, 2979, 2983, 2987,
        ]

        // The Umm al-Qura years 1300 to 1600 AH, one entry for each year. The values are the month lengths and year starts of the ICU table, packed into 16 bits.
        // Bits 0 to 11 are months 1 to 12, 1 for 30 days and 0 for 29. Bits 13 to 15 are the days between the mean year start and the first day of the year, and bit 12 makes them negative.
        private static let ummAlQuraTable: InlineArray<301, UInt16> = [
            0x0555, 0x02AB, 0x3937, 0x02B6, 0x0576, 0x036C, 0x0B55, 0x2AAA, // 1300-1307
            0x0956, 0x049E, 0x095D, 0x02BA, 0x05B5, 0x03AA, 0x0B4B, 0x2A96, // 1308-1315
            0x052E, 0x02AD, 0x056D, 0x0B5A, 0x2752, 0x0F25, 0x2E8A, 0x2D16, // 1316-1323
            0x0A56, 0x0AB5, 0x26B4, 0x0DA9, 0x2B92, 0x2B25, 0x064B, 0x0A9B, // 1324-1331
            0x035A, 0x06D9, 0x25D4, 0x0DA5, 0x2D4A, 0x2A95, 0x0536, 0x0975, // 1332-1339
            0x22F4, 0x06E9, 0x26D4, 0x06A9, 0x0535, 0x025D, 0x34BD, 0x09BA, // 1340-1347
            0x23B4, 0x0B69, 0x2B2A, 0x0A55, 0x04AD, 0x0A5D, 0x02DA, 0x06D9, // 1348-1355
            0x2EAA, 0x2E94, 0x2D2A, 0x2C56, 0x04AE, 0x0A6D, 0x056A, 0x0D55, // 1356-1363
            0x2D4A, 0x0A93, 0x052B, 0x0A5B, 0x053A, 0x06B5, 0x2EA9, 0x2D52, // 1364-1371
            0x2D29, 0x0A55, 0x04AD, 0x056D, 0x0AEA, 0x26E4, 0x2ED1, 0x2DA2, // 1372-1379
            0x2AAA, 0x095A, 0x02DA, 0x05B9, 0x0BB2, 0x2764, 0x26C9, 0x0555, // 1380-1387
            0x02AB, 0x04DB, 0x0ABA, 0x25B4, 0x0DA9, 0x2D52, 0x2AA5, 0x092D, // 1388-1395
            0x026D, 0x08ED, 0x02DA, 0x0AD5, 0x2AA5, 0x0A4B, 0x0497, 0x3937, // 1396-1403
            0x02B6, 0x0975, 0x0D69, 0x2D52, 0x2C95, 0x092B, 0x025B, 0x34DB, // 1404-1411
            0x09D5, 0x25D2, 0x0DA5, 0x2D4A, 0x2A95, 0x054D, 0x0AAD, 0x23AA, // 1412-1419
            0x0BD2, 0x2BC4, 0x0B89, 0x0A95, 0x052D, 0x35AD, 0x0B6A, 0x26D4, // 1420-1427
            0x0DC9, 0x2D92, 0x2AA6, 0x0956, 0x02AE, 0x356D, 0x036A, 0x0B55, // 1428-1435
            0x0AAA, 0x094D, 0x049D, 0x395D, 0x02BA, 0x35B5, 0x05AA, 0x0D55, // 1436-1443
            0x0A9A, 0x092E, 0x026E, 0x355D, 0x0ADA, 0x26D4, 0x06A5, 0x0B27, // 1444-1451
            0x0A4D, 0x04AD, 0x056D, 0x0B5A, 0x2754, 0x2F49, 0x2E92, 0x2D26, // 1452-1459
            0x2A56, 0x0356, 0x06B5, 0x0BAA, 0x2B92, 0x2B25, 0x068B, 0x0A9B, // 1460-1467
            0x255A, 0x0ADA, 0x25B4, 0x0DA9, 0x2B52, 0x2A9A, 0x0536, 0x0276, // 1468-1475
            0x0575, 0x0AF2, 0x26D4, 0x26A9, 0x0555, 0x02AD, 0x34BD, 0x09BA, // 1476-1483
            0x2574, 0x0B69, 0x2B52, 0x2A95, 0x052D, 0x0A5D, 0x24DA, 0x0AD9, // 1484-1491
            0x26B2, 0x0E95, 0x2E2A, 0x2C96, 0x092E, 0x0AAD, 0x256A, 0x0D65, // 1492-1499
            0x2D4A, 0x0D15, 0x062B, 0x0C5B, 0x053A, 0x06B5, 0x2DB2, 0x2D64, // 1500-1507
            0x2D29, 0x2A55, 0x04AD, 0x096D, 0x0AEA, 0x26E8, 0x2ED1, 0x2DA4, // 1508-1515
            0x2D4A, 0x2A6A, 0x02DA, 0x05B9, 0x2B72, 0x2B68, 0x26D1, 0x0655, // 1516-1523
            0x04AB, 0x095B, 0x02BA, 0x05B5, 0x2DA9, 0x2D52, 0x2CA6, 0x094E, // 1524-1531
            0x046E, 0x095D, 0x04DA, 0x0AD5, 0x2AAA, 0x0A4D, 0x049B, 0x0937, // 1532-1539
            0x04B6, 0x0975, 0x0D6A, 0x2D52, 0x2AA5, 0x094B, 0x02AB, 0x055B, // 1540-1547
            0x0AD9, 0x25D2, 0x2DC5, 0x2D92, 0x2B25, 0x0555, 0x0AB5, 0x25B4, // 1548-1555
            0x0BA9, 0x27A2, 0x2745, 0x0593, 0x0AAB, 0x04D6, 0x09D6, 0x25D2, // 1556-1563
            0x0BA5, 0x2B4A, 0x2A95, 0x04AD, 0x015D, 0x02DD, 0x09DA, 0x25B4, // 1564-1571
            0x05A9, 0x052D, 0x025B, 0x38B7, 0x0176, 0x056D, 0x0B6A, 0x2ACA, // 1572-1579
            0x2A96, 0x052B, 0x015B, 0x32BB, 0x05B6, 0x2DAA, 0x2B94, 0x2D46, // 1580-1587
            0x2A8D, 0x052D, 0x0A9D, 0x055A, 0x0755, 0x2749, 0x0F13, 0x2E4A, // 1588-1595
            0x2A96, 0x0556, 0x06B5, 0x2BAA, 0x2B94, // 1596-1600
        ]

        // The `.islamic` years 1300 to 1600 AH in the format of `ummAlQuraTable`, with the month starts that `islamicMonthStartFromMoon` gives. Common dates then need no moon computation.
        private static let islamicTable: InlineArray<301, UInt16> = [
            0x354B, 0x3C97, 0x392E, 0x326E, 0x356D, 0x3AEA, 0x06D2, 0x06A5, // 1300-1307
            0x352D, 0x325B, 0x34BB, 0x39BA, 0x03B4, 0x3BA9, 0x0B52, 0x0AA5, // 1308-1315
            0x352D, 0x396D, 0x02EA, 0x36E9, 0x0ED2, 0x0EA4, 0x0D4A, 0x0A96, // 1316-1323
            0x3536, 0x3AB5, 0x0DAA, 0x0BA4, 0x0B49, 0x0A93, 0x352B, 0x3A57, // 1324-1331
            0x34BA, 0x3AB5, 0x05AA, 0x3D55, 0x0D2A, 0x0A56, 0x34AE, 0x395D, // 1332-1339
            0x02EC, 0x36D9, 0x06AA, 0x3555, 0x34AB, 0x395B, 0x32BA, 0x3575, // 1340-1347
            0x0BB2, 0x0764, 0x0749, 0x3655, 0x32AB, 0x355B, 0x3ADA, 0x06D4, // 1348-1355
            0x0EC9, 0x0E92, 0x0D25, 0x0A4D, 0x32AD, 0x356D, 0x3B6A, 0x0B52, // 1356-1363
            0x0AA5, 0x3A4B, 0x3497, 0x3937, 0x32B6, 0x3575, 0x0D6A, 0x0D52, // 1364-1371
            0x0A96, 0x392D, 0x325D, 0x34DD, 0x3ADA, 0x05D4, 0x0DA9, 0x0D52, // 1372-1379
            0x0AAA, 0x34B6, 0x39B6, 0x0374, 0x3769, 0x0752, 0x06A5, 0x354B, // 1380-1387
            0x3A9B, 0x055A, 0x3AD5, 0x0DD2, 0x0DA4, 0x0D49, 0x0A95, 0x352D, // 1388-1395
            0x3A5D, 0x055A, 0x3AD5, 0x06CA, 0x0695, 0x352B, 0x3257, 0x54AF, // 1396-1403
            0x3976, 0x036C, 0x3B55, 0x0AAA, 0x0A55, 0x34AD, 0x395D, 0x32DA, // 1404-1411
            0x35D9, 0x0DB2, 0x0BA4, 0x0B4A, 0x0A55, 0x32B5, 0x3575, 0x0B6A, // 1412-1419
            0x0764, 0x0F49, 0x0E92, 0x0D2A, 0x0A56, 0x32B6, 0x35B5, 0x0DA9, // 1420-1427
            0x0D92, 0x0D25, 0x0A4B, 0x349B, 0x395B, 0x32DA, 0x36B5, 0x06A9, // 1428-1435
            0x3D53, 0x0C96, 0x092E, 0x326E, 0x356D, 0x3AEA, 0x06D4, 0x06A9, // 1436-1443
            0x3555, 0x32AB, 0x34DB, 0x39BA, 0x05B4, 0x0BA9, 0x0B52, 0x0AA5, // 1444-1451
            0x3555, 0x3AAD, 0x056A, 0x3AE9, 0x06D2, 0x0EA5, 0x0D4A, 0x0C96, // 1452-1459
            0x052E, 0x3AAD, 0x056A, 0x3B65, 0x0B4A, 0x0A95, 0x392B, 0x325B, // 1460-1467
            0x34BB, 0x3AB6, 0x05AC, 0x3D55, 0x0D2A, 0x0A56, 0x34AE, 0x396E, // 1468-1475
            0x02EC, 0x36E9, 0x06D2, 0x05A5, 0x3D2B, 0x095A, 0x32BA, 0x35B5, // 1476-1483
            0x0BB2, 0x07A4, 0x0749, 0x0695, 0x352B, 0x395B, 0x02DA, 0x36D5, // 1484-1491
            0x0EC9, 0x0E92, 0x0D25, 0x0A4D, 0x34AD, 0x396D, 0x056A, 0x3B55, // 1492-1499
            0x0AA9, 0x3A4B, 0x349B, 0x3937, 0x32B6, 0x3575, 0x0D6A, 0x0B54, // 1500-1507
            0x0AAA, 0x0955, 0x32AD, 0x34DD, 0x3ADA, 0x05D4, 0x0DA9, 0x0D52, // 1508-1515
            0x0AAA, 0x0556, 0x3AB5, 0x0574, 0x0B69, 0x0752, 0x0725, 0x364B, // 1516-1523
            0x3AAB, 0x0556, 0x3AD5, 0x05B2, 0x0DA5, 0x0D4A, 0x0D15, 0x3A2D, // 1524-1531
            0x325D, 0x355B, 0x3ADA, 0x06D2, 0x06A5, 0x352B, 0x3257, 0x38B7, // 1532-1539
            0x3176, 0x3575, 0x3B69, 0x0AD2, 0x0A95, 0x352D, 0x395D, 0x02DA, // 1540-1547
            0x35DA, 0x0DD4, 0x2BA8, 0x0B4A, 0x0A95, 0x3535, 0x39AD, 0x0B6A, // 1548-1555
            0x0764, 0x0F51, 0x2EA2, 0x0D4A, 0x0A56, 0x34B6, 0x3AB5, 0x0DAA, // 1556-1563
            0x0D94, 0x0D45, 0x0A8D, 0x34AB, 0x395B, 0x04BA, 0x3AB5, 0x05AA, // 1564-1571
            0x3D55, 0x0CAA, 0x0A56, 0x32AE, 0x356D, 0x0AEC, 0x06D4, 0x06AA, // 1572-1579
            0x0555, 0x32AB, 0x355B, 0x32BA, 0x35B5, 0x0BB1, 0x0BA2, 0x0B29, // 1580-1587
            0x0655, 0x32AB, 0x356B, 0x3AEA, 0x06D4, 0x0EA5, 0x0E8A, 0x0D16, // 1588-1595
            0x0A4E, 0x32AD, 0x356D, 0x0B69, 0x0B52, // 1596-1600
        ]

        // The first day of a month of `.islamic`, in days from 1 Muharram AH 1 of the civil calendar. The months count from 0 at that day.
        private static func islamicMonthStart(_ monthIndex: Int) -> Int {
            let year = _CalendarUtility.floorDiv(monthIndex, 12) + 1
            guard let entry = Self.islamic.tableEntry(year) else { return islamicMonthStartFromMoon(monthIndex) }
            return tableYearStart(year, entry) + tableDaysBeforeMonth(monthIndex - 12 * (year - 1) + 1, entry)
        }

        // The same day, from the moon. The guess at 00:00 UTC lies a little after the new moon. We step back while the moon is past it, and the month starts the day after.
        static func islamicMonthStartFromMoon(_ monthIndex: Int) -> Int {
            let hijraMilliseconds = -42_521_587_200_000.0
            let dayMilliseconds = 86_400_000.0
            var time = hijraMilliseconds + (Double(monthIndex) * _CalendarAstronomy.SimpleMoon.meanDaysBetweenNewMoons).rounded(.down) * dayMilliseconds
            repeat { time -= dayMilliseconds } while _CalendarAstronomy.SimpleMoon.angleFromSun(atMillisecondsSince1970: time) >= 0
            return Int(((time - hijraMilliseconds) / dayMilliseconds).rounded(.down)) + 1
        }

        private func tableEntry(_ year: Int) -> UInt16? {
            guard year >= 1300 && year <= 1600 else { return nil }
            switch self {
            case .islamicUmmAlQura: return Self.ummAlQuraTable[year - 1300]
            case .islamic: return Self.islamicTable[year - 1300]
            default: return nil
            }
        }

        // The days from 1 Muharram AH 1 of the civil calendar to the first day of a table year: the mean year start, moved by the shift in the entry.
        private static func tableYearStart(_ year: Int, _ entry: UInt16) -> Int {
            let shift = Int(entry >> 13)
            return _CalendarUtility.floorDiv(10_631 * (year - 1), 30) + (entry & 0x1000 == 0 ? shift : -shift)
        }

        private static func tableDaysBeforeMonth(_ month: Int, _ entry: UInt16) -> Int {
            29 * (month - 1) + (entry & UInt16((1 << (month - 1)) - 1)).nonzeroBitCount
        }
    }
}


extension _CalendarFixedMonth {
    // The rules of the Hindu solar calendars (Tamil, Bangla, Odia, Malayalam): which civil day starts a month, and the year, month and day of a civil day.
    // A month is the time the sun spends in one sidereal sign. It starts on the civil day whose critical time comes after the sankranti, the moment when the sun enters the sign.
    // Days are Julian days at 0h UT that stand for local civil dates, so a Rata Die day D is the Julian day D + 1721424.5.
    enum HinduSolar {
        enum Kind: Sendable, Hashable {
            case tamil, bangla, odia, malayalam
        }

        private struct DayKey: Hashable, Sendable {
            var kind: Kind
            var location: _CalendarLocation
            var day: Int
        }

        private struct MonthKey: Hashable, Sendable {
            var kind: Kind
            var location: _CalendarLocation
            var year: Int
            var month: Int
        }

        // A sankranti is found again for the same sign in the same sidereal year.
        private struct SankrantiKey: Hashable, Sendable {
            var kind: Kind
            var location: _CalendarLocation
            var sign: Int
            var cycle: Int
        }

        private struct YearStartKey: Hashable, Sendable {
            var kind: Kind
            var location: _CalendarLocation
            var gregorianYear: Int
        }

        private static let dayFields = CalendarValueCache<DayKey, Fields>(limit: 16)
        private static let monthStarts = CalendarValueCache<MonthKey, Int>(limit: 64)
        private static let sankrantiStarts = CalendarValueCache<SankrantiKey, SankrantiStart>(limit: 64)
        private static let yearStarts = CalendarValueCache<YearStartKey, Double>(limit: 32)

        struct Fields: Sendable {
            var year: Int
            var month: Int
            var day: Int
        }

        private struct SankrantiStart: Sendable {
            var sankranti: Double
            var start: Double
        }

        // The traditional meridian of the Hindu calendars, with the offset of India. It is the location when the time zone and the locale give none.
        static let ujjain = _CalendarLocation(latitude: 23.15, longitude: 75.7667, standardOffset: 5.5)

        static func location(timeZone: TimeZone, locale: Locale?) -> _CalendarLocation {
            _CalendarLocation(timeZone: timeZone, locale: locale, at: Date(), fallback: ujjain)
        }

        // A Julian day at 0h UT stands for a local civil date. Rata die day 1 is 0001-01-01.
        private static func julianDay(_ rataDie: Int) -> Double { Double(rataDie) + 1721424.5 }
        private static func rataDie(_ julianDay: Double) -> Int { Int(julianDay - 1721424.5) }

        static func fields(ofDay rataDie: Int, _ kind: Kind, at location: _CalendarLocation) -> (year: Int, month: Int, day: Int) {
            let fields = dayFields.value(for: DayKey(kind: kind, location: location, day: rataDie)) {
                let fields = fields(ofDay: julianDay(rataDie), kind, at: location)
                return Fields(year: fields.year, month: fields.month, day: fields.day)
            }
            return (fields.year, fields.month, fields.day)
        }

        static func monthStart(month: Int, year: Int, _ kind: Kind, at location: _CalendarLocation) -> Int {
            monthStarts.value(for: MonthKey(kind: kind, location: location, year: year, month: month)) {
                rataDie(monthStart(month: month, year: year, kind, at: location) as Double)
            }
        }

        // The sankranti near a guess and the day it starts, cached by the sidereal year of the guess.
        private static func sankrantiStart(sign: Int, near guess: Double, _ kind: Kind, at location: _CalendarLocation) -> SankrantiStart {
            let cycle = Int((guess / 365.25636).rounded(.down))
            return sankrantiStarts.value(for: SankrantiKey(kind: kind, location: location, sign: sign, cycle: cycle)) {
                let sankranti = _CalendarEphemeris.sankranti(near: guess, longitude: Double(sign - 1) * 30.0, surya: usesSuryaSun(kind))
                return SankrantiStart(sankranti: sankranti, start: startDay(ofSankranti: sankranti, sign: sign, kind, at: location))
            }
        }

        // The sign that starts the year (1 is Mesha), the Gregorian year minus the regional year on or after the year start and before it, and the sun that the calendar uses.
        static func yearStartSign(_ kind: Kind) -> Int {
            switch kind {
            case .tamil, .bangla: return 1
            case .odia: return 6
            case .malayalam: return 5
            }
        }

        static func yearOffsets(_ kind: Kind) -> (onOrAfterStart: Int, beforeStart: Int) {
            switch kind {
            case .tamil: return (78, 79)
            case .bangla: return (593, 594)
            case .odia: return (592, 593)
            case .malayalam: return (824, 825)
            }
        }

        static func usesSuryaSun(_ kind: Kind) -> Bool { kind == .bangla }

        static func siderealSun(_ kind: Kind, _ julianDay: Double) -> Double {
            usesSuryaSun(kind) ? _CalendarEphemeris.suryaSiderealSolarLongitude(julianDay: julianDay) : _CalendarEphemeris.siderealSolarLongitude(julianDay: julianDay)
        }

        // The sign of a month, where month 1 starts the year.
        static func sign(ofMonth month: Int, _ kind: Kind) -> Int {
            (yearStartSign(kind) + month - 2) % 12 + 1
        }

        static func month(ofSign sign: Int, _ kind: Kind) -> Int {
            (sign - yearStartSign(kind) + 12) % 12 + 1
        }

        // The moment of a day that decides whether a sankranti on that day starts the month on that day or on the next one:
        // Tamil 9.5 minutes before sunset, Malayalam 9.5 minutes before the end of the third fifth of the daytime, Odia 22:12 local time, Bangla 4.593 hours after local midnight (3.83 hours for the sign Simha).
        static func criticalTime(_ kind: Kind, day: Double, sign: Int, at location: _CalendarLocation) -> Double {
            let localMidnight = day - location.standardOffset / 24.0
            switch kind {
            case .tamil:
                return _CalendarEphemeris.riseOrSet(after: localMidnight, longitude: location.longitude, latitude: location.latitude, rising: false) - 9.5 / (24.0 * 60.0)
            case .malayalam:
                let sunrise = _CalendarEphemeris.riseOrSet(after: localMidnight, longitude: location.longitude, latitude: location.latitude, rising: true)
                let sunset = _CalendarEphemeris.riseOrSet(after: localMidnight, longitude: location.longitude, latitude: location.latitude, rising: false)
                return sunrise + 0.6 * (sunset - sunrise) - 9.5 / (24.0 * 60.0)
            case .odia:
                return day + (22.2 - location.standardOffset) / 24.0
            case .bangla:
                let critical = day + (4.593 - location.standardOffset) / 24.0
                return sign == 5 ? critical + (3.830 - 4.593) * 60.0 / (24.0 * 60.0) : critical
            }
        }

        // The civil day that a sankranti starts. In Bangla a sankranti late in the evening counts for the next day for the signs Kanya, Tula and Dhanu (4, 21 and 11 minutes before midnight).
        static func startDay(ofSankranti sankranti: Double, sign: Int, _ kind: Kind, at location: _CalendarLocation) -> Double {
            var dayEdge = 0.0
            if kind == .bangla {
                switch sign {
                case 6: dayEdge = 4.0 / (24.0 * 60.0)
                case 7: dayEdge = 21.0 / (24.0 * 60.0)
                case 9: dayEdge = 11.0 / (24.0 * 60.0)
                default: break
                }
            }
            let day = (sankranti + location.standardOffset / 24.0 + 0.5 + dayEdge).rounded(.down) - 0.5
            return sankranti <= criticalTime(kind, day: day, sign: sign, at: location) ? day : day + 1
        }

        // The sign of the month that contains a day, and the first day of that month.
        static func monthOfDay(_ day: Double, _ kind: Kind, at location: _CalendarLocation) -> (sign: Int, start: Double) {
            let critical = criticalTime(kind, day: day, sign: 0, at: location)
            let longitude = siderealSun(kind, critical)
            var sign = min(max(Int((longitude / 30.0).rounded(.down)) + 1, 1), 12)
            let target = Double(sign - 1) * 30.0
            var degreesPast = longitude - target
            if degreesPast < 0 { degreesPast += 360.0 }
            var found = sankrantiStart(sign: sign, near: critical - degreesPast, kind, at: location)
            if day - found.start + 1 <= 0 {
                sign = sign == 1 ? 12 : sign - 1
                found = sankrantiStart(sign: sign, near: found.sankranti - 28.0, kind, at: location)
            }
            return (sign, found.start)
        }

        // The regional year of a day: the year starts on the day that the sankranti of its first sign starts.
        static func year(ofDay day: Double, critical: Double, _ kind: Kind, at location: _CalendarLocation) -> Int {
            let gregorianYear = _CalendarEphemeris.gregorianYearAndMonth(julianDay: critical).year
            let firstSign = yearStartSign(kind)
            var approximateMonth = 3 + firstSign
            if approximateMonth > 12 { approximateMonth -= 12 }
            let yearStart = yearStarts.value(for: YearStartKey(kind: kind, location: location, gregorianYear: gregorianYear)) {
                let guess = Double(_CalendarAstronomy.gregorianRataDie(gregorianYear, approximateMonth, 14)) + 1721424.5
                let sankranti = _CalendarEphemeris.sankranti(near: guess, longitude: Double(firstSign - 1) * 30.0, surya: usesSuryaSun(kind))
                return startDay(ofSankranti: sankranti, sign: firstSign, kind, at: location)
            }
            let offsets = yearOffsets(kind)
            return gregorianYear - (day >= yearStart ? offsets.onOrAfterStart : offsets.beforeStart)
        }

        // The regional year, month (1 starts the year) and day of a civil day.
        private static func fields(ofDay day: Double, _ kind: Kind, at location: _CalendarLocation) -> (year: Int, month: Int, day: Int) {
            let month = monthOfDay(day, kind, at: location)
            let critical = criticalTime(kind, day: day, sign: 0, at: location)
            return (year(ofDay: day, critical: critical, kind, at: location), Self.month(ofSign: month.sign, kind), Int(day - month.start) + 1)
        }

        // The first day of a month (1 starts the year) of a regional year. In rare cases the sankranti rule and the rule for a day disagree by one day near a boundary, and the rule for a day decides.
        private static func monthStart(month: Int, year: Int, _ kind: Kind, at location: _CalendarLocation) -> Double {
            let sign = sign(ofMonth: month, kind)
            let firstSign = yearStartSign(kind)
            var gregorianYear = year + yearOffsets(kind).onOrAfterStart
            var gregorianMonth = 3 + firstSign
            if gregorianMonth > 12 {
                gregorianMonth -= 12
                gregorianYear += 1
            }
            gregorianMonth += month - 1
            while gregorianMonth > 12 {
                gregorianMonth -= 12
                gregorianYear += 1
            }
            let guess = Double(_CalendarAstronomy.gregorianRataDie(gregorianYear, gregorianMonth, 14)) + 1721424.5
            let sankranti = _CalendarEphemeris.sankranti(near: guess, longitude: Double(sign - 1) * 30.0, surya: usesSuryaSun(kind))
            let start = startDay(ofSankranti: sankranti, sign: sign, kind, at: location)
            if monthOfDay(start, kind, at: location).sign == sign { return start }
            if monthOfDay(start + 1, kind, at: location).sign == sign { return start + 1 }
            if monthOfDay(start - 1, kind, at: location).sign == sign { return start - 1 }
            return start
        }
    }
}

#endif // !hasFeature(Embedded)
