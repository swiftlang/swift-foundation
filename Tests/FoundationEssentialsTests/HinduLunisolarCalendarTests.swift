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

#if canImport(FoundationEssentials)
@testable import FoundationEssentials
#else
@testable import Foundation
#endif

#if !hasFeature(Embedded)

// Every expected value is a fixed value for Ujjain, the place of a calendar in the time zone GMT+05:30 with no locale.
@Suite("Hindu Lunisolar Calendar")
private struct HinduLunisolarCalendarTests {

    // The class itself, so that the tests do not depend on the routing of the identifiers.
    private static func calendar(_ identifier: Calendar.Identifier) throws -> Calendar {
        Calendar(inner: _CalendarHinduLunisolar(identifier: identifier, timeZone: try #require(TimeZone(secondsFromGMT: 19_800)), locale: nil, firstWeekday: nil, minimumDaysInFirstWeek: nil, gregorianStartDate: nil))
    }

    // A moment on a civil day in GMT+05:30.
    private static func date(_ gregorian: (Int, Int, Int), hour: Int = 12) -> Date {
        Date(timeIntervalSinceReferenceDate: Double(_CalendarAstronomy.gregorianRataDie(gregorian.0, gregorian.1, gregorian.2) - 730_486) * 86400.0 + Double(hour) * 3600.0 - 19_800)
    }

    // The year, month, leap flag, day number and repeated flag of a moment.
    private static func fields(_ calendar: Calendar, _ date: Date?) -> [Int]? {
        guard let date else { return nil }
        let components = calendar.dateComponents([.year, .month, .day, .isLeapMonth, .isRepeatedDay], from: date)
        guard let year = components.year, let month = components.month, let day = components.day, let isLeap = components.isLeapMonth, let isRepeated = components.isRepeatedDay else { return nil }
        return [year, month, isLeap ? 1 : 0, day, isRepeated ? 1 : 0]
    }

    private static func components(year: Int, month: Int, isLeap: Bool = false, day: Int, isRepeated: Bool? = nil) -> DateComponents {
        var components = DateComponents(era: 0, year: year, month: month, day: day, hour: 12)
        components.isLeapMonth = isLeap
        components.isRepeatedDay = isRepeated
        return components
    }

    // The parts of the months of one year: the month, the leap flag, the first day, its day number and the number of days. In Vikram an adhika month falls between the two parts of its nija month.
    private static let monthParts: [(identifier: Calendar.Identifier, year: Int, parts: [(month: Int, isLeap: Bool, start: (Int, Int, Int), firstDay: Int, length: Int)])] = [
        (.kannada, 1945, [
            (1, false, (2023, 3, 22), 1, 30), (2, false, (2023, 4, 21), 1, 29), (3, false, (2023, 5, 20), 1, 30), (4, false, (2023, 6, 19), 1, 29), (5, true, (2023, 7, 18), 1, 30), (5, false, (2023, 8, 17), 1, 30), (6, false, (2023, 9, 16), 1, 29),
            (7, false, (2023, 10, 15), 1, 30), (8, false, (2023, 11, 14), 1, 29), (9, false, (2023, 12, 13), 1, 30), (10, false, (2024, 1, 12), 1, 29), (11, false, (2024, 2, 10), 1, 30), (12, false, (2024, 3, 11), 1, 29),
        ]),
        (.gujarati, 2080, [
            (1, false, (2023, 11, 14), 1, 29), (2, false, (2023, 12, 13), 1, 30), (3, false, (2024, 1, 12), 1, 29), (4, false, (2024, 2, 10), 1, 30), (5, false, (2024, 3, 11), 1, 29), (6, false, (2024, 4, 9), 1, 30),
            (7, false, (2024, 5, 9), 1, 29), (8, false, (2024, 6, 7), 1, 29), (9, false, (2024, 7, 6), 1, 30), (10, false, (2024, 8, 5), 1, 30), (11, false, (2024, 9, 4), 1, 29), (12, false, (2024, 10, 3), 1, 30),
        ]),
        (.vikram, 2080, [
            (1, false, (2023, 3, 8), 1, 30), (2, false, (2023, 4, 7), 1, 29), (3, false, (2023, 5, 6), 1, 30), (4, false, (2023, 6, 5), 1, 29), (5, false, (2023, 7, 4), 1, 14), (5, true, (2023, 7, 18), 1, 30), (5, false, (2023, 8, 17), 16, 15),
            (6, false, (2023, 9, 1), 2, 29), (7, false, (2023, 9, 30), 1, 29), (8, false, (2023, 10, 29), 1, 30), (9, false, (2023, 11, 28), 1, 29), (10, false, (2023, 12, 27), 1, 30), (11, false, (2024, 1, 26), 1, 30), (12, false, (2024, 2, 25), 1, 30),
        ]),
        // The year loses the name of month 9, and month 8 is repeated as an adhika month.
        (.kannada, 1885, [
            (1, false, (1963, 3, 26), 1, 29), (2, false, (1963, 4, 24), 1, 30), (3, false, (1963, 5, 24), 1, 29), (4, false, (1963, 6, 22), 1, 29), (5, false, (1963, 7, 21), 1, 30), (6, false, (1963, 8, 20), 1, 29),
            (7, false, (1963, 9, 18), 1, 30), (8, true, (1963, 10, 18), 1, 30), (8, false, (1963, 11, 17), 1, 30), (10, false, (1963, 12, 17), 1, 29), (11, false, (1964, 1, 15), 1, 30), (12, false, (1964, 2, 14), 1, 30),
        ]),
    ]

    // Each part starts on the expected day with the expected day number, and the day before belongs to the part before. The month interval covers the part, and `date(from:)` finds its first day.
    @Test func monthParts() throws {
        for (identifier, year, parts) in Self.monthParts {
            let calendar = try Self.calendar(identifier)
            for (index, part) in parts.enumerated() {
                let label = "\(identifier) \(year)-\(part.month)\(part.isLeap ? " adhika" : "")"
                let first = Self.date(part.start)
                #expect(Self.fields(calendar, first)?.prefix(4) == [year, part.month, part.isLeap ? 1 : 0, part.firstDay], "\(label)")
                let before = try #require(Self.fields(calendar, first - 86400))
                if index == 0 {
                    #expect(before[0] == year - 1 && before[1] == 12, "\(label)")
                } else {
                    #expect(before[1] == parts[index - 1].month && before[2] == (parts[index - 1].isLeap ? 1 : 0), "\(label)")
                }
                #expect(calendar.dateInterval(of: .month, for: first) == DateInterval(start: Self.date(part.start, hour: 0), duration: Double(part.length) * 86400), "\(label)")
                #expect(calendar.date(from: Self.components(year: year, month: part.month, isLeap: part.isLeap, day: part.firstDay)) == first, "\(label)")
            }
        }
    }

    // Kannada 1946 month 10: day 13 is skipped, and day 20 lasts over two sunrises.
    private static let pausha1946: [(date: (Int, Int, Int), day: Int, isRepeated: Bool)] = [
        ((2024, 12, 31), 1, false), ((2025, 1, 1), 2, false), ((2025, 1, 2), 3, false), ((2025, 1, 3), 4, false), ((2025, 1, 4), 5, false), ((2025, 1, 5), 6, false), ((2025, 1, 6), 7, false), ((2025, 1, 7), 8, false),
        ((2025, 1, 8), 9, false), ((2025, 1, 9), 10, false), ((2025, 1, 10), 11, false), ((2025, 1, 11), 12, false), ((2025, 1, 12), 14, false), ((2025, 1, 13), 15, false), ((2025, 1, 14), 16, false), ((2025, 1, 15), 17, false),
        ((2025, 1, 16), 18, false), ((2025, 1, 17), 19, false), ((2025, 1, 18), 20, false), ((2025, 1, 19), 20, true), ((2025, 1, 20), 21, false), ((2025, 1, 21), 22, false), ((2025, 1, 22), 23, false), ((2025, 1, 23), 24, false),
        ((2025, 1, 24), 25, false), ((2025, 1, 25), 26, false), ((2025, 1, 26), 27, false), ((2025, 1, 27), 28, false), ((2025, 1, 28), 29, false), ((2025, 1, 29), 30, false),
    ]

    // Every day of the month has the expected day number and repeated flag, and `date(from:)` gives that day back.
    @Test func skippedAndRepeatedDays() throws {
        let calendar = try Self.calendar(.kannada)
        for (date, day, isRepeated) in Self.pausha1946 {
            #expect(Self.fields(calendar, Self.date(date)) == [1946, 10, 0, day, isRepeated ? 1 : 0], "\(date)")
            #expect(calendar.date(from: Self.components(year: 1946, month: 10, day: day, isRepeated: isRepeated)) == Self.date(date), "\(date)")
        }
        #expect(calendar.range(of: .day, in: .month, for: Self.date((2025, 1, 12))) == 1..<31)
    }

    // A missing day number gives the day before it, a missing day 1 the first day. Without `isRepeatedDay` a repeated number gives its first day. A Vikram adhika month counts its bright half first.
    @Test func dateFromMissingAndRepeatedDayNumbers() throws {
        let kannada = try Self.calendar(.kannada)
        #expect(kannada.date(from: Self.components(year: 1946, month: 10, day: 13)) == Self.date((2025, 1, 11)))
        #expect(kannada.date(from: Self.components(year: 1946, month: 10, day: 20)) == Self.date((2025, 1, 18)))
        let vikram = try Self.calendar(.vikram)
        #expect(vikram.date(from: Self.components(year: 2080, month: 6, day: 1)) == Self.date((2023, 9, 1)))
        #expect(vikram.date(from: Self.components(year: 2080, month: 5, isLeap: true, day: 10)) == Self.date((2023, 7, 28)))
    }

    // The first day of every 25th year has day number 1 and `dayOfYear` 1. The day before is the last day of the year before.
    private static let yearStarts: [(identifier: Calendar.Identifier, starts: [(year: Int, start: (Int, Int, Int), dayBefore: Int)])] = [
        (.kannada, [(1847, (1925, 3, 25), 30), (1872, (1950, 3, 19), 30), (1897, (1975, 4, 12), 30), (1922, (2000, 4, 5), 30), (1947, (2025, 3, 30), 30), (1972, (2050, 3, 23), 29)]),
        (.gujarati, [(1957, (1900, 10, 24), 30), (1982, (1925, 10, 18), 30), (2007, (1950, 11, 10), 29), (2032, (1975, 11, 4), 30), (2057, (2000, 10, 28), 30), (2082, (2025, 10, 22), 30), (2107, (2050, 11, 15), 30)]),
        (.vikram, [(1957, (1900, 3, 17), 30), (1982, (1925, 3, 11), 30), (2007, (1950, 3, 5), 30), (2032, (1975, 3, 28), 30), (2057, (2000, 3, 21), 30), (2082, (2025, 3, 15), 30), (2107, (2050, 3, 9), 30)]),
    ]

    @Test func yearStarts() throws {
        for (identifier, starts) in Self.yearStarts {
            let calendar = try Self.calendar(identifier)
            for (year, start, dayBefore) in starts {
                let first = Self.date(start)
                #expect(Self.fields(calendar, first) == [year, 1, 0, 1, 0], "\(identifier) \(year)")
                #expect(calendar.component(.dayOfYear, from: first) == 1, "\(identifier) \(year)")
                #expect(Self.fields(calendar, first - 86400)?.prefix(4) == [year - 1, 12, 0, dayBefore], "\(identifier) \(year)")
                #expect(calendar.dateInterval(of: .year, for: first)?.start == Self.date(start, hour: 0), "\(identifier) \(year)")
            }
        }
    }

    // `dayOfYear` counts from the first day of the year. That is Kartika 1 in Gujarati, and an adhika Chaitra when the year starts with one.
    @Test func dayOfYear() throws {
        let gujarati = try Self.calendar(.gujarati)
        #expect(gujarati.component(.dayOfYear, from: Self.date((2025, 10, 22))) == 1)
        #expect(gujarati.ordinality(of: .day, in: .year, for: Self.date((2025, 11, 21))) == 31)
        let kannada = try Self.calendar(.kannada)
        #expect(Self.fields(kannada, Self.date((2029, 3, 16))) == [1951, 1, 1, 1, 0])
        #expect(kannada.component(.dayOfYear, from: Self.date((2029, 3, 16))) == 1)
        #expect(kannada.component(.dayOfYear, from: Self.date((2029, 4, 14))) == 30)
        for (identifier, year, parts) in Self.monthParts {
            let length = parts.reduce(0) { $0 + $1.length }
            #expect(try Self.calendar(identifier).range(of: .day, in: .year, for: Self.date(parts[0].start)) == 1..<length + 1, "\(identifier) \(year)")
        }
    }

    // Adding months moves by lunations and keeps the tithi. In Vikram the adhika month counts its bright half first, so its day numbers differ from those of the nija month.
    @Test func addingMonthsKeepsTheTithi() throws {
        let cases: [(identifier: Calendar.Identifier, from: (Int, Int, Int), months: Int, to: (Int, Int, Int))] = [
            (.kannada, (2025, 1, 18), 1, (2025, 2, 17)),
            (.kannada, (2025, 1, 19), 1, (2025, 2, 17)),
            (.kannada, (2025, 1, 18), -1, (2024, 12, 20)),
            (.vikram, (2023, 7, 12), 1, (2023, 8, 10)),
            (.vikram, (2023, 7, 28), 1, (2023, 8, 26)),
            (.vikram, (2023, 8, 6), 1, (2023, 9, 4)),
            (.vikram, (2023, 8, 21), 1, (2023, 9, 20)),
            (.vikram, (2023, 8, 10), -1, (2023, 7, 12)),
        ]
        for (identifier, from, months, to) in cases {
            #expect(try Self.calendar(identifier).date(byAdding: .month, value: months, to: Self.date(from)) == Self.date(to), "\(identifier) \(from) \(months)")
        }
        // A long move comes back to its day, and an amount that is too large gives no date.
        let kannada = try Self.calendar(.kannada), start = Self.date((2025, 1, 18))
        let far = try #require(kannada.date(byAdding: .month, value: 12_000, to: start))
        #expect(kannada.date(byAdding: .month, value: -12_000, to: far) == start)
        #expect(kannada.date(byAdding: .month, value: .max - 1, to: start) == nil)
    }

    // Adding years keeps the month, the leap flag and the day number. A missing leap month gives its nija month, and a month name that the year lost gives the next month.
    @Test func addingYears() throws {
        let kannada = try Self.calendar(.kannada)
        #expect(kannada.date(byAdding: .year, value: 1, to: Self.date((2023, 7, 28))) == Self.date((2024, 8, 15)))
        #expect(kannada.date(byAdding: .year, value: 1, to: Self.date((1962, 11, 30))) == Self.date((1963, 12, 19)))
        #expect(kannada.date(from: Self.components(year: 1885, month: 9, day: 1)) == Self.date((1963, 12, 17)))
    }

    // Wrapping a day stays in the part of the month, and wrapping a month stays in the year.
    @Test func wrapping() throws {
        let vikram = try Self.calendar(.vikram)
        #expect(vikram.date(byAdding: .day, value: 1, to: Self.date((2023, 7, 17)), wrappingComponents: true) == Self.date((2023, 7, 4)))
        let kannada = try Self.calendar(.kannada)
        let wrapped = try #require(kannada.date(byAdding: .month, value: 1, to: Self.date((2024, 3, 20)), wrappingComponents: true))
        #expect(kannada.component(.year, from: wrapped) == 1945)
        #expect(kannada.component(.month, from: wrapped) == 1)
        let wrappedFar = try #require(kannada.date(byAdding: .month, value: 100, to: Self.date((2024, 3, 20)), wrappingComponents: true))
        #expect(kannada.component(.year, from: wrappedFar) == 1945)
    }

    // The reported ranges.
    @Test func rangeLimits() throws {
        let calendar = try Self.calendar(.vikram)
        #expect(calendar.minimumRange(of: .day) == 1..<30)
        #expect(calendar.maximumRange(of: .day) == 1..<31)
        #expect(calendar.maximumRange(of: .dayOfYear) == 1..<386)
        #expect(calendar.maximumRange(of: .isLeapMonth) == 0..<2)
        #expect(calendar.maximumRange(of: .isRepeatedDay) == 0..<2)
    }

    // Searches for a leap month and for a repeated day.
    @Test func searches() throws {
        for identifier in [Calendar.Identifier.kannada, .vikram] {
            var leap = DateComponents(month: 5, day: 10)
            leap.isLeapMonth = true
            let result = try Self.calendar(identifier).nextDate(after: Self.date((2023, 1, 1)), matching: leap, matchingPolicy: .strict)
            #expect(result == Self.date((2023, 7, 28), hour: 0), "\(identifier)")
        }
        var repeated = DateComponents(day: 20)
        repeated.isRepeatedDay = true
        #expect(try Self.calendar(.kannada).nextDate(after: Self.date((2025, 1, 1)), matching: repeated, matchingPolicy: .nextTime) == Self.date((2025, 1, 19), hour: 0))
    }

    // Marathi and Telugu have the dates of Kannada.
    @Test func marathiAndTeluguEqualKannada() throws {
        let kannada = try Self.calendar(.kannada), marathi = try Self.calendar(.marathi), telugu = try Self.calendar(.telugu)
        for offset in stride(from: 0, to: 400, by: 7) {
            let date = Self.date((2025, 1, 1)) + Double(offset) * 86400
            #expect(Self.fields(marathi, date) == Self.fields(kannada, date))
            #expect(Self.fields(telugu, date) == Self.fields(kannada, date))
        }
    }

    // The fields of a date give the same date back in years far from today. From the year 10,000 the sun and the moon move at their mean speeds.
    @Test func farYearsRoundTrip() throws {
        let calendar = try Self.calendar(.kannada)
        for start in [(77, 1, 1), (-4000, 1, 1), (9999, 7, 1), (100_000, 1, 1)] {
            for offset in stride(from: 0, to: 360, by: 9) {
                let date = Self.date(start) + Double(offset) * 86400
                let fields = try #require(Self.fields(calendar, date))
                #expect(calendar.date(from: Self.components(year: fields[0], month: fields[1], isLeap: fields[2] == 1, day: fields[3], isRepeated: fields[4] == 1)) == date, "\(start) \(offset)")
            }
        }
    }

#if !FOUNDATION_FRAMEWORK
    // In the package build, Calendar(identifier:) uses this class for these identifiers. In the framework build the Hindu calendar flag decides.
    @Test func identifiersUseTheClass() throws {
        for identifier in [Calendar.Identifier.kannada, .marathi, .telugu, .gujarati, .vikram] {
            let type = try #require(_calendarClass(identifier: identifier))
            #expect(ObjectIdentifier(type) == ObjectIdentifier(_CalendarHinduLunisolar.self), "\(identifier)")
        }
    }
#endif
}

#endif
