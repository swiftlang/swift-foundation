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

// The Hindu lunisolar calendars: Kannada, Marathi, Telugu, Gujarati and Vikram.
// A month is a lunation, and the day number is the tithi at sunrise, from 1 to 30. A skipped tithi has no day, and a tithi that lasts over two sunrises has two days, the second with `isRepeatedDay`.
// The years have one era. Kannada, Marathi and Telugu count Saka years from Chaitra, Gujarati counts Vikram years from Kartika, and Vikram counts Vikram years from the dark half before Chaitra.
internal final class _CalendarHinduLunisolar: _CalendarProtocol, Sendable {

    init(identifier: Calendar.Identifier, timeZone: TimeZone?, locale: Locale?, firstWeekday: Int?, minimumDaysInFirstWeek: Int?, gregorianStartDate: Date?) {
        switch identifier {
        case .gujarati: kind = .gujarati
        case .vikram: kind = .vikram
        default: kind = .amanta
        }
        self.identifier = identifier
        self.timeZone = timeZone ?? .default
        self.locale = locale
        location = _CalendarFixedMonth.HinduSolar.location(timeZone: self.timeZone, locale: locale)
        _firstWeekday = _CalendarUtility.storedFirstWeekday(firstWeekday)
        _minimumDaysInFirstWeek = minimumDaysInFirstWeek.map(_CalendarUtility.clampedMinimumDaysInFirstWeek)
    }

    let identifier: Calendar.Identifier
    let kind: Kind
    let location: _CalendarLocation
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
        let args = _CalendarUtility.resolvedCopyArgs(currentTimeZone: timeZone, changingTimeZone: changingTimeZone, currentLocale: locale, changingLocale: changingLocale, currentFirstWeekday: _firstWeekday, changingFirstWeekday: changingFirstWeekday, currentMinimumDaysInFirstWeek: _minimumDaysInFirstWeek, changingMinimumDaysInFirstWeek: changingMinimumDaysInFirstWeek)
        return _CalendarHinduLunisolar(identifier: identifier, timeZone: args.timeZone, locale: args.locale, firstWeekday: args.firstWeekday, minimumDaysInFirstWeek: args.minimumDaysInFirstWeek, gregorianStartDate: nil)
    }

    func supportsNextDateFastPath(for components: Calendar.ComponentSet) -> Bool { false }

    // MARK: Supported years

    private static let reportedYearLimit = 5_000_000

    // The Gregorian years in which the astronomy gives months of a lunation's length. A date outside them has no answer.
    static let gregorianYearLimit = 10_000

    private static let supportedTimes: Range<Double> = Double(_CalendarAstronomy.gregorianRataDie(1 - gregorianYearLimit, 1, 1) - _CalendarUtility.rataDieAtDateReference) * 86400.0..<Double(_CalendarAstronomy.gregorianRataDie(gregorianYearLimit, 1, 1) - _CalendarUtility.rataDieAtDateReference) * 86400.0

    private func isSupported(_ date: Date) -> Bool {
        Self.supportedTimes.contains(date.timeIntervalSinceReferenceDate)
    }

    // The year numbers whose days all lie in the supported range.
    private var supportedYears: ClosedRange<Int> {
        let offset = kind == .amanta ? -78 : 57
        return 1 - Self.gregorianYearLimit + offset + 1...Self.gregorianYearLimit + offset - 2
    }

    // MARK: Fields

    private struct DayFields {
        var rataDie: Int
        var secondsInDay: Double
        var yearNumber: Int
        var year: Year
        var monthIndex: Int
        var day: Int
        var isRepeated: Bool

        var month: Month { year.months[monthIndex] }
        var position: Int { rataDie - month.start + 1 }
        var dayOfYear: Int { rataDie - year.start + 1 }
    }

    private func dayFields(rataDie: Int, secondsInDay: Double = 0) -> DayFields {
        let (number, year) = Self.year(containing: rataDie, kind, at: location)
        let monthIndex = year.months.lastIndex { $0.start <= rataDie }!
        let tithi = Self.tithi(ofDay: rataDie, at: location)
        let isRepeated = Self.tithi(ofDay: rataDie - 1, at: location) == tithi
        return DayFields(rataDie: rataDie, secondsInDay: secondsInDay, yearNumber: number, year: year, monthIndex: monthIndex, day: year.months[monthIndex].dayNumber(tithi: tithi), isRepeated: isRepeated)
    }

    private func localDay(_ date: Date, in timeZone: TimeZone) -> (rataDie: Int, secondsInDay: Double, localSeconds: Double) {
        let localSeconds = date.timeIntervalSinceReferenceDate + Double(timeZone.secondsFromGMT(for: date))
        let (rataDie, secondsInDay): (Int, Double) = _CalendarUtility.rataDieAndSecondsInDay(localSeconds: localSeconds)
        return (rataDie, secondsInDay, localSeconds)
    }

    private func dayFields(for date: Date, in timeZone: TimeZone) -> DayFields {
        let day = localDay(date, in: timeZone)
        return dayFields(rataDie: day.rataDie, secondsInDay: day.secondsInDay)
    }

    private func year(_ number: Int) -> Year {
        Self.year(number, kind, at: location)
    }

    private static let lunationNames = CalendarValueCache<Int, Rules.Lunation>(limit: 16)

    // The year, month, leap flag, day number and repeated flag of a day, from its own lunation and without the year.
    private func lunarDate(_ rataDie: Int) -> (year: Int, month: Int, isLeap: Bool, day: Int, isRepeated: Bool) {
        let (sunrise, tithi) = Self.sunriseAndTithi(ofDay: rataDie, at: location)
        let isRepeated = Self.tithi(ofDay: rataDie - 1, at: location) == tithi
        // The key counts lunations, from the day the tithi says the lunation started.
        let lunation = Self.lunationNames.value(for: Int(((sunrise - Double(tithi)) / 29.530588853).rounded())) { Rules.lunation(at: sunrise, tithi: tithi) }
        let saka = Rules.sakaYear(at: sunrise, month: lunation.name)
        switch kind {
        case .amanta:
            return (saka, lunation.name, lunation.isLeap, tithi, isRepeated)
        case .gujarati:
            return (saka + (lunation.name >= 8 ? 135 : 134), (lunation.name + 4) % 12 + 1, lunation.isLeap, tithi, isRepeated)
        case .vikram:
            guard !lunation.isLeap && tithi > 15 else { return (saka + 135, lunation.name, lunation.isLeap, lunation.isLeap ? tithi : tithi + 15, isRepeated) }
            return (saka + 135 + lunation.name / 12, lunation.name % 12 + 1, false, tithi - 15, isRepeated)
        }
    }

    // The day of a month with a day number: a missing number gives the day before, a missing 1 the first day, `repeated` the second of two days. Numbers outside 1 to 30 count from the first day.
    private func day(_ number: Int, repeated: Bool, in months: [Month]) -> Int {
        let first = months[0]
        guard (1...30).contains(number) else { return first.start + number - 1 }
        var result: Int? = nil, previous: Int? = nil
        for month in months {
            for day in month.start..<month.start + month.length {
                let dayNumber = month.dayNumber(tithi: Self.tithi(ofDay: day, at: location))
                if dayNumber == number {
                    if result == nil { result = day } else if repeated { return day }
                } else if dayNumber > number {
                    return result ?? previous ?? day
                }
                previous = day
            }
        }
        return result ?? months[months.count - 1].start + months[months.count - 1].length - 1
    }

    // The months of a year with a number and a leap flag: two parts for a split Vikram nija month. A missing leap month gives the nija month, and a lost number the next month.
    private func months(_ number: Int, isLeap: Bool, in year: Year) -> [Month] {
        let found = year.months.filter { $0.number == number && $0.isLeap == isLeap }
        if !found.isEmpty { return found }
        if isLeap { return months(number, isLeap: false, in: year) }
        let next = year.months.first { $0.number > number } ?? year.months[year.months.count - 1]
        return [next]
    }

    // MARK: Range

    func minimumRange(of component: Calendar.Component) -> Range<Int>? {
        switch component {
        case .era: return 0..<1
        case .year: return -Self.reportedYearLimit..<Self.reportedYearLimit + 1
        case .month: return 1..<13
        case .day: return 1..<30
        case .hour: return 0..<24
        case .minute, .second: return 0..<60
        case .weekday: return 1..<8
        case .weekdayOrdinal: return -1..<6
        case .quarter: return 1..<5
        case .weekOfMonth: return 1..<(29 + 7 - minimumDaysInFirstWeek) / 7 + 1
        case .weekOfYear: return 1..<51
        case .yearForWeekOfYear: return -Self.reportedYearLimit..<Self.reportedYearLimit + 1
        case .nanosecond: return 0..<1_000_000_000
        case .isLeapMonth, .isRepeatedDay: return 0..<2
        case .dayOfYear: return 1..<354
        case .calendar, .timeZone: return nil
        }
    }

    func maximumRange(of component: Calendar.Component) -> Range<Int>? {
        switch component {
        case .day: return 1..<31
        case .weekOfMonth: return (minimumDaysInFirstWeek == 1 ? 1 : 0)..<(30 + 13 - minimumDaysInFirstWeek) / 7 + 1
        case .weekOfYear: return 1..<56
        case .dayOfYear: return 1..<386
        default: return minimumRange(of: component)
        }
    }

    func range(of smaller: Calendar.Component, in larger: Calendar.Component, for date: Date) -> Range<Int>? {
        guard isSupported(date) else { return nil }
        if let notLarger = _CalendarUtility.unitsNotLarger(than: smaller) {
            return notLarger.contains(Calendar.ComponentSet(single: larger)) ? nil : maximumRange(of: smaller)
        }
        switch (smaller, larger) {
        case (.month, .year):
            return 1..<13
        case (.day, .month):
            // From the day number of the first day of the month to that of its last day.
            let month = dayFields(for: date, in: timeZone).month
            return month.dayNumber(tithi: Self.tithi(ofDay: month.start, at: location))..<month.dayNumber(tithi: Self.tithi(ofDay: month.start + month.length - 1, at: location)) + 1
        case (.day, .year), (.dayOfYear, .year):
            let year = dayFields(for: date, in: timeZone).year
            return 1..<year.end - year.start + 1
        case (.weekOfYear, .month):
            return _CalendarUtility.rangeAtEnds(of: .weekOfYear, in: .month, counting: .year, for: date, in: self)
        case (.year, .era), (.month, .era), (.day, .era):
            return maximumRange(of: smaller)
        case (.weekOfMonth, .year), (.weekdayOrdinal, .year):
            return _CalendarUtility.rangeOverMonths(of: smaller, in: larger, for: date, in: self)
        default:
            break
        }
        guard let interval = dateInterval(of: larger, for: date) else { return nil }
        guard let first = ordinality(of: smaller, in: larger, for: interval.start + 0.1) else { return nil }
        guard let last = ordinality(of: smaller, in: larger, for: interval.start + interval.duration - 0.1) else { return nil }
        return last < first ? first..<first : first..<last + 1
    }

    // MARK: Ordinality

    func ordinality(of smaller: Calendar.Component, in larger: Calendar.Component, for date: Date) -> Int? {
        guard isSupported(date) else { return nil }
        let fields = dayFields(for: date, in: timeZone)
        switch (smaller, larger) {
        case (.day, .year), (.dayOfYear, .year):
            return fields.dayOfYear
        case (.day, .month):
            return fields.day
        case (.month, .year):
            return fields.month.number
        case (.quarter, .year):
            return (fields.month.number + 2) / 3
        case (.month, .quarter):
            return (fields.month.number - 1) % 3 + 1
        case (.day, .quarter):
            guard let interval = dateInterval(of: .quarter, for: date) else { return nil }
            return Int((date.timeIntervalSince(interval.start) / 86400.0).rounded(.down)) + 1
        case (.weekOfYear, .year):
            return weekOfYear(fields).week
        case (.weekOfMonth, .month):
            return weekOfMonth(fields)
        case (.weekday, .year), (.weekdayOrdinal, .year):
            return (fields.dayOfYear - 1) / 7 + 1
        case (.weekday, .month), (.weekdayOrdinal, .month):
            return (fields.position - 1) / 7 + 1
        case (.weekday, .weekOfYear), (.day, .weekOfYear), (.day, .weekOfMonth), (.weekday, .weekOfMonth):
            return _CalendarUtility.relativeWeekday(ofRataDie: fields.rataDie, firstWeekday: firstWeekday) + 1
        case (.hour, _), (.minute, _), (.second, _), (.nanosecond, _):
            return _CalendarUtility.timeOrdinality(of: smaller, in: larger, secondsInDay: fields.secondsInDay, date: date) { ordinality(of: .day, in: $0, for: date) }
        case (.year, .era):
            return fields.yearNumber
        case (.weekOfYear, .yearForWeekOfYear):
            return weekOfYear(fields).week
        case (.day, .yearForWeekOfYear):
            return fields.rataDie - firstDayOfWeekYear(weekOfYear(fields).weekYear) + 1
        default:
            return nil
        }
    }

    // MARK: Weeks

    private func firstDayOfWeekYear(_ number: Int) -> Int {
        _CalendarUtility.firstDayOfWeekYear(yearStart: year(number).start, firstWeekday: firstWeekday, minimumDaysInFirstWeek: minimumDaysInFirstWeek)
    }

    private func weekOfYear(_ fields: DayFields) -> (weekYear: Int, week: Int) {
        _CalendarUtility.weekYearAndWeek(rataDie: fields.rataDie, year: fields.yearNumber) { firstDayOfWeekYear($0) }
    }

    private func weekOfMonth(_ fields: DayFields) -> Int {
        _CalendarUtility.weekNumber(desiredDay: fields.position, dayOfPeriod: fields.position, weekday: _CalendarUtility.weekday(ofRataDie: fields.rataDie), firstWeekday: firstWeekday, minimumDaysInFirstWeek: minimumDaysInFirstWeek)
    }

    // MARK: Date intervals

    // The quarter of a month holds the months whose numbers are in it.
    private func quarterBounds(_ fields: DayFields) -> (start: Int, end: Int) {
        let quarter = (fields.month.number + 2) / 3
        let months = fields.year.months
        let start = months.first { ($0.number + 2) / 3 == quarter }!.start
        let end = months.first { ($0.number + 2) / 3 > quarter }?.start ?? fields.year.end
        return (start, end)
    }

    func dateInterval(of component: Calendar.Component, for date: Date) -> DateInterval? {
        guard isSupported(date) else { return nil }
        let timeZone = self.timeZone
        let fields = dayFields(for: date, in: timeZone)
        switch component {
        case .era:
            guard fields.yearNumber >= 1 else { return nil }
            return _CalendarUtility.interval(fromRataDie: year(1).start, toRataDie: year(supportedYears.upperBound).end, in: timeZone)
        case .year:
            return _CalendarUtility.interval(fromRataDie: fields.year.start, toRataDie: fields.year.end, in: timeZone)
        case .yearForWeekOfYear:
            let weekYear = weekOfYear(fields).weekYear
            return _CalendarUtility.interval(fromRataDie: firstDayOfWeekYear(weekYear), toRataDie: firstDayOfWeekYear(weekYear + 1), in: timeZone)
        case .quarter:
            let bounds = quarterBounds(fields)
            return _CalendarUtility.interval(fromRataDie: bounds.start, toRataDie: bounds.end, in: timeZone)
        case .month:
            return _CalendarUtility.interval(fromRataDie: fields.month.start, toRataDie: fields.month.start + fields.month.length, in: timeZone)
        case .weekOfYear, .weekOfMonth:
            let weekStart = fields.rataDie - _CalendarUtility.relativeWeekday(ofRataDie: fields.rataDie, firstWeekday: firstWeekday)
            return _CalendarUtility.interval(fromRataDie: weekStart, toRataDie: weekStart + 7, in: timeZone)
        case .day, .weekday, .weekdayOrdinal, .dayOfYear:
            return _CalendarUtility.interval(fromRataDie: fields.rataDie, toRataDie: fields.rataDie + 1, in: timeZone)
        case .hour, .minute, .second, .nanosecond:
            return _CalendarUtility.timeUnitInterval(of: component, for: date, in: timeZone)
        case .isLeapMonth, .isRepeatedDay, .calendar, .timeZone:
            return nil
        }
    }

    // MARK: Date from components

    func date(from components: DateComponents) -> Date? {
        guard let result = makeDate(from: components), isSupported(result) else { return nil }
        return result
    }

    private func makeDate(from components: DateComponents) -> Date? {
        let secondsInDay = _CalendarUtility.secondsInDay(of: components)
        let timeZone = components.timeZone ?? timeZone
        let form = _CalendarUtility.DateForm(components)
        func weekdayOffset(_ weekday: Int?) -> Int { weekday.map { _CalendarUtility.relativeWeekday(of: $0, firstWeekday: firstWeekday) } ?? 0 }
        let fieldLimit = _CalendarUtility.fieldLimit

        if case .weekOfYear(let week, let weekday) = form, let weekYear = components.yearForWeekOfYear {
            guard supportedYears.contains(weekYear), (week ?? 0).magnitude <= fieldLimit else { return nil }
            let rataDie = firstDayOfWeekYear(weekYear) + weekdayOffset(weekday) + ((week ?? 0) - 1) * 7
            return _CalendarUtility.utcDate(fromRataDie: rataDie, secondsInDay: secondsInDay, in: timeZone, repeatedTimePolicy: .former, skippedTimePolicy: .former)
        }

        guard (components.era ?? 0) == 0 else { return nil }
        let monthValue = components.month ?? 1, dayValue = components.day ?? 1
        guard monthValue.magnitude <= fieldLimit, dayValue.magnitude <= fieldLimit, let (yearsFromMonth, monthNumber) = _CalendarUtility.carriedMonth(monthValue, monthsInYear: 12) else { return nil }
        let (yearNumber, overflow) = (components.year ?? 1).addingReportingOverflow(yearsFromMonth)
        guard !overflow, supportedYears.contains(yearNumber) else { return nil }
        let year = self.year(yearNumber)
        let months = self.months(monthNumber, isLeap: components.isLeapMonth ?? false, in: year)
        let monthStart = months[0].start, monthLength = months.reduce(0) { $0 + $1.length }

        let rataDie: Int
        switch form {
        case .day:
            rataDie = day(dayValue, repeated: components.isRepeatedDay ?? false, in: months)
        case .weekdayOrdinal(let ordinal, let weekday):
            guard ordinal.magnitude <= fieldLimit else { return nil }
            rataDie = monthStart + _CalendarUtility.dayOfMonth(weekdayOrdinal: ordinal, weekdayOffset: weekdayOffset(weekday), monthStartOffset: _CalendarUtility.relativeWeekday(ofRataDie: monthStart, firstWeekday: firstWeekday), monthLength: monthLength) - 1
        case .weekOfYear(let week, let weekday):
            guard (week ?? 0).magnitude <= fieldLimit else { return nil }
            rataDie = firstDayOfWeekYear(yearNumber) + weekdayOffset(weekday) + ((week ?? 0) - 1) * 7
        case .weekOfMonth(let week, let weekday):
            guard week.magnitude <= fieldLimit else { return nil }
            rataDie = monthStart + _CalendarUtility.dayOfMonth(weekOfMonth: week, weekdayOffset: weekdayOffset(weekday), monthStartOffset: _CalendarUtility.relativeWeekday(ofRataDie: monthStart, firstWeekday: firstWeekday), minimumDaysInFirstWeek: minimumDaysInFirstWeek) - 1
        case .dayOfYear(let dayOfYear):
            guard dayOfYear.magnitude <= fieldLimit else { return nil }
            rataDie = year.start + dayOfYear - 1
        }
        return _CalendarUtility.utcDate(fromRataDie: rataDie, secondsInDay: secondsInDay, in: timeZone, repeatedTimePolicy: .former, skippedTimePolicy: .former)
    }

    // MARK: Components from a date

    func dateComponents(_ components: Calendar.ComponentSet, from date: Date, in timeZone: TimeZone) -> DateComponents {
        guard isSupported(date) else { return DateComponents() }
        let (rataDie, secondsInDay, localSeconds) = localDay(date, in: timeZone)
        // Only the day of the year and the weeks need the whole year.
        let fields = [.dayOfYear, .weekdayOrdinal, .weekOfMonth, .weekOfYear, .yearForWeekOfYear].contains(where: components.contains) ? dayFields(rataDie: rataDie, secondsInDay: secondsInDay) : nil
        let lunar = fields.map { (year: $0.yearNumber, month: $0.month.number, isLeap: $0.month.isLeap, day: $0.day, isRepeated: $0.isRepeated) } ?? lunarDate(rataDie)
        var result = DateComponents()
        if components.contains(.era) { result.era = 0 }
        if components.contains(.year) { result.year = lunar.year }
        if components.contains(.month) { result.month = lunar.month }
        if components.contains(.day) { result.day = lunar.day }
        if components.contains(.month) || components.contains(.isLeapMonth) { result.isLeapMonth = lunar.isLeap }
        if components.contains(.isRepeatedDay) { result.isRepeatedDay = lunar.isRepeated }
        _CalendarUtility.setTimeFields(components, secondsInDay: secondsInDay, localSeconds: localSeconds, in: &result)
        if components.contains(.weekday) { result.weekday = _CalendarUtility.weekday(ofRataDie: rataDie) }
        if components.contains(.timeZone) { result.timeZone = timeZone }
        if let fields {
            if components.contains(.dayOfYear) { result.dayOfYear = fields.dayOfYear }
            if components.contains(.weekdayOrdinal) { result.weekdayOrdinal = (fields.position - 1) / 7 + 1 }
            if components.contains(.weekOfMonth) { result.weekOfMonth = weekOfMonth(fields) }
            let (weekYear, week) = weekOfYear(fields)
            if components.contains(.weekOfYear) { result.weekOfYear = week }
            if components.contains(.yearForWeekOfYear) { result.yearForWeekOfYear = weekYear }
        }
        if components.contains(.quarter) { result.quarter = 0 }
        return result
    }

    func dateComponents(_ components: Calendar.ComponentSet, from date: Date) -> DateComponents {
        dateComponents(components, from: date, in: self.timeZone)
    }

    // MARK: Adding

    func date(byAdding components: DateComponents, to date: Date, wrappingComponents: Bool) -> Date? {
        guard isSupported(date), let result = addingComponents(components, to: date, wrappingComponents: wrappingComponents), isSupported(result) else { return nil }
        return result
    }

    // A day moved by a number of lunations, with the same tithi in the target lunation, or the nearest day by the rule of `day(_:repeated:in:)`.
    private func day(_ rataDie: Int, movedBy lunations: Int) -> Int? {
        var (number, year) = Self.year(containing: rataDie, .amanta, at: location)
        var index = year.months.lastIndex { $0.start <= rataDie }! + lunations
        while index < 0 || index >= year.months.count {
            number += index < 0 ? -1 : 1
            guard (number + 78).magnitude < Self.gregorianYearLimit else { return nil }
            let next = Self.year(number, .amanta, at: location)
            index += index < 0 ? next.months.count : -year.months.count
            year = next
        }
        return day(Self.tithi(ofDay: rataDie, at: location), repeated: false, in: [year.months[index]])
    }

    // The same day number in another month, or the nearest day that exists, at the same time of day.
    private func date(year yearNumber: Int, number: Int, isLeap: Bool, day: Int, secondsInDay: Double, forward: Bool) -> Date? {
        guard supportedYears.contains(yearNumber) else { return nil }
        let months = self.months(number, isLeap: isLeap, in: year(yearNumber))
        return _CalendarUtility.utcDate(fromRataDie: self.day(day, repeated: false, in: months), secondsInDay: secondsInDay, in: timeZone, repeatedTimePolicy: forward ? .former : .latter, skippedTimePolicy: .former)
    }

    private func addingComponents(_ components: DateComponents, to date: Date, wrappingComponents: Bool) -> Date? {
        var result = date
        let timeZone = self.timeZone

        // Wrapping changes one field only, as in the Chinese calendars. With more fields, or with another field, the add does not wrap.
        if wrappingComponents, [components.era, components.year, components.month, components.day, components.hour, components.minute, components.second, components.nanosecond, components.weekday, components.weekdayOrdinal, components.weekOfMonth, components.weekOfYear, components.yearForWeekOfYear, components.dayOfYear].filter({ ($0 ?? 0) != 0 }).count == 1 {
            let fields = dayFields(for: date, in: timeZone)
            if let amount = components.day, amount != 0 {
                let position = _CalendarUtility.wrapped(fields.position - 1, by: amount, count: fields.month.length)
                return _CalendarUtility.utcDate(fromRataDie: fields.month.start + position, secondsInDay: fields.secondsInDay, in: timeZone, repeatedTimePolicy: amount > 0 ? .former : .latter, skippedTimePolicy: .former)
            }
            if let amount = components.month, amount != 0 {
                // The move by lunations, folded back into the year by the number of its lunations. A Vikram year holds the lunations of one Saka year.
                let count = kind == .vikram ? Self.year(fields.yearNumber - 135, .amanta, at: location).months.count : fields.year.months.count
                var day = self.day(fields.rataDie, movedBy: amount)
                for _ in 0..<3 {
                    guard let moved = day, !(fields.year.start..<fields.year.end).contains(moved) else { break }
                    day = self.day(moved, movedBy: moved < fields.year.start ? count : -count)
                }
                return day.map { _CalendarUtility.utcDate(fromRataDie: $0, secondsInDay: fields.secondsInDay, in: timeZone, repeatedTimePolicy: amount > 0 ? .former : .latter, skippedTimePolicy: .former) }
            }
            for component in [Calendar.Component.hour, .minute, .second] {
                if let amount = components.value(for: component), amount != 0 { return _CalendarUtility.rolledTimeUnit(component, by: amount, from: date, in: timeZone) }
            }
        }

        let years = components.year ?? 0
        if years != 0 {
            let fields = dayFields(for: result, in: timeZone)
            let (target, overflow) = fields.yearNumber.addingReportingOverflow(years)
            guard !overflow, let moved = self.date(year: target, number: fields.month.number, isLeap: fields.month.isLeap, day: fields.day, secondsInDay: fields.secondsInDay, forward: years > 0) else { return nil }
            result = moved
        }

        // A month is a lunation: the same tithi n lunations later.
        if let months = components.month, months != 0 {
            let local = localDay(result, in: timeZone)
            guard let day = day(local.rataDie, movedBy: months) else { return nil }
            result = _CalendarUtility.utcDate(fromRataDie: day, secondsInDay: local.secondsInDay, in: timeZone, repeatedTimePolicy: months > 0 ? .former : .latter, skippedTimePolicy: .former)
        }

        guard let days = _CalendarUtility.dayCount(of: components) else { return nil }
        var daysToAdd = days
        if let weekYears = components.yearForWeekOfYear, weekYears != 0 {
            let weekYear = weekOfYear(dayFields(for: result, in: timeZone)).weekYear
            let (target, overflow) = weekYear.addingReportingOverflow(weekYears)
            guard !overflow, supportedYears.contains(target) else { return nil }
            daysToAdd += firstDayOfWeekYear(target) - firstDayOfWeekYear(weekYear)
        }
        if daysToAdd != 0 {
            guard let moved = _CalendarUtility.date(byAddingDays: daysToAdd, to: result, in: timeZone) else { return nil }
            result = moved
        }
        return _CalendarUtility.adding(timeUnitsOf: components, to: result)
    }

    // MARK: Difference

    func dateComponents(_ components: Calendar.ComponentSet, from start: Date, to end: Date) -> DateComponents {
        guard isSupported(start), isSupported(end) else { return DateComponents() }
        return _CalendarUtility.dateComponents(components, from: start, to: end, in: self, era: { start, _ in (0, start) })
    }
}

extension _CalendarHinduLunisolar {
    // Kannada, Marathi and Telugu are Amanta calendars with Saka years. Gujarati is Amanta with Vikram years that start at Kartika. Vikram runs from full moon to full moon.
    enum Kind: Hashable, Sendable {
        case amanta
        case gujarati
        case vikram
    }

    // A month of a year. In a month from full moon to full moon the day number is the tithi moved by 15, so the dark half comes first.
    struct Month: Sendable {
        var start: Int
        var length: Int
        var number: Int
        var isLeap: Bool
        var fromFullMoon: Bool

        func dayNumber(tithi: Int) -> Int {
            fromFullMoon ? (tithi + 14) % 30 + 1 : tithi
        }
    }

    // A year, from its first day to the first day of the next year, in Rata Die days.
    struct Year: Sendable {
        var start: Int
        var end: Int
        var months: [Month]
    }

    private struct YearKey: Hashable, Sendable {
        var kind: Kind
        var location: _CalendarLocation
        var year: Int
    }

    private struct DayKey: Hashable, Sendable {
        var location: _CalendarLocation
        var day: Int
    }

    private static let years = CalendarValueCache<YearKey, Year>(limit: 16)
    private static let days = CalendarValueCache<DayKey, (sunrise: Double, tithi: Int)>(limit: 64)

    // The sunrise of a day and the tithi at that sunrise.
    static func sunriseAndTithi(ofDay day: Int, at location: _CalendarLocation) -> (sunrise: Double, tithi: Int) {
        days.value(for: DayKey(location: location, day: day)) {
            let sunrise = Rules.sunrise(Rules.julianDay(day), at: location)
            return (sunrise, Rules.tithi(at: sunrise))
        }
    }

    static func tithi(ofDay day: Int, at location: _CalendarLocation) -> Int {
        sunriseAndTithi(ofDay: day, at: location).tithi
    }

    // The year of a calendar kind: Saka years for Amanta, Vikram years for Gujarati and Vikram.
    static func year(_ number: Int, _ kind: Kind, at location: _CalendarLocation) -> Year {
        years.value(for: YearKey(kind: kind, location: location, year: number)) {
            switch kind {
            case .amanta:
                let lunations = Rules.lunations(sakaYear: number, at: location)
                let months = zip(lunations, lunations.dropFirst()).map { Month(start: $0.start, length: $1.start - $0.start, number: $0.name, isLeap: $0.isLeap, fromFullMoon: false) }
                return Year(start: months[0].start, end: lunations[lunations.count - 1].start, months: months)
            case .gujarati:
                // From the first Kartika of one Saka year to the first Kartika of the next. Kartika is month 1. In a year that loses the name Kartika, the month after Ashvin starts the year.
                let first = year(number - 135, .amanta, at: location).months, second = year(number - 134, .amanta, at: location).months
                let firstKartika = first.firstIndex { $0.number >= 8 }!, nextKartika = second.firstIndex { $0.number >= 8 }!
                let months = (first[firstKartika...] + second[..<nextKartika]).map { Month(start: $0.start, length: $0.length, number: ($0.number + 4) % 12 + 1, isLeap: $0.isLeap, fromFullMoon: false) }
                return Year(start: months[0].start, end: second[nextKartika].start, months: months)
            case .vikram:
                return vikramYear(number, at: location)
            }
        }
    }

    // A Vikram year runs between the dark halves of the last Amanta months of two Saka years. A month is a dark half and the next bright half, and an adhika lunation lies inside its nija month.
    private static func vikramYear(_ number: Int, at location: _CalendarLocation) -> Year {
        let previous = year(number - 136, .amanta, at: location).months, current = year(number - 135, .amanta, at: location).months
        let lunations = [previous[previous.count - 1]] + current
        func darkHalfStart(_ lunation: Month) -> Int {
            var day = lunation.start + 15
            while day > lunation.start && tithi(ofDay: day - 1, at: location) >= 16 { day -= 1 }
            while day < lunation.start + lunation.length && tithi(ofDay: day, at: location) < 16 { day += 1 }
            return day
        }
        var months: [Month] = []
        months.reserveCapacity(lunations.count + 2)
        func append(_ start: Int, _ end: Int, number: Int, isLeap: Bool) {
            if let last = months.last, last.number == number, last.isLeap == isLeap, last.start + last.length == start {
                months[months.count - 1].length += end - start
            } else {
                months.append(Month(start: start, length: end - start, number: number, isLeap: isLeap, fromFullMoon: !isLeap))
            }
        }
        for index in 1..<lunations.count {
            let lunation = lunations[index], before = lunations[index - 1]
            if !before.isLeap { append(darkHalfStart(before), lunation.start, number: before.number % 12 + 1, isLeap: false) }
            if lunation.isLeap {
                append(lunation.start, lunation.start + lunation.length, number: lunation.number, isLeap: true)
            } else {
                append(lunation.start, darkHalfStart(lunation), number: lunation.number, isLeap: false)
            }
        }
        return Year(start: months[0].start, end: months[months.count - 1].start + months[months.count - 1].length, months: months)
    }

    // The year that holds a day.
    static func year(containing day: Int, _ kind: Kind, at location: _CalendarLocation) -> (number: Int, year: Year) {
        var number = _CalendarAstronomy.gregorianYear(ofRataDie: day) + (kind == .amanta ? -78 : 57)
        var result = year(number, kind, at: location)
        while day < result.start || day >= result.end {
            number += day < result.start ? -1 : 1
            result = year(number, kind, at: location)
        }
        return (number, result)
    }
}

extension _CalendarHinduLunisolar {
    // The astronomy of the lunisolar months, in Julian days in Universal Time. A day is the Julian day at 0h UT that stands for a local civil date.
    enum Rules {
        // A lunation from one new moon to the next. The name is the month from 1 (Chaitra) to 12 (Phalguna). A lunation without a sankranti is a leap month and takes the name of the next month.
        struct Lunation: Equatable, Sendable {
            var name: Int
            var isLeap: Bool
        }

        // The sunrise of a civil day at a place. Where the sun does not rise, local noon stands for it.
        static func sunrise(_ day: Double, at location: _CalendarLocation) -> Double {
            let sunrise = _CalendarEphemeris.riseOrSet(after: day - location.standardOffset / 24.0, longitude: location.longitude, latitude: location.latitude, rising: true)
            return sunrise > 0 ? sunrise : day + 0.5 - location.standardOffset / 24.0
        }

        // The tithi at a moment, from 1 to 30: the phase in steps of 12 degrees. Tithis 1 to 15 are the bright half of the month, 16 to 30 the dark half.
        static func tithi(at moment: Double) -> Int {
            min(Int(_CalendarEphemeris.lunarPhase(julianDay: moment) / 12.0) + 1, 30)
        }

        // The sidereal sign of the sun, from 1 (Mesha) to 12 (Meena).
        static func sign(at moment: Double) -> Int {
            let sign = Int((_CalendarEphemeris.siderealSolarLongitude(julianDay: moment) / 30.0).rounded(.up))
            return sign <= 0 ? 12 : (sign - 1) % 12 + 1
        }

        // The lunation that holds a moment with a known tithi. The tithi tells how many days ago the last new moon came. The month is named after the sign of the sun at the new moon that starts it, plus 1.
        static func lunation(at moment: Double, tithi: Int) -> Lunation {
            let newMoon = _CalendarEphemeris.lunarPhaseMoment(360.0, near: moment - Double(tithi))
            let nextNewMoon = _CalendarEphemeris.lunarPhaseMoment(360.0, near: moment + Double(30 - tithi))
            let sign = sign(at: newMoon)
            return Lunation(name: sign % 12 + 1, isLeap: sign == self.sign(at: nextNewMoon))
        }

        static func julianDay(_ rataDie: Int) -> Double { Double(rataDie) + 1721424.5 }

        // The first civil day whose sunrise comes after a moment.
        static func firstDay(after moment: Double, at location: _CalendarLocation) -> Int {
            let day = Int((moment + location.standardOffset / 24.0 - 0.5).rounded(.down)) - 1721424
            return sunrise(julianDay(day), at: location) > moment ? day : day + 1
        }

        // The lunations of a Saka year from its first Chaitra (an adhika Chaitra first), with the first Chaitra of the next year at the end. Each has its first day, its name and its leap flag.
        static func lunations(sakaYear: Int, at location: _CalendarLocation) -> [(start: Int, name: Int, isLeap: Bool)] {
            // The first new moon after the sun enters Meena starts the first Chaitra. The sun entered Meena on 2000-03-14 (Julian day 2451617.5), and it enters again after each sidereal year.
            let meena = _CalendarEphemeris.sankranti(near: 2451617.5 + Double(sakaYear + 78 - 2000) * 365.25636, longitude: 330.0, surya: false)
            var newMoon = _CalendarEphemeris.lunarPhaseMoment(360.0, near: meena + Double(30 - tithi(at: meena)))
            var result: [(start: Int, name: Int, isLeap: Bool)] = []
            result.reserveCapacity(15)
            // A year has at most 13 lunations, so the next first Chaitra comes within 14. Each new moon is within a third of a day of one mean lunation after the last, so 5 points find it.
            for _ in 0..<15 {
                let nextNewMoon = _CalendarEphemeris.lunarPhaseMoment(360.0, near: newMoon + 29.530588853, points: 5)
                let sign = sign(at: newMoon)
                let name = sign % 12 + 1
                let start = firstDay(after: newMoon, at: location)
                if name == 1, let last = result.last, last.name != 1 {
                    result.append((start, name, false))
                    return result
                }
                result.append((start, name, sign == self.sign(at: nextNewMoon)))
                newMoon = nextNewMoon
            }
            return result
        }

        // The Saka year of a moment in a month: the count of sidereal years of 365.25636 days since the start of the Kali Yuga, moved by the month so that the year changes with Chaitra.
        static func sakaYear(at moment: Double, month: Int) -> Int {
            Int((moment - 588465.5 + Double(4 - month) * 30.0) / 365.25636) - 3179
        }
    }
}

#endif
