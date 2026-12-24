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

import Testing

#if FOUNDATION_FRAMEWORK
@testable import Foundation
#else
@testable import FoundationEssentials
#endif

// Direct unit tests for `_CalendarHebrew` (bypassing `Calendar` / router).
// Exercises the core algorithm before we flip the router in `_calendarClass`.
@Suite("Hebrew Calendar")
private struct HebrewCalendarTests {

    private func makeCalendar() -> _CalendarHebrew {
        _CalendarHebrew(
            identifier: .hebrew,
            timeZone: .gmt,
            locale: nil,
            firstWeekday: nil,
            minimumDaysInFirstWeek: nil,
            gregorianStartDate: nil
        )
    }

    // MARK: - Arithmetic primitives

    @Test func leapYears_metonicCycle() {
        // Metonic cycle: leap at positions 3, 6, 8, 11, 14, 17, 19.
        // Year 5785 ended Sep 22, 2025 (AM), so 5786 began Sep 23, 2025.
        // Leap years in the current 19-year cycle (5777-5795):
        //   5779 = pos 3,  5782 = pos 6,  5784 = pos 8,
        //   5787 = pos 11, 5790 = pos 14, 5793 = pos 17, 5795 = pos 19.
        for leap in [5779, 5782, 5784, 5787, 5790, 5793, 5795] {
            #expect(HebrewArithmetic.isLeapYear(Int32(leap)), "expected \(leap) to be leap")
        }
        for common in [5777, 5778, 5780, 5781, 5783, 5785, 5786, 5788, 5789, 5791, 5792, 5794] {
            #expect(!HebrewArithmetic.isLeapYear(Int32(common)), "expected \(common) to be common")
        }
    }

    @Test func monthsInYear() {
        #expect(HebrewArithmetic.monthsInYear(5786) == 12)   // common
        #expect(HebrewArithmetic.monthsInYear(5787) == 13)   // leap
    }

    @Test func daysInYear_bounds() {
        // Every Hebrew year has 353, 354, 355, 383, 384, or 385 days.
        let valid: Set<UInt16> = [353, 354, 355, 383, 384, 385]
        for y: Int32 in 5780...5800 {
            let d = HebrewArithmetic.daysInYear(y)
            #expect(valid.contains(d), "year \(y) has \(d) days — out of range")
        }
    }

    // MARK: - Round-trip via _CalendarHebrew

    // Verify (y, m, d) → Date → (y, m, d) preserves the original triple.
    // Uses Foundation's stable / ICU-style month numbering:
    //   1=Tishrei, 2=Cheshvan, 3=Kislev, 4=Tevet, 5=Shevat,
    //   6=Adar I (leap only), 7=Adar (common) / Adar II (leap),
    //   8=Nisan, 9=Iyyar, 10=Sivan, 11=Tammuz, 12=Av, 13=Elul
    @Test func roundTrip_civilComponents() {
        let cal = makeCalendar()
        let cases: [(year: Int, month: Int, day: Int)] = [
            // Common year 5786
            (5786, 1, 1),    // Tishrei 1
            (5786, 3, 25),   // Kislev 25 (Hanukkah start)
            (5786, 7, 1),    // Adar 1 (common year)
            (5786, 8, 15),   // Nisan 15 (Passover)
            (5786, 13, 29),  // Elul 29 (last day of common year)
            // Leap year 5787
            (5787, 6, 1),    // Adar I 1 (leap only)
            (5787, 7, 1),    // Adar II 1 (leap)
            (5787, 8, 15),   // Nisan 15 (leap — Nisan still month 8)
            (5787, 13, 29),  // Elul 29 (last day of leap year)
            // Extreme values
            (1, 1, 1),       // Year 1 AM
            (4000, 7, 29),   // Late Adar in common year 4000
        ]
        for (y, m, d) in cases {
            var dc = DateComponents()
            dc.era = 0   // Hebrew AM era (ICU convention: 0-based)
            dc.year = y
            dc.month = m
            dc.day = d
            dc.hour = 12
            dc.timeZone = .gmt

            guard let date = cal.date(from: dc) else {
                Issue.record("date(from:) returned nil for (\(y),\(m),\(d))")
                continue
            }
            let back = cal.dateComponents([.year, .month, .day, .hour], from: date, in: .gmt)
            #expect(back.year == y, "year mismatch for (\(y),\(m),\(d)): got \(String(describing: back.year))")
            #expect(back.month == m, "month mismatch for (\(y),\(m),\(d)): got \(String(describing: back.month))")
            #expect(back.day == d, "day mismatch for (\(y),\(m),\(d)): got \(String(describing: back.day))")
            #expect(back.hour == 12, "hour mismatch for (\(y),\(m),\(d)): got \(String(describing: back.hour))")
        }
    }

    // Expected values taken from the ICU-backed calendar.
    @Test func dateFromWeekYearComponents() throws {
        let cal = makeCalendar()
        // (yearForWeekOfYear, weekOfYear, weekday, expected year, month, day)
        let cases: [(Int, Int, Int, Int, Int, Int)] = [
            (5779, 16, 2, 5779, 4, 16),
            (5779, 1, 1, 5778, 13, 29),   // week 1 begins in the previous calendar year
            (5779, 30, 7, 5779, 8, 1),
            (5780, 52, 4, 5781, 1, 5),    // a week past the end of the week-year runs on, it is not clamped
            (4656, 10, 6, 4656, 3, 8),
            (4651, 38, 5, 4651, 10, 21),
        ]
        for (weekYear, weekOfYear, weekday, wantYear, wantMonth, wantDay) in cases {
            var dc = DateComponents()
            dc.era = 0
            dc.yearForWeekOfYear = weekYear
            dc.weekOfYear = weekOfYear
            dc.weekday = weekday
            dc.hour = 12
            dc.timeZone = .gmt

            let date = try #require(cal.date(from: dc), "date(from:) returned nil for yWoY \(weekYear) woY \(weekOfYear) weekday \(weekday)")
            let back = cal.dateComponents([.year, .month, .day, .weekday, .hour], from: date, in: .gmt)
            let label = "yWoY \(weekYear) woY \(weekOfYear) weekday \(weekday)"
            #expect(back.year == wantYear, "\(label): year \(String(describing: back.year)), wanted \(wantYear)")
            #expect(back.month == wantMonth, "\(label): month \(String(describing: back.month)), wanted \(wantMonth)")
            #expect(back.day == wantDay, "\(label): day \(String(describing: back.day)), wanted \(wantDay)")
            #expect(back.weekday == weekday, "\(label): weekday \(String(describing: back.weekday))")
            #expect(back.hour == 12, "\(label): hour \(String(describing: back.hour))")
        }
    }

    // Week fields read from a date must return that date when passed back. `firstWeekday` and `minimumDaysInFirstWeek` are varied because the first week of a year depends on both.
    @Test func weekYearComponentsRoundTrip() {
        var failures: [String] = []
        for (firstWeekday, minimumDays) in [(nil, nil), (2, 4), (7, 1), (4, 7)] as [(Int?, Int?)] {
            let cal = _CalendarHebrew(identifier: .hebrew, timeZone: .gmt, locale: nil, firstWeekday: firstWeekday, minimumDaysInFirstWeek: minimumDays, gregorianStartDate: nil)
            let config = "fw \(firstWeekday.map(String.init) ?? "default")/md \(minimumDays.map(String.init) ?? "default")"
            // Midday on 2001-01-01 GMT, then one step per day.
            let start = Date(timeIntervalSinceReferenceDate: 43_200)
            for dayOffset in 0..<(20 * 365) {
                let date = start + Double(dayOffset) * 86400
                let read = cal.dateComponents([.era, .yearForWeekOfYear, .weekOfYear, .weekday, .hour], from: date, in: .gmt)
                var dc = DateComponents()
                dc.era = read.era
                dc.yearForWeekOfYear = read.yearForWeekOfYear
                dc.weekOfYear = read.weekOfYear
                dc.weekday = read.weekday
                dc.hour = read.hour
                dc.timeZone = .gmt
                guard let back = cal.date(from: dc) else {
                    failures.append("\(config) day \(dayOffset): nil")
                    continue
                }
                if back != date { failures.append("\(config) day \(dayOffset): off by \(back.timeIntervalSince(date) / 86400) days") }
            }
        }
        #expect(failures.isEmpty, "\(failures.count) failures, first few: \(failures.prefix(5))")
    }

    // MARK: - Differences and adds with large values

    // 2,314,814 days lie between these dates, the same as for the Gregorian calendar.
    @Test func dayDifferenceOfMoreThanAMillionDays() {
        let difference = makeCalendar().dateComponents([.day], from: Date(timeIntervalSinceReferenceDate: -1e11), to: Date(timeIntervalSinceReferenceDate: 1e11))
        #expect(difference.day == 2_314_814)
    }

    // The count of nanoseconds over 317 years is limited to the range of Int32, like the Gregorian calendar.
    @Test func nanosecondDifferenceOverCenturies() {
        let difference = makeCalendar().dateComponents([.nanosecond], from: Date(timeIntervalSinceReferenceDate: 0), to: Date(timeIntervalSinceReferenceDate: 1e10))
        #expect(difference.nanosecond == Int(Int32.max))
    }

    @Test func weekAddThatOverflowsGivesNil() {
        #expect(makeCalendar().date(byAdding: DateComponents(weekOfYear: Int.max / 2), to: Date(timeIntervalSinceReferenceDate: 0), wrappingComponents: false) == nil)
    }

    // The same week and weekday, a million week years later.
    @Test func weekYearAddOfAMillionYears() {
        let date = makeCalendar().date(byAdding: DateComponents(yearForWeekOfYear: 1_000_000), to: Date(timeIntervalSinceReferenceDate: 0), wrappingComponents: false)
        #expect(date == Date(timeIntervalSinceReferenceDate: 31_557_325_161_600))
    }

    // The reference date is in the week year 5761, so this add lands in the week year Int32.max, the last one that the Hebrew arithmetic holds.
    @Test func weekYearAddToTheLastYear() {
        let date = makeCalendar().date(byAdding: DateComponents(yearForWeekOfYear: Int(Int32.max) - 5761), to: Date(timeIntervalSinceReferenceDate: 0), wrappingComponents: false)
        #expect(date == Date(timeIntervalSinceReferenceDate: 6.77686585199904e16))
    }

    // An amount that overflows, and a week year after Int32.max.
    @Test(arguments: [Int.min, Int(Int32.max) - 5761 + 1])
    func weekYearAddThatOverflowsGivesNil(_ amount: Int) {
        #expect(makeCalendar().date(byAdding: DateComponents(yearForWeekOfYear: amount), to: Date(timeIntervalSinceReferenceDate: 0), wrappingComponents: false) == nil)
    }

    // The length of the year Int32.max needs the start of the next year, which only an Int64 year holds.
    @Test func dateInTheLastYear() {
        #expect(makeCalendar().date(from: DateComponents(year: Int(Int32.max), month: 1, day: 1)) == Date(timeIntervalSinceReferenceDate: 6.77686585119552e16))
    }

    // Omitting year defaults to year 1 (era 0, Tishri 1), matching ICU and _CalendarChinese.
    @Test func dateWithOmittedYearDefaultsToYear1() {
        let cal = makeCalendar()
        let date = cal.date(from: DateComponents(hour: 10, minute: 30))
        #expect(date == Date(timeIntervalSinceReferenceDate: -181_778_045_400))
        if let date {
            let comps = cal.dateComponents([.era, .year, .month, .day, .hour, .minute], from: date, in: .gmt)
            #expect(comps.era == 0)
            #expect(comps.year == 1)
            #expect(comps.month == 1)
            #expect(comps.day == 1)
            #expect(comps.hour == 10)
            #expect(comps.minute == 30)
        }
    }

}
