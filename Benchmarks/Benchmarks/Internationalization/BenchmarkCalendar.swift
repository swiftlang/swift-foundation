//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2022-2023 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//

import Benchmark
import func Benchmark.blackHole

#if os(macOS) && USE_PACKAGE
import FoundationEssentials
import FoundationInternationalization
#else
import Foundation
#endif

#if FOUNDATION_FRAMEWORK
// FOUNDATION_FRAMEWORK has a scheme per benchmark file, so only include one benchmark here.
let benchmarks: @Sendable () -> Void = {
    calendarBenchmarks()
}
#endif

func calendarBenchmarks() {

    Benchmark.defaultConfiguration.maxIterations = 1_000
    Benchmark.defaultConfiguration.maxDuration = .seconds(3)
    Benchmark.defaultConfiguration.scalingFactor = .kilo
    Benchmark.defaultConfiguration.metrics = [.cpuTotal, .mallocCountTotal, .throughput]
    let thanksgivingComponents = DateComponents(month: 11, weekday: 5, weekdayOrdinal: 4)
    let cal = Calendar(identifier: .gregorian)
    let currentCalendar = Calendar.current
    let thanksgivingStart = Date(timeIntervalSince1970: 1474666555.0) //2016-09-23T14:35:55-0700

    // MARK: Enumeration
    Benchmark("nextThousandThursdaysInTheFourthWeekOfNovember") { benchmark in
        // This benchmark used to be nextThousandThanksgivings, but the name was deceiving since it does not compute the next thousand thanksgivings
        let components = DateComponents(month: 11, weekday: 5, weekOfMonth: 4)
        var count = 1000
        cal.enumerateDates(startingAfter: thanksgivingStart, matching: components, matchingPolicy: .nextTime) { result, exactMatch, stop in
            count -= 1
            if count == 0 {
                stop = true
            }
        }
    }

    Benchmark("nextThousandThanksgivings") { benchmark in
        var count = 1000
        cal.enumerateDates(startingAfter: thanksgivingStart, matching: thanksgivingComponents, matchingPolicy: .nextTime) { result, exactMatch, stop in
            count -= 1
            if count == 0 {
                stop = true
            }
        }
    }

    // Only available in Swift 6 for non-Darwin platforms, macOS 15 for Darwin
    #if compiler(>=6.0)
    if #available(macOS 15, *) {
        Benchmark("nextThousandThanksgivingsSequence") { benchmark in
            var count = 1000
            for _ in cal.dates(byMatching: thanksgivingComponents, startingAt: thanksgivingStart, matchingPolicy: .nextTime) {
                count -= 1
                if count == 0 {
                    break
                }
            }
        }

        Benchmark("RecurrenceRuleThanksgivings") { benchmark in
            var rule = Calendar.RecurrenceRule(calendar: cal, frequency: .yearly, end: .afterOccurrences(1000))
            rule.months = [11]
            rule.weekdays = [.nth(4, .thursday)]
            rule.matchingPolicy = .nextTime
            var count = 0
            for _ in rule.recurrences(of: thanksgivingStart) {
                count += 1
            }
            assert(count == 1000)
        }
        Benchmark("RecurrenceRuleThanksgivingMeals") { benchmark in
            var rule = Calendar.RecurrenceRule(calendar: cal, frequency: .yearly, end: .afterOccurrences(1000))
            rule.months = [11]
            rule.weekdays = [.nth(4, .thursday)]
            rule.hours = [14, 18]
            rule.matchingPolicy = .nextTime
            for date in rule.recurrences(of: thanksgivingStart) {
                Benchmark.blackHole(date)
            }
        }
        Benchmark("RecurrenceRuleLaborDay") { benchmark in
            var rule = Calendar.RecurrenceRule(calendar: cal, frequency: .yearly, end: .afterOccurrences(1000))
            rule.months = [9]
            rule.weekdays = [.nth(1, .monday)]
            rule.matchingPolicy = .nextTime
            for date in rule.recurrences(of: thanksgivingStart) {
                Benchmark.blackHole(date)
            }
        }
        Benchmark("RecurrenceRuleBikeParties") { benchmark in
            var rule = Calendar.RecurrenceRule(calendar: cal, frequency: .monthly, end: .afterOccurrences(1000))
            rule.weekdays = [.nth(1, .friday), .nth(-1, .friday)]
            rule.matchingPolicy = .nextTime
            for date in rule.recurrences(of: thanksgivingStart) {
                Benchmark.blackHole(date)
            }
        }
        Benchmark("RecurrenceRuleDailyWithTimes") { benchmark in
            var rule = Calendar.RecurrenceRule(calendar: cal, frequency: .daily, end: .afterOccurrences(1000))
            rule.hours = [9, 10]
            rule.minutes = [0, 30]
            rule.weekdays = [.every(.monday), .every(.tuesday), .every(.wednesday)]
            rule.matchingPolicy = .nextTime
            for date in rule.recurrences(of: thanksgivingStart) {
                Benchmark.blackHole(date)
            }
        }
    } // #available(macOS 15, *)
    #endif // swift(>=6.0)

    Benchmark("CurrentDateComponentsFromThanksgivings") { benchmark in
        var count = 1000
        currentCalendar.enumerateDates(startingAfter: thanksgivingStart, matching: thanksgivingComponents, matchingPolicy: .nextTime) { result, exactMatch, stop in
            count -= 1
            _ = currentCalendar.dateComponents([.era, .year, .month, .day, .hour, .minute, .second, .nanosecond, .weekday, .weekdayOrdinal, .quarter, .weekOfMonth, .weekOfYear, .yearForWeekOfYear, .calendar, .timeZone], from: result!)
            if count == 0 {
                stop = true
            }
        }
    }
    let testDates = {
        let date = Date(timeIntervalSince1970: 0)
        var dates = [Date]()
        dates.reserveCapacity(10000)
        for i in 0...10000 {
            dates.append(Date(timeInterval: Double(i * 3600), since: date))
        }
        return dates
    }()

    let testDatePairs = {
        let date = Date(timeIntervalSince1970: 0)
        var dates = [(Date, Date)]()
        dates.reserveCapacity(10000)
        for i in 0...10000 {
            let d1 = Date(timeInterval: Double(i * 3600), since: date)
            let d2 = Date(timeInterval: Double(i * -3657), since: d1)
            dates.append((d1, d2))
        }
        return dates
    }()

    Benchmark("NextDatesMatchingOnHour") { _ in
        for d in testDates {
            let t = currentCalendar.nextDate(after: d, matching: DateComponents(minute: 0, second: 0), matchingPolicy: .nextTime)
            blackHole(t)
        }
    }

    // MARK: - TimeZone dependent, no dst
    var calender_africa = Calendar(identifier: .gregorian)
    let lagos = TimeZone(identifier: "Africa/Accra")
    precondition(lagos != nil, "unexpected nil time zone")
    calender_africa.timeZone = lagos!
    Benchmark("next date matching - Non DST TimeZone") { _ in
        for d in testDates {
            let t = calender_africa.nextDate(after: d, matching: DateComponents(minute: 0, second: 0), matchingPolicy: .nextTime)
            blackHole(t)
        }
    }

    Benchmark("RecurrenceRuleDailyWithTimes - Non DST TimeZone") { benchmark in
        var rule = Calendar.RecurrenceRule(calendar: calender_africa, frequency: .daily, end: .afterOccurrences(1000))
        rule.hours = [9, 10]
        rule.minutes = [0, 30]
        rule.weekdays = [.every(.monday), .every(.tuesday), .every(.wednesday)]
        rule.matchingPolicy = .nextTime
        for date in rule.recurrences(of: thanksgivingStart) {
            Benchmark.blackHole(date)
        }
    }

    // MARK: - Allocations
    let reference = Date(timeIntervalSince1970: 1474666555.0) //2016-09-23T14:35:55-0700
    
    let allocationsConfiguration = Benchmark.Configuration(
        metrics: [.cpuTotal, .mallocCountTotal, .peakMemoryResident, .throughput],
        timeUnits: .nanoseconds,
        scalingFactor: .mega
    )

    Benchmark("allocationsForFixedCalendars", configuration: allocationsConfiguration) { benchmark in
        for _ in benchmark.scaledIterations {
            // Fixed calendar
            let cal = Calendar(identifier: .gregorian)
            let date = cal.date(byAdding: .day, value: 1, to: reference)
            assert(date != nil)
        }
    }
    
    Benchmark("allocationsForCurrentCalendar", configuration: allocationsConfiguration) { benchmark in
        for _ in benchmark.scaledIterations {
            // Current calendar
            let cal = Calendar.current
            let date = cal.date(byAdding: .day, value: 1, to: reference)
            assert(date != nil)
        }
    }
    
    Benchmark("allocationsForAutoupdatingCurrentCalendar", configuration: allocationsConfiguration) { benchmark in
        for _ in benchmark.scaledIterations {
            // Autoupdating current calendar
            let cal = Calendar.autoupdatingCurrent
            let date = cal.date(byAdding: .day, value: 1, to: reference)
            assert(date != nil)
        }
    }
    
    Benchmark("copyOnWritePerformance", configuration: allocationsConfiguration) { benchmark in
        var cal = Calendar(identifier: .gregorian)
        for i in benchmark.scaledIterations {
            cal.firstWeekday = i % 2
            assert(cal.firstWeekday == i % 2)
        }
    }
    
    Benchmark("copyOnWritePerformanceNoDiff", configuration: allocationsConfiguration) { benchmark in
        var cal = Calendar(identifier: .gregorian)
        let tz = TimeZone(secondsFromGMT: 1800)!
        for _ in benchmark.scaledIterations {
            cal.timeZone = tz
        }
    }
    
    Benchmark("allocationsForFixedLocale", configuration: allocationsConfiguration) { benchmark in
        // Fixed locale
        for _ in benchmark.scaledIterations {
            let loc = Locale(identifier: "en_US")
            let identifier = loc.identifier
            assert(identifier == "en_US")
        }
    }
    
    Benchmark("allocationsForCurrentLocale", configuration: allocationsConfiguration) { benchmark in
        // Current locale
        for _ in benchmark.scaledIterations {
            let loc = Locale.current
            let identifier = loc.identifier
            assert(identifier == "en_US")
        }
    }
    
    Benchmark("allocationsForAutoupdatingCurrentLocale", configuration: allocationsConfiguration) { benchmark in
        // Autoupdating current locale
        for _ in benchmark.scaledIterations {
            let loc = Locale.autoupdatingCurrent
            let identifier = loc.identifier
            assert(identifier == "en_US")
        }
    }
    // MARK: - Identifiers

    Benchmark("identifierFromComponents", configuration: .init(scalingFactor: .mega)) { benchmark in
        let c1 = ["kCFLocaleLanguageCodeKey" : "en"]
        let c2 = ["kCFLocaleLanguageCodeKey" : "zh",
                  "kCFLocaleScriptCodeKey" : "Hans",
                  "kCFLocaleCountryCodeKey" : "TW"]
        let c3 = ["kCFLocaleLanguageCodeKey" : "es",
                  "kCFLocaleScriptCodeKey" : "",
                  "kCFLocaleCountryCodeKey" : "409"]
        
        for _ in benchmark.scaledIterations {
            let id1 = Locale.identifier(fromComponents: c1)
            let id2 = Locale.identifier(fromComponents: c2)
            let id3 = Locale.identifier(fromComponents: c3)
            assert(id1.isEmpty == false)
            assert(id2.isEmpty == false)
            assert(id3.isEmpty == false)
        }
    }

    // MARK: - GregorianCalendar

    var gmtCalendr = Calendar(identifier: .gregorian)
    guard let gmtTimeZone = TimeZone(secondsFromGMT: 0) else {
        preconditionFailure("Unexpected nil TimeZone")
    }
    gmtCalendr.timeZone = gmtTimeZone // use gmt-based time zone so the result doesn't get overshadowed by TimeZone API

    // Adding and rolling a year are the paths that consult the era table, so they are measured separately from the day and time paths above.
    Benchmark("GregorianCalendar-date-byAdding-year", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in testDates {
            let next = gmtCalendr.date(byAdding: .year, value: 1, to: date)
            blackHole(next)
        }
    }

    Benchmark("GregorianCalendar-date-rolling-year", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in testDates {
            let rolled = gmtCalendr.date(byAdding: .year, value: 1, to: date, wrappingComponents: true)
            blackHole(rolled)
        }
    }

    Benchmark("GregorianCalendar-dateComponents-yearMonthBasedComponents", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in testDates {
            let dc = gmtCalendr.dateComponents([.era, .year, .month, .day, .hour, .minute, .second, .nanosecond], from: date)
            blackHole(dc)
        }
    }

    Benchmark("GregorianCalendar-dateComponents-calendarDayComparison", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in testDates {
            let dc = gmtCalendr.dateComponents([.year, .month, .day], from: date)
            blackHole(dc)
        }
    }

    Benchmark("GregorianCalendar-dateComponents-timestamps", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in testDates {
            let dc = gmtCalendr.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
            blackHole(dc)
        }
    }

    Benchmark("GregorianCalendar-dateComponents-timeValidation", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in testDates {
            let dc = gmtCalendr.dateComponents([.hour, .minute, .second], from: date)
            blackHole(dc)
        }
    }

    Benchmark("GregorianCalendar-dateComponents-anniversary", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in testDates {
            let dc = gmtCalendr.dateComponents([.month, .day], from: date)
            blackHole(dc)
        }
    }

    Benchmark("GregorianCalendar-dateComponents-year", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in testDates {
            let dc = gmtCalendr.dateComponents([.year], from: date)
            blackHole(dc)
        }
    }

    Benchmark("GregorianCalendar-dateComponents-week-based", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in testDates {
            let dc = gmtCalendr.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
            blackHole(dc)
        }
    }

    // MARK: - Current calendar

    let testDateComponents_ymd = {
        var results = [DateComponents]()
        for y in stride(from: 1650, to: 2080, by: 42) {
            for m in 1...12 {
                for d in stride(from: 1, to: 28, by: 6) {
                    let dc = DateComponents(year: y, month: m, day: d)
                    results.append(dc)
                }
            }
        }
        return results
    }()

    let testDateComponents_ymdhhmmss = {
        var results = [DateComponents]()
        for y in stride(from: 1650, to: 2080, by: 79) {
            for m in stride(from: 1, to: 12, by: 3) {
                for d in stride(from: 1, to: 28, by: 6) {
                    for hh in stride(from: 0, to: 23, by: 7) {
                        for mm in stride(from: 0, to: 60, by: 13) {
                            for ss in stride(from: 0, to: 60, by: 18) {
                                let dc = DateComponents(year: y, month: m, day: d, hour: hh, minute:mm, second: ss )
                                results.append(dc)
                            }
                        }
                    }
                }
            }
        }
        return results
    }()

    Benchmark("CurrentCalendar-date-from-DateComponents-ymd") { benchmark in
        for components in testDateComponents_ymd {
            let date = currentCalendar.date(from: components)
            blackHole(date)
        }
    }

    Benchmark("CurrentCalendar-date-from-DateComponents-ymdhhmmss") { benchmark in
        for components in testDateComponents_ymdhhmmss {
            let date = currentCalendar.date(from: components)
            blackHole(date)
        }
    }

    Benchmark("CurrentCalendar-dateComponents-yearMonthBasedComponents") { benchmark in
        for date in testDates {
            let dc = currentCalendar.dateComponents([.era, .year, .month, .day, .hour, .minute, .second, .nanosecond], from: date)
            blackHole(dc)
        }
    }

    Benchmark("CurrentCalendar-dateComponents-calendarDayComparison") { benchmark in
        for date in testDates {
            let dc = currentCalendar.dateComponents([.year, .month, .day], from: date)
            blackHole(dc)
        }
    }

    Benchmark("CurrentCalendar-dateComponents-timestamps") { benchmark in
        for date in testDates {
            let dc = currentCalendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
            blackHole(dc)
        }
    }

    Benchmark("CurrentCalendar-dateComponents-timeValidation") { benchmark in
        for date in testDates {
            let dc = currentCalendar.dateComponents([.hour, .minute, .second], from: date)
            blackHole(dc)
        }
    }

    Benchmark("CurrentCalendar-dateComponents-anniversary") { benchmark in
        for date in testDates {
            let dc = currentCalendar.dateComponents([.month, .day], from: date)
            blackHole(dc)
        }
    }

    Benchmark("CurrentCalendar-dateComponents-year") { benchmark in
        for date in testDates {
            let dc = currentCalendar.dateComponents([.year], from: date)
            blackHole(dc)
        }
    }

    Benchmark("CurrentCalendar-dateComponents-week-based") { benchmark in
        for date in testDates {
            let dc = currentCalendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
            blackHole(dc)
        }
    }

    Benchmark("CurrentCalendar-date-byAdding-day") { benchmark in
        for date in testDates {
            let nextDay = currentCalendar.date(byAdding: .day, value: 1, to: date)
            blackHole(nextDay)
            let previousDay = currentCalendar.date(byAdding: .day, value: 1, to: date)
            blackHole(previousDay)
        }
    }

    Benchmark("CurrentCalendar-date-byAdding-time") { benchmark in
        for date in testDates {
            let nextHour = currentCalendar.date(byAdding: .hour, value: 1, to: date)
            blackHole(nextHour)

            let nextHalfHour = currentCalendar.date(byAdding: .minute, value: 30, to: date)
            blackHole(nextHalfHour)
        }
    }

    Benchmark("CurrentCalendar-startOfDay") { benchmark in
        for date in testDates {
            let startOfDay = currentCalendar.startOfDay(for: date)
            blackHole(startOfDay)
        }
    }

    Benchmark("CurrentCalendar-isDateInToday") { benchmark in
        for testDate in testDates {
            let isInToday = currentCalendar.isDateInToday(testDate)
            blackHole(isInToday)
        }
    }

    Benchmark("CurrentCalendar-dateComponents-from-to-day") { benchmark in
        for (startDate, endDate) in testDatePairs {
            let difference = currentCalendar.dateComponents([.day], from: startDate, to: endDate)
            blackHole(difference)
        }
    }

    Benchmark("CurrentCalendar-dateComponents-from-to-time") { benchmark in
        for (from, to) in testDatePairs {
            let difference = currentCalendar.dateComponents([.hour, .minute], from: from, to: to)
            blackHole(difference)
        }
    }

    Benchmark("CurrentCalendar-dateComponents-from-to-datetime") { benchmark in
        for (from, to) in testDatePairs {
            let difference = currentCalendar.dateComponents([.year, .month, .day, .hour, .minute], from: from, to: to)
            blackHole(difference)
        }
    }

    Benchmark("CurrentCalendar-dateComponents-from-to-weekly") { benchmark in
        for (from, to) in testDatePairs {
            let difference = currentCalendar.dateComponents([.weekday, .hour, .minute, .second], from: from, to: to)
            blackHole(difference)
        }
    }

    Benchmark("CurrentCalendar-isDate-inSameDayAs-sameDay") { benchmark in
        for (i, date) in testDates[0..<testDates.count - 1].enumerated() {
            let nextDate = testDates[i]
            let sameDayCheck = currentCalendar.isDate(date, inSameDayAs: nextDate)
            blackHole(sameDayCheck)
        }
    }

    Benchmark("CurrentCalendar-isDate-inSameDayAs-notSameDay") { benchmark in
        for (date1, date2) in testDatePairs {
            let sameDayCheck = currentCalendar.isDate(date1, inSameDayAs: date2)
            blackHole(sameDayCheck)
        }
    }

    Benchmark("CurrentCalendar-compare-to-toGranularity-day-sameDay") { benchmark in
        for (i, date) in testDates[0..<testDates.count - 1].enumerated() {
            let nextDate = testDates[i + 1]
            let sameDayComparison = currentCalendar.compare(date, to: nextDate, toGranularity: .day)
            blackHole(sameDayComparison)
        }
    }

    Benchmark("CurrentCalendar-compare-to-toGranularity-day-notSameDay") { benchmark in
        for (date1, date2) in testDatePairs {
            let sameDayComparison = currentCalendar.compare(date1, to: date2, toGranularity: .day)
            blackHole(sameDayComparison)
        }
    }

    Benchmark("CurrentCalendar-compare-to-toGranularity-month") { benchmark in
        for (i, date) in testDates[0..<testDates.count - 1].enumerated() {
            let nextDate = testDates[i + 1]
            let sameDayComparison = currentCalendar.compare(date, to: nextDate, toGranularity: .month)
            blackHole(sameDayComparison)
        }
    }

    // MARK: - HebrewCalendar

    let hebrewCal = Calendar(identifier: .hebrew)
    let hebrewStart = Date(timeIntervalSince1970: 1474666555.0) // 2016-09-23T14:35:55-0700
    let hanukkahComponents = DateComponents(month: 3, day: 25) // Kislev 25 (civil month 3)

    Benchmark("HebrewCalendar-nextThousandHanukkahs") { benchmark in
        var count = 1000
        hebrewCal.enumerateDates(startingAfter: hebrewStart, matching: hanukkahComponents, matchingPolicy: .nextTime) { result, exactMatch, stop in
            count -= 1
            if count == 0 {
                stop = true
            }
        }
    }

    Benchmark("HebrewCalendar-allocationsForFixedCalendar", configuration: allocationsConfiguration) { benchmark in
        for _ in benchmark.scaledIterations {
            let cal = Calendar(identifier: .hebrew)
            let date = cal.date(byAdding: .day, value: 1, to: hebrewStart)
            blackHole(date)
        }
    }

    Benchmark("HebrewCalendar-copyOnWritePerformance", configuration: allocationsConfiguration) { benchmark in
        var cal = Calendar(identifier: .hebrew)
        for i in benchmark.scaledIterations {
            cal.firstWeekday = (i % 2) + 1
            blackHole(cal.firstWeekday)
        }
    }

    let hebrewTestDates = {
        let date = Date(timeIntervalSince1970: 1474666555.0)
        var dates = [Date]()
        dates.reserveCapacity(10000)
        for i in 0...10000 {
            dates.append(Date(timeInterval: Double(i * 86400), since: date))
        }
        return dates
    }()

    Benchmark("HebrewCalendar-dateComponents-yearMonthDay", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in hebrewTestDates {
            let dc = hebrewCal.dateComponents([.year, .month, .day], from: date)
            blackHole(dc)
        }
    }

    Benchmark("HebrewCalendar-roundTripDateComponents", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in hebrewTestDates {
            let comps = hebrewCal.dateComponents([.year, .month, .day], from: date)
            let rt = hebrewCal.date(from: comps)
            blackHole(rt)
        }
    }

    // MARK: - ChineseCalendar

    var chineseCal = Calendar(identifier: .chinese)
    chineseCal.timeZone = .gmt
    let chineseStart = Date(timeIntervalSince1970: 1474666555.0) // 2016-09-23T14:35:55-0700
    let chineseNewYearComponents = DateComponents(month: 1, day: 1)

    let (chineseBirthdayCalendar, chineseBirthdayComponents) = {
        var calendar = Calendar(identifier: .chinese)
        calendar.timeZone = .gmt
        var components = DateComponents(calendar: calendar, timeZone: TimeZone(identifier: "America/Los_Angeles"), month: 9, day: 1)
        components.isLeapMonth = true
        return (components.calendar, components)
    }()
    let chineseBirthdayStart = Date(timeIntervalSinceReferenceDate: -12_496_550_400) // 1605-01-01 00:00:00 UTC

    for (policyName, matchingPolicy) in [("", Calendar.MatchingPolicy.strict), ("NextTime", .nextTime)] {
        let expectedBirthday: Double = matchingPolicy == .strict ? -28_186_330_022 : -12_533_242_022
        Benchmark("ChineseCalendar-yearlessLeapMonthBirthday\(policyName)", configuration: .init(warmupIterations: 0, scalingFactor: .one, maxDuration: .seconds(30), maxIterations: 3)) { benchmark in
            guard let chineseBirthdayCalendar else {
                benchmark.error("Missing calendar for the yearless leap-month birthday")
                return
            }
            var foundDate: Date?
            var foundExactMatch = false
            chineseBirthdayCalendar.enumerateDates(startingAfter: chineseBirthdayStart, matching: chineseBirthdayComponents, matchingPolicy: matchingPolicy, direction: .backward) { result, exactMatch, stop in
                foundDate = result
                foundExactMatch = exactMatch
                stop = true
            }
            benchmark.stopMeasurement()
            if foundExactMatch != (matchingPolicy == .strict) || foundDate?.timeIntervalSinceReferenceDate != expectedBirthday {
                benchmark.error("Unexpected date for the yearless leap-month birthday")
            }
        }

        #if compiler(>=6.0)
        if #available(macOS 15, *) {
            Benchmark("ChineseCalendar-yearlessLeapMonthBirthdaySequence\(policyName)", configuration: .init(warmupIterations: 0, scalingFactor: .one, maxDuration: .seconds(30), maxIterations: 3)) { benchmark in
                guard let chineseBirthdayCalendar else {
                    benchmark.error("Missing calendar for the yearless leap-month birthday")
                    return
                }
                var dates = chineseBirthdayCalendar.dates(byMatching: chineseBirthdayComponents, startingAt: chineseBirthdayStart, matchingPolicy: matchingPolicy, direction: .backward).makeIterator()
                let foundDate = dates.next()
                benchmark.stopMeasurement()
                if foundDate?.timeIntervalSinceReferenceDate != expectedBirthday {
                    benchmark.error("Unexpected date for the yearless leap-month birthday")
                }
            }
        }
        #endif
    }

    Benchmark("ChineseCalendar-nextThousandNewYears") { benchmark in
        var count = 1000
        chineseCal.enumerateDates(startingAfter: chineseStart, matching: chineseNewYearComponents, matchingPolicy: .nextTime) { result, exactMatch, stop in
            count -= 1
            if count == 0 {
                stop = true
            }
        }
    }

    Benchmark("ChineseCalendar-allocationsForFixedCalendar", configuration: allocationsConfiguration) { benchmark in
        for _ in benchmark.scaledIterations {
            let cal = Calendar(identifier: .chinese)
            let date = cal.date(byAdding: .day, value: 1, to: chineseStart)
            blackHole(date)
        }
    }

    Benchmark("ChineseCalendar-copyOnWritePerformance", configuration: allocationsConfiguration) { benchmark in
        var cal = Calendar(identifier: .chinese)
        for i in benchmark.scaledIterations {
            cal.firstWeekday = (i % 2) + 1
            blackHole(cal.firstWeekday)
        }
    }

    let chineseTestDates = {
        let date = Date(timeIntervalSince1970: 1474666555.0)
        var dates = [Date]()
        dates.reserveCapacity(10000)
        for i in 0...10000 {
            dates.append(Date(timeInterval: Double(i * 86400), since: date))
        }
        return dates
    }()

    Benchmark("ChineseCalendar-dateComponents-yearMonthDay", configuration: .init(scalingFactor: .mega)) { benchmark in
        var yearSum = 0
        var monthSum = 0
        var daySum = 0
        for date in chineseTestDates {
            let dc = chineseCal.dateComponents([.year, .month, .day], from: date)
            yearSum += dc.year ?? 0
            monthSum += dc.month ?? 0
            daySum += dc.day ?? 0
            blackHole(dc)
        }
        benchmark.stopMeasurement()
        if yearSum != 467_597 || monthSum != 65_020 || daySum != 152_708 {
            benchmark.error("Unexpected modern Chinese date components")
        }
    }

    Benchmark("ChineseCalendar-roundTripDateComponents", configuration: .init(scalingFactor: .mega)) { benchmark in
        var timestampSum = 0.0
        for date in chineseTestDates {
            var comps = chineseCal.dateComponents([.year, .month, .day, .era], from: date)
            comps.isLeapMonth = chineseCal.dateComponents([.month], from: date).isLeapMonth
            let rt = chineseCal.date(from: comps)
            timestampSum += rt?.timeIntervalSinceReferenceDate ?? 0
            blackHole(rt)
        }
        benchmark.stopMeasurement()
        if timestampSum != 9_283_744_281_600 {
            benchmark.error("Unexpected modern Chinese round-trip dates")
        }
    }

    var chineseFallbackCalendar = Calendar(identifier: .chinese)
    chineseFallbackCalendar.timeZone = .gmt
    // Each order performs the same 512 conversions, with no Chinese conversions during setup.
    // The second pair also collides in a four-slot direct map.
    let chineseFallbackNewYear1776 = Date(timeIntervalSinceReferenceDate: -7_096_075_200)
    let chineseFallbackPairs: [(String, Date, Int, Int)] = [
        ("1776And1814", Date(timeIntervalSinceReferenceDate: -5_899_435_200), 75, 11),
        ("1776And2148", Date(timeIntervalSinceReferenceDate: 4_643_179_200), 80, 45),
    ]
    for (pairName, secondDate, secondEra, secondYear) in chineseFallbackPairs {
        let firstInput = (chineseFallbackNewYear1776, 74, 33)
        let secondInput = (secondDate, secondEra, secondYear)
        let grouped = Array(repeating: firstInput, count: 256) + Array(repeating: secondInput, count: 256)
        let alternating = (0..<512).map { $0.isMultiple(of: 2) ? firstInput : secondInput }
        for (orderName, inputs) in [("Grouped", grouped), ("Alternating", alternating)] {
            Benchmark("ChineseCalendar-fallback\(pairName)\(orderName)", configuration: .init(metrics: [.wallClock, .cpuTotal], warmupIterations: 0, scalingFactor: .one, maxIterations: 3)) { benchmark in
                var values = [DateComponents]()
                values.reserveCapacity(inputs.count)
                for (date, _, _) in inputs {
                    values.append(chineseFallbackCalendar.dateComponents([.era, .year, .month, .day, .isLeapMonth], from: date))
                }
                benchmark.stopMeasurement()
                for ((_, era, year), value) in zip(inputs, values) {
                    if value.era != era || value.year != year || value.month != 1
                        || value.day != 1 || value.isLeapMonth != false {
                        benchmark.error("Unexpected fallback Chinese New Year components")
                    }
                }
            }
        }
    }
    let chineseFallbackDates = (0..<64).map {
        Date(timeIntervalSinceReferenceDate: -6_341_716_800 + Double($0 * 86400)) // 1800-01-15 noon UTC onward
    }
    Benchmark("ChineseCalendar-fallbackDateComponents", configuration: .init(warmupIterations: 0, scalingFactor: .one, maxIterations: 3)) { benchmark in
        var values = [DateComponents]()
        for date in chineseFallbackDates {
            values.append(chineseFallbackCalendar.dateComponents([.era, .year, .month, .day, .isLeapMonth], from: date))
        }
        benchmark.stopMeasurement()
        for (date, value) in zip(chineseFallbackDates, values) {
            var components = value
            components.hour = chineseFallbackCalendar.component(.hour, from: date)
            components.minute = chineseFallbackCalendar.component(.minute, from: date)
            components.second = chineseFallbackCalendar.component(.second, from: date)
            if chineseFallbackCalendar.date(from: components) != date { benchmark.error("Fallback conversion did not round trip") }
        }
    }
    let chineseWideFallbackDates = (0..<64).map {
        Date(timeIntervalSinceReferenceDate: -7_288_848_000 + Double($0 * 365 * 86400)) // 1770-01-10 08:00 UTC, then 365-day steps
    }
    Benchmark("ChineseCalendar-fallbackWideDateComponents", configuration: .init(warmupIterations: 0, scalingFactor: .one, maxIterations: 3)) { benchmark in
        var values = [DateComponents]()
        for date in chineseWideFallbackDates {
            values.append(chineseFallbackCalendar.dateComponents([.era, .year, .month, .day, .isLeapMonth, .hour, .minute, .second], from: date))
        }
        benchmark.stopMeasurement()
        for (date, components) in zip(chineseWideFallbackDates, values) {
            if chineseFallbackCalendar.date(from: components) != date { benchmark.error("Wide fallback conversion did not round trip") }
        }
    }
    let chineseOrdinaryComponents = DateComponents(month: 1, day: 1)
    Benchmark("ChineseCalendar-fallbackOrdinarySearch", configuration: .init(warmupIterations: 0, scalingFactor: .one, maxIterations: 3)) { benchmark in
        let result = chineseFallbackCalendar.nextDate(after: chineseBirthdayStart, matching: chineseOrdinaryComponents, matchingPolicy: .nextTime)
        benchmark.stopMeasurement()
        if result?.timeIntervalSinceReferenceDate != -12_492_403_200 {
            benchmark.error("Unexpected ordinary Chinese New Year")
        }
    }

    // MARK: - Fixed month calendars (Coptic, Ethiopic, Persian, Indian)

    // These five share one class. Coptic and Persian differ the most in their rules, so they stand for all five.
    let arithmeticStart = Date(timeIntervalSince1970: 1474666555.0) // 2016-09-23T14:35:55-0700

    let arithmeticTestDates = {
        let date = Date(timeIntervalSince1970: 1474666555.0)
        var dates = [Date]()
        dates.reserveCapacity(10000)
        for i in 0...10000 {
            dates.append(Date(timeInterval: Double(i * 86400), since: date))
        }
        return dates
    }()

    let copticCal = Calendar(identifier: .coptic)
    let persianCal = Calendar(identifier: .persian)
    let copticMonthThirteenComponents = DateComponents(month: 13, day: 5)
    let persianNewYearComponents = DateComponents(month: 1, day: 1)

    Benchmark("CopticCalendar-nextThousandMonthThirteenths") { benchmark in
        var count = 1000
        copticCal.enumerateDates(startingAfter: arithmeticStart, matching: copticMonthThirteenComponents, matchingPolicy: .nextTime) { result, exactMatch, stop in
            count -= 1
            if count == 0 {
                stop = true
            }
        }
    }

    Benchmark("CopticCalendar-allocationsForFixedCalendar", configuration: allocationsConfiguration) { benchmark in
        for _ in benchmark.scaledIterations {
            let cal = Calendar(identifier: .coptic)
            let date = cal.date(byAdding: .day, value: 1, to: arithmeticStart)
            blackHole(date)
        }
    }

    Benchmark("CopticCalendar-copyOnWritePerformance", configuration: allocationsConfiguration) { benchmark in
        var cal = Calendar(identifier: .coptic)
        for i in benchmark.scaledIterations {
            cal.firstWeekday = (i % 2) + 1
            blackHole(cal.firstWeekday)
        }
    }

    Benchmark("CopticCalendar-dateComponents-yearMonthDay", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in arithmeticTestDates {
            let components = copticCal.dateComponents([.year, .month, .day], from: date)
            blackHole(components)
        }
    }

    Benchmark("CopticCalendar-roundTripDateComponents", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in arithmeticTestDates {
            let components = copticCal.dateComponents([.era, .year, .month, .day], from: date)
            let roundTrip = copticCal.date(from: components)
            blackHole(roundTrip)
        }
    }

    Benchmark("PersianCalendar-nextThousandNewYears") { benchmark in
        var count = 1000
        persianCal.enumerateDates(startingAfter: arithmeticStart, matching: persianNewYearComponents, matchingPolicy: .nextTime) { result, exactMatch, stop in
            count -= 1
            if count == 0 {
                stop = true
            }
        }
    }

    Benchmark("PersianCalendar-dateComponents-yearMonthDay", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in arithmeticTestDates {
            let components = persianCal.dateComponents([.year, .month, .day], from: date)
            blackHole(components)
        }
    }

    Benchmark("PersianCalendar-roundTripDateComponents", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in arithmeticTestDates {
            let components = persianCal.dateComponents([.era, .year, .month, .day], from: date)
            let roundTrip = persianCal.date(from: components)
            blackHole(roundTrip)
        }
    }

    // Islamic tabular is civil with another first day, so civil stands for both. The test dates lie inside the Umm al-Qura table.
    let islamicCivilCal = Calendar(identifier: .islamicCivil)
    let islamicUmmAlQuraCal = Calendar(identifier: .islamicUmmAlQura)
    let ramadanComponents = DateComponents(month: 9, day: 1)

    Benchmark("IslamicCivilCalendar-nextThousandRamadans") { benchmark in
        var count = 1000
        islamicCivilCal.enumerateDates(startingAfter: arithmeticStart, matching: ramadanComponents, matchingPolicy: .nextTime) { result, exactMatch, stop in
            count -= 1
            if count == 0 {
                stop = true
            }
        }
    }

    Benchmark("IslamicCivilCalendar-dateComponents-yearMonthDay", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in arithmeticTestDates {
            let components = islamicCivilCal.dateComponents([.year, .month, .day], from: date)
            blackHole(components)
        }
    }

    Benchmark("IslamicCivilCalendar-roundTripDateComponents", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in arithmeticTestDates {
            let components = islamicCivilCal.dateComponents([.era, .year, .month, .day], from: date)
            let roundTrip = islamicCivilCal.date(from: components)
            blackHole(roundTrip)
        }
    }

    Benchmark("IslamicUmmAlQuraCalendar-nextThousandRamadans") { benchmark in
        var count = 1000
        islamicUmmAlQuraCal.enumerateDates(startingAfter: arithmeticStart, matching: ramadanComponents, matchingPolicy: .nextTime) { result, exactMatch, stop in
            count -= 1
            if count == 0 {
                stop = true
            }
        }
    }

    Benchmark("IslamicUmmAlQuraCalendar-dateComponents-yearMonthDay", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in arithmeticTestDates {
            let components = islamicUmmAlQuraCal.dateComponents([.year, .month, .day], from: date)
            blackHole(components)
        }
    }

    Benchmark("IslamicUmmAlQuraCalendar-roundTripDateComponents", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in arithmeticTestDates {
            let components = islamicUmmAlQuraCal.dateComponents([.era, .year, .month, .day], from: date)
            let roundTrip = islamicUmmAlQuraCal.date(from: components)
            blackHole(roundTrip)
        }
    }

    let islamicCal = Calendar(identifier: .islamic)

    Benchmark("IslamicCalendar-nextThousandRamadans") { benchmark in
        var count = 1000
        islamicCal.enumerateDates(startingAfter: arithmeticStart, matching: ramadanComponents, matchingPolicy: .nextTime) { result, exactMatch, stop in
            count -= 1
            if count == 0 {
                stop = true
            }
        }
    }

    Benchmark("IslamicCalendar-dateComponents-yearMonthDay", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in arithmeticTestDates {
            let components = islamicCal.dateComponents([.year, .month, .day], from: date)
            blackHole(components)
        }
    }

    Benchmark("IslamicCalendar-roundTripDateComponents", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in arithmeticTestDates {
            let components = islamicCal.dateComponents([.era, .year, .month, .day], from: date)
            let roundTrip = islamicCal.date(from: components)
            blackHole(roundTrip)
        }
    }

    // MARK: - Gregorian-family calendars (Buddhist, Japanese, ROC)

    // These three share one era-table engine over `_CalendarGregorian`, so they are benchmarked against the same dates to make the relabeling cost comparable.
    let gregorianFamilyStart = Date(timeIntervalSince1970: 1474666555.0) // 2016-09-23T14:35:55-0700

    let gregorianFamilyTestDates = {
        let date = Date(timeIntervalSince1970: 1474666555.0)
        var dates = [Date]()
        dates.reserveCapacity(10000)
        for i in 0...10000 {
            dates.append(Date(timeInterval: Double(i * 86400), since: date))
        }
        return dates
    }()

    let buddhistCal = Calendar(identifier: .buddhist)
    let japaneseCal = Calendar(identifier: .japanese)
    let rocCal = Calendar(identifier: .republicOfChina)

    let songkranComponents = DateComponents(month: 4, day: 13) // Songkran (Thai New Year)
    let childrensDayComponents = DateComponents(month: 5, day: 5) // Kodomo no Hi (Children's Day)
    let doubleTenComponents = DateComponents(month: 10, day: 10) // National Day of the Republic of China

    Benchmark("BuddhistCalendar-nextThousandSongkrans") { benchmark in
        var count = 1000
        buddhistCal.enumerateDates(startingAfter: gregorianFamilyStart, matching: songkranComponents, matchingPolicy: .nextTime) { result, exactMatch, stop in
            count -= 1
            if count == 0 {
                stop = true
            }
        }
    }

    Benchmark("BuddhistCalendar-allocationsForFixedCalendar", configuration: allocationsConfiguration) { benchmark in
        for _ in benchmark.scaledIterations {
            let cal = Calendar(identifier: .buddhist)
            let date = cal.date(byAdding: .day, value: 1, to: gregorianFamilyStart)
            blackHole(date)
        }
    }

    Benchmark("BuddhistCalendar-copyOnWritePerformance", configuration: allocationsConfiguration) { benchmark in
        var cal = Calendar(identifier: .buddhist)
        for i in benchmark.scaledIterations {
            cal.firstWeekday = (i % 2) + 1
            blackHole(cal.firstWeekday)
        }
    }

    Benchmark("BuddhistCalendar-dateComponents-eraYearMonthDay", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in gregorianFamilyTestDates {
            let components = buddhistCal.dateComponents([.era, .year, .month, .day], from: date)
            blackHole(components)
        }
    }

    Benchmark("BuddhistCalendar-roundTripDateComponents", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in gregorianFamilyTestDates {
            let components = buddhistCal.dateComponents([.era, .year, .month, .day], from: date)
            let roundTripped = buddhistCal.date(from: components)
            blackHole(roundTripped)
        }
    }

    Benchmark("JapaneseCalendar-nextThousandChildrensDays") { benchmark in
        var count = 1000
        japaneseCal.enumerateDates(startingAfter: gregorianFamilyStart, matching: childrensDayComponents, matchingPolicy: .nextTime) { result, exactMatch, stop in
            count -= 1
            if count == 0 {
                stop = true
            }
        }
    }

    Benchmark("JapaneseCalendar-allocationsForFixedCalendar", configuration: allocationsConfiguration) { benchmark in
        for _ in benchmark.scaledIterations {
            let cal = Calendar(identifier: .japanese)
            let date = cal.date(byAdding: .day, value: 1, to: gregorianFamilyStart)
            blackHole(date)
        }
    }

    Benchmark("JapaneseCalendar-copyOnWritePerformance", configuration: allocationsConfiguration) { benchmark in
        var cal = Calendar(identifier: .japanese)
        for i in benchmark.scaledIterations {
            cal.firstWeekday = (i % 2) + 1
            blackHole(cal.firstWeekday)
        }
    }

    // The Japanese era table is the largest in the family, so this is the worst case for the era lookup.
    Benchmark("JapaneseCalendar-dateComponents-eraYearMonthDay", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in gregorianFamilyTestDates {
            let components = japaneseCal.dateComponents([.era, .year, .month, .day], from: date)
            blackHole(components)
        }
    }

    Benchmark("JapaneseCalendar-roundTripDateComponents", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in gregorianFamilyTestDates {
            let components = japaneseCal.dateComponents([.era, .year, .month, .day], from: date)
            let roundTripped = japaneseCal.date(from: components)
            blackHole(roundTripped)
        }
    }

    Benchmark("ROCCalendar-nextThousandNationalDays") { benchmark in
        var count = 1000
        rocCal.enumerateDates(startingAfter: gregorianFamilyStart, matching: doubleTenComponents, matchingPolicy: .nextTime) { result, exactMatch, stop in
            count -= 1
            if count == 0 {
                stop = true
            }
        }
    }

    Benchmark("ROCCalendar-allocationsForFixedCalendar", configuration: allocationsConfiguration) { benchmark in
        for _ in benchmark.scaledIterations {
            let cal = Calendar(identifier: .republicOfChina)
            let date = cal.date(byAdding: .day, value: 1, to: gregorianFamilyStart)
            blackHole(date)
        }
    }

    Benchmark("ROCCalendar-copyOnWritePerformance", configuration: allocationsConfiguration) { benchmark in
        var cal = Calendar(identifier: .republicOfChina)
        for i in benchmark.scaledIterations {
            cal.firstWeekday = (i % 2) + 1
            blackHole(cal.firstWeekday)
        }
    }

    Benchmark("ROCCalendar-dateComponents-eraYearMonthDay", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in gregorianFamilyTestDates {
            let components = rocCal.dateComponents([.era, .year, .month, .day], from: date)
            blackHole(components)
        }
    }

    Benchmark("ROCCalendar-roundTripDateComponents", configuration: .init(scalingFactor: .mega)) { benchmark in
        for date in gregorianFamilyTestDates {
            let components = rocCal.dateComponents([.era, .year, .month, .day], from: date)
            let roundTripped = rocCal.date(from: components)
            blackHole(roundTripped)
        }
    }
}

