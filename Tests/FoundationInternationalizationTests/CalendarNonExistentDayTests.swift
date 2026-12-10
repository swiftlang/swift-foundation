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
@testable import FoundationInternationalization
@testable import FoundationEssentials
#endif // FOUNDATION_FRAMEWORK

// Searches for February 29, 2013 at 2:45:35 AM, a day that does not exist, in the Pacific time zone. Each combination of matching policy and search direction is its own test case, so they can run in parallel.
@Suite("Calendar nextDate With A Non-Existent Day")
struct CalendarNonExistentDayTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let matchingPolicy: Calendar.MatchingPolicy
        let direction: Calendar.SearchDirection
        let expected: Date?

        var testDescription: String {
            "\(matchingPolicy), \(direction)"
        }
    }

    private static func gmtDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "GMT")!
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second))!
    }

    static let cases: [Case] = [
        // A strict search finds nothing in either direction.
        Case(matchingPolicy: .strict, direction: .forward, expected: nil),
        Case(matchingPolicy: .strict, direction: .backward, expected: nil),

        // February 28, 2:45:35 AM Pacific time.
        Case(matchingPolicy: .previousTimePreservingSmallerComponents, direction: .forward, expected: gmtDate(2013, 2, 28, 10, 45, 35)),
        Case(matchingPolicy: .previousTimePreservingSmallerComponents, direction: .backward, expected: nil),

        // March 1, 2:45:35 AM Pacific time.
        Case(matchingPolicy: .nextTimePreservingSmallerComponents, direction: .forward, expected: gmtDate(2013, 3, 1, 10, 45, 35)),
        Case(matchingPolicy: .nextTimePreservingSmallerComponents, direction: .backward, expected: nil),

        // March 1, midnight Pacific time.
        Case(matchingPolicy: .nextTime, direction: .forward, expected: gmtDate(2013, 3, 1, 8, 0, 0)),
        Case(matchingPolicy: .nextTime, direction: .backward, expected: nil),
    ]

    @Test(arguments: CalendarNonExistentDayTests.cases)
    func nextDateOfFebruary29In2013(_ testCase: Case) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))

        // February 12, 2013 at 9:00 AM Pacific time.
        let start = Self.gmtDate(2013, 2, 12, 17, 0, 0)
        let components = DateComponents(year: 2013, month: 2, day: 29, hour: 2, minute: 45, second: 35)

        let result = calendar.nextDate(after: start, matching: components, matchingPolicy: testCase.matchingPolicy, direction: testCase.direction)
        #expect(result == testCase.expected)
    }
}
