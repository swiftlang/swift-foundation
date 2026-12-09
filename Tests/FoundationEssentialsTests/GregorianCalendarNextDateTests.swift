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

#if canImport(TestSupport)
import TestSupport
#endif

#if FOUNDATION_FRAMEWORK
@testable import Foundation
#else
@testable import FoundationEssentials
#endif // FOUNDATION_FRAMEWORK

// Edge cases for searching the Gregorian calendar with `nextDate(after:matching:matchingPolicy:direction:)`, in the GMT time zone.
//
// Each case gives a start date, the components to match, and the date the search should find. Dates are written as `yyyy-MM-dd HH:mm:ss` in GMT. The cases cover:
// - leap days, including the century rules (2000 was a leap year, 2100 will not be)
// - the end of the month for months with fewer than 29, 30, or 31 days
// - rolling over the end of a year, and the end of a day
// - weekdays across month, year, and leap day boundaries
// - dates that do not exist, under each matching policy
// - searching backward
// - ISO week numbering, including years with 53 weeks
//
// The expected values were produced by running the same searches against the Foundation that ships with the OS, and were checked against an independent calculation of the Gregorian rules.
@Suite("Gregorian Calendar nextDate Edge Cases")
struct GregorianCalendarNextDateTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let name: String
        let start: String
        let matching: DateComponents
        let direction: Calendar.SearchDirection
        let policy: Calendar.MatchingPolicy
        /// When true, weeks start on Monday and the first week of the year has at least four days.
        let isoWeeks: Bool
        let expected: String?

        init(_ name: String, start: String, matching: DateComponents, direction: Calendar.SearchDirection = .forward, policy: Calendar.MatchingPolicy = .strict, isoWeeks: Bool = false, expected: String?) {
            self.name = name
            self.start = start
            self.matching = matching
            self.direction = direction
            self.policy = policy
            self.isoWeeks = isoWeeks
            self.expected = expected
        }

        var testDescription: String { name }
    }

    private static func gmtCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private static func date(_ string: String) -> Date {
        let parts = string.split(whereSeparator: { $0 == "-" || $0 == " " || $0 == ":" }).map { Int($0)! }
        return gmtCalendar().date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: parts[3], minute: parts[4], second: parts[5]))!
    }

    private static func string(_ date: Date?) -> String? {
        guard let date else { return nil }
        let c = gmtCalendar().dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        func pad(_ value: Int?, _ width: Int) -> String {
            let digits = String(value!)
            return String(repeating: "0", count: max(0, width - digits.count)) + digits
        }
        return "\(pad(c.year, 4))-\(pad(c.month, 2))-\(pad(c.day, 2)) \(pad(c.hour, 2)):\(pad(c.minute, 2)):\(pad(c.second, 2))"
    }

    static let cases: [Case] = [
        Case("leap day after a non-leap year", start: "2017-01-01 00:00:00", matching: DateComponents(month: 2, day: 29), expected: "2020-02-29 00:00:00"),
        Case("leap day starting on a leap day", start: "2020-02-29 00:00:00", matching: DateComponents(month: 2, day: 29), expected: "2024-02-29 00:00:00"),
        Case("leap day starting later on a leap day", start: "2020-02-29 12:00:00", matching: DateComponents(month: 2, day: 29), expected: "2024-02-29 00:00:00"),
        Case("leap day from year 2000 (divisible by 400)", start: "1999-01-01 00:00:00", matching: DateComponents(month: 2, day: 29), expected: "2000-02-29 00:00:00"),
        Case("leap day skips 2100 (divisible by 100, not 400)", start: "2097-01-01 00:00:00", matching: DateComponents(month: 2, day: 29), expected: "2104-02-29 00:00:00"),
        Case("leap day backward", start: "2017-03-01 00:00:00", matching: DateComponents(month: 2, day: 29), direction: .backward, expected: "2016-02-29 00:00:00"),
        Case("leap day backward skips 2100", start: "2101-01-01 00:00:00", matching: DateComponents(month: 2, day: 29), direction: .backward, expected: "2096-02-29 00:00:00"),
        Case("explicit leap year and day", start: "1999-06-01 00:00:00", matching: DateComponents(year: 2000, month: 2, day: 29), expected: "2000-02-29 00:00:00"),
        Case("day 31 skips February", start: "2017-01-31 00:00:00", matching: DateComponents(day: 31), expected: "2017-03-31 00:00:00"),
        Case("day 31 skips April", start: "2017-03-31 12:00:00", matching: DateComponents(day: 31), expected: "2017-05-31 00:00:00"),
        Case("day 31 skips September", start: "2017-08-31 12:00:00", matching: DateComponents(day: 31), expected: "2017-10-31 00:00:00"),
        Case("day 31 across the year boundary", start: "2017-12-31 00:00:00", matching: DateComponents(day: 31), expected: "2018-01-31 00:00:00"),
        Case("day 30 skips February", start: "2017-01-30 00:00:00", matching: DateComponents(day: 30), expected: "2017-03-30 00:00:00"),
        Case("day 30 from the 31st", start: "2017-01-31 00:00:00", matching: DateComponents(day: 30), expected: "2017-03-30 00:00:00"),
        Case("day 29 skips February in a common year", start: "2017-01-29 00:00:00", matching: DateComponents(day: 29), expected: "2017-03-29 00:00:00"),
        Case("day 29 finds February in a leap year", start: "2016-01-29 00:00:00", matching: DateComponents(day: 29), expected: "2016-02-29 00:00:00"),
        Case("April 31 never exists", start: "2017-01-01 00:00:00", matching: DateComponents(month: 4, day: 31), expected: nil),
        Case("February 30 never exists", start: "2017-01-01 00:00:00", matching: DateComponents(month: 2, day: 30), expected: nil),
        Case("day 31 backward skips February", start: "2017-03-31 00:00:00", matching: DateComponents(day: 31), direction: .backward, expected: "2017-01-31 00:00:00"),
        Case("January 1 from the last second of the year", start: "2017-12-31 23:59:59", matching: DateComponents(month: 1, day: 1), expected: "2018-01-01 00:00:00"),
        Case("January 1 starting on January 1", start: "2018-01-01 00:00:00", matching: DateComponents(month: 1, day: 1), expected: "2019-01-01 00:00:00"),
        Case("December 31 starting on December 31", start: "2017-12-31 00:00:00", matching: DateComponents(month: 12, day: 31), expected: "2018-12-31 00:00:00"),
        Case("December 31 of a leap year", start: "2016-12-31 00:00:00", matching: DateComponents(month: 12, day: 31), expected: "2017-12-31 00:00:00"),
        Case("next year", start: "2017-06-15 10:30:00", matching: DateComponents(year: 2018), expected: "2018-01-01 00:00:00"),
        Case("January 1 backward", start: "2017-01-01 00:00:00", matching: DateComponents(month: 1, day: 1), direction: .backward, expected: "2016-01-01 00:00:00"),
        Case("midnight from the last second of February", start: "2017-02-28 23:59:59", matching: DateComponents(hour: 0, minute: 0, second: 0), expected: "2017-03-01 00:00:00"),
        Case("midnight starting at midnight", start: "2017-02-28 00:00:00", matching: DateComponents(hour: 0, minute: 0, second: 0), expected: "2017-03-01 00:00:00"),
        Case("midnight across the leap day", start: "2016-02-28 12:00:00", matching: DateComponents(hour: 0, minute: 0, second: 0), expected: "2016-02-29 00:00:00"),
        Case("last second of the day across the leap day", start: "2016-02-28 23:59:59", matching: DateComponents(hour: 23, minute: 59, second: 59), expected: "2016-02-29 23:59:59"),
        Case("last second of the year", start: "2016-12-31 23:59:58", matching: DateComponents(hour: 23, minute: 59, second: 59), expected: "2016-12-31 23:59:59"),
        Case("second zero across the year boundary", start: "2017-12-31 23:59:30", matching: DateComponents(second: 0), expected: "2018-01-01 00:00:00"),
        Case("second 59 across the month boundary", start: "2017-06-30 23:59:59", matching: DateComponents(second: 59), expected: "2017-07-01 00:00:59"),
        Case("top of the hour across the year boundary", start: "2017-12-31 23:00:00", matching: DateComponents(minute: 0, second: 0), expected: "2018-01-01 00:00:00"),
        Case("noon starting at noon", start: "2017-02-28 12:00:00", matching: DateComponents(hour: 12), expected: "2017-03-01 12:00:00"),
        Case("noon starting just after noon", start: "2017-02-28 12:00:01", matching: DateComponents(hour: 12), expected: "2017-03-01 12:00:00"),
        Case("midnight backward", start: "2017-01-01 00:00:00", matching: DateComponents(hour: 0, minute: 0, second: 0), direction: .backward, expected: "2016-12-31 00:00:00"),
        Case("Sunday starting on a Sunday", start: "2017-12-31 00:00:00", matching: DateComponents(weekday: 1), expected: "2018-01-07 00:00:00"),
        Case("Monday across the month boundary", start: "2017-02-27 12:00:00", matching: DateComponents(weekday: 2), expected: "2017-03-06 00:00:00"),
        Case("Saturday across the year boundary", start: "2016-12-31 00:00:00", matching: DateComponents(weekday: 7), expected: "2017-01-07 00:00:00"),
        Case("Wednesday across the leap day", start: "2016-02-28 00:00:00", matching: DateComponents(weekday: 4), expected: "2016-03-02 00:00:00"),
        Case("Tuesday at 9 across the year boundary", start: "2017-12-30 00:00:00", matching: DateComponents(hour: 9, weekday: 3), expected: "2018-01-02 09:00:00"),
        Case("Sunday backward", start: "2017-01-01 00:00:00", matching: DateComponents(weekday: 1), direction: .backward, expected: "2016-12-25 00:00:00"),
        Case("February 29, 2017, strict", start: "2017-01-01 00:00:00", matching: DateComponents(year: 2017, month: 2, day: 29, hour: 2, minute: 45, second: 35), expected: nil),
        Case("February 29, 2017, strict backward", start: "2017-01-01 00:00:00", matching: DateComponents(year: 2017, month: 2, day: 29, hour: 2, minute: 45, second: 35), direction: .backward, expected: nil),
        Case("February 29, 2017, next time", start: "2017-01-01 00:00:00", matching: DateComponents(year: 2017, month: 2, day: 29, hour: 2, minute: 45, second: 35), policy: .nextTime, expected: "2017-03-01 00:00:00"),
        Case("February 29, 2017, next time preserving smaller components", start: "2017-01-01 00:00:00", matching: DateComponents(year: 2017, month: 2, day: 29, hour: 2, minute: 45, second: 35), policy: .nextTimePreservingSmallerComponents, expected: "2017-03-01 02:45:35"),
        Case("February 29, 2017, previous time preserving smaller components", start: "2017-01-01 00:00:00", matching: DateComponents(year: 2017, month: 2, day: 29, hour: 2, minute: 45, second: 35), policy: .previousTimePreservingSmallerComponents, expected: "2017-02-28 02:45:35"),
        Case("February 29, 2017, next time backward", start: "2017-01-01 00:00:00", matching: DateComponents(year: 2017, month: 2, day: 29, hour: 2, minute: 45, second: 35), direction: .backward, policy: .nextTime, expected: nil),
        Case("February 29, 2100, strict", start: "2099-01-01 00:00:00", matching: DateComponents(year: 2100, month: 2, day: 29, hour: 2, minute: 45, second: 35), expected: nil),
        Case("February 29, 2100, strict backward", start: "2099-01-01 00:00:00", matching: DateComponents(year: 2100, month: 2, day: 29, hour: 2, minute: 45, second: 35), direction: .backward, expected: nil),
        Case("February 29, 2100, next time", start: "2099-01-01 00:00:00", matching: DateComponents(year: 2100, month: 2, day: 29, hour: 2, minute: 45, second: 35), policy: .nextTime, expected: "2100-03-01 00:00:00"),
        Case("February 29, 2100, next time preserving smaller components", start: "2099-01-01 00:00:00", matching: DateComponents(year: 2100, month: 2, day: 29, hour: 2, minute: 45, second: 35), policy: .nextTimePreservingSmallerComponents, expected: "2100-03-01 02:45:35"),
        Case("February 29, 2100, previous time preserving smaller components", start: "2099-01-01 00:00:00", matching: DateComponents(year: 2100, month: 2, day: 29, hour: 2, minute: 45, second: 35), policy: .previousTimePreservingSmallerComponents, expected: "2100-02-28 02:45:35"),
        Case("February 29, 2100, next time backward", start: "2099-01-01 00:00:00", matching: DateComponents(year: 2100, month: 2, day: 29, hour: 2, minute: 45, second: 35), direction: .backward, policy: .nextTime, expected: nil),
        Case("April 31, 2017, strict", start: "2017-01-01 00:00:00", matching: DateComponents(year: 2017, month: 4, day: 31, hour: 2, minute: 45, second: 35), expected: nil),
        Case("April 31, 2017, strict backward", start: "2017-01-01 00:00:00", matching: DateComponents(year: 2017, month: 4, day: 31, hour: 2, minute: 45, second: 35), direction: .backward, expected: nil),
        Case("April 31, 2017, next time", start: "2017-01-01 00:00:00", matching: DateComponents(year: 2017, month: 4, day: 31, hour: 2, minute: 45, second: 35), policy: .nextTime, expected: "2017-05-01 00:00:00"),
        Case("April 31, 2017, next time preserving smaller components", start: "2017-01-01 00:00:00", matching: DateComponents(year: 2017, month: 4, day: 31, hour: 2, minute: 45, second: 35), policy: .nextTimePreservingSmallerComponents, expected: "2017-05-01 02:45:35"),
        Case("April 31, 2017, previous time preserving smaller components", start: "2017-01-01 00:00:00", matching: DateComponents(year: 2017, month: 4, day: 31, hour: 2, minute: 45, second: 35), policy: .previousTimePreservingSmallerComponents, expected: "2017-04-30 02:45:35"),
        Case("April 31, 2017, next time backward", start: "2017-01-01 00:00:00", matching: DateComponents(year: 2017, month: 4, day: 31, hour: 2, minute: 45, second: 35), direction: .backward, policy: .nextTime, expected: nil),
        Case("November 31, 2017, strict", start: "2017-01-01 00:00:00", matching: DateComponents(year: 2017, month: 11, day: 31, hour: 2, minute: 45, second: 35), expected: nil),
        Case("November 31, 2017, strict backward", start: "2017-01-01 00:00:00", matching: DateComponents(year: 2017, month: 11, day: 31, hour: 2, minute: 45, second: 35), direction: .backward, expected: nil),
        Case("November 31, 2017, next time", start: "2017-01-01 00:00:00", matching: DateComponents(year: 2017, month: 11, day: 31, hour: 2, minute: 45, second: 35), policy: .nextTime, expected: "2017-12-01 00:00:00"),
        Case("November 31, 2017, next time preserving smaller components", start: "2017-01-01 00:00:00", matching: DateComponents(year: 2017, month: 11, day: 31, hour: 2, minute: 45, second: 35), policy: .nextTimePreservingSmallerComponents, expected: "2017-12-01 02:45:35"),
        Case("November 31, 2017, previous time preserving smaller components", start: "2017-01-01 00:00:00", matching: DateComponents(year: 2017, month: 11, day: 31, hour: 2, minute: 45, second: 35), policy: .previousTimePreservingSmallerComponents, expected: "2017-11-30 02:45:35"),
        Case("November 31, 2017, next time backward", start: "2017-01-01 00:00:00", matching: DateComponents(year: 2017, month: 11, day: 31, hour: 2, minute: 45, second: 35), direction: .backward, policy: .nextTime, expected: nil),
        Case("week 1 of 2015 starts in December 2014", start: "2014-06-01 00:00:00", matching: DateComponents(weekOfYear: 1, yearForWeekOfYear: 2015), isoWeeks: true, expected: "2014-12-29 00:00:00"),
        Case("week 1 of 2016 starts on January 4", start: "2015-12-01 00:00:00", matching: DateComponents(weekOfYear: 1, yearForWeekOfYear: 2016), isoWeeks: true, expected: "2016-01-04 00:00:00"),
        Case("week 53 of 2020", start: "2020-06-01 00:00:00", matching: DateComponents(weekOfYear: 53, yearForWeekOfYear: 2020), isoWeeks: true, expected: "2020-12-28 00:00:00"),
        Case("week 1 of 2021 follows week 53", start: "2020-12-01 00:00:00", matching: DateComponents(weekOfYear: 1, yearForWeekOfYear: 2021), isoWeeks: true, expected: "2021-01-04 00:00:00"),
        Case("week 52 of 2021", start: "2021-06-01 00:00:00", matching: DateComponents(weekOfYear: 52, yearForWeekOfYear: 2021), isoWeeks: true, expected: "2021-12-27 00:00:00"),
        Case("week 53 of 2026", start: "2026-06-01 00:00:00", matching: DateComponents(weekOfYear: 53, yearForWeekOfYear: 2026), isoWeeks: true, expected: "2026-12-28 00:00:00"),
    ]

    @Test
    func nextDate() {
        for testCase in GregorianCalendarNextDateTests.cases {
            var calendar = Self.gmtCalendar()
            if testCase.isoWeeks {
                calendar.firstWeekday = 2
                calendar.minimumDaysInFirstWeek = 4
            }

            let result = calendar.nextDate(after: Self.date(testCase.start), matching: testCase.matching, matchingPolicy: testCase.policy, direction: testCase.direction)
            #expect(Self.string(result) == testCase.expected, "\(testCase)")
        }
    }
}
