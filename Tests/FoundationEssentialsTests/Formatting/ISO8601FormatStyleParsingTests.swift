// Copyright (c) 2014 - 2017 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//

import Testing

#if canImport(FoundationEssentials)
import FoundationEssentials
#endif

#if FOUNDATION_FRAMEWORK
import Foundation
#endif

@Suite("ISO8601FormatStyle Parsing")
private struct ISO8601FormatStyleParsingTests {

    /// See also the format-only tests in DateISO8601FormatStyleEssentialsTests
    @Test func iso8601Parse() throws {
        let iso8601 = Date.ISO8601FormatStyle()

        // Date is: "2022-01-28 15:35:46"
        #expect(try iso8601.parse("2022-01-28T15:35:46Z") == Date(timeIntervalSinceReferenceDate: 665076946.0))

        var iso8601Pacific = iso8601
        iso8601Pacific.timeZone = TimeZone(secondsFromGMT: -3600 * 8)!
        #expect(try iso8601Pacific.timeSeparator(.omitted).parse("2022-01-28T073546-0800") == Date(timeIntervalSinceReferenceDate: 665076946.0))

        // Day-only results: the default time is midnight for parsed date when the time piece is missing
        // Date is: "2022-01-28 00:00:00"
        #expect(try iso8601.year().month().day().dateSeparator(.dash).parse("2022-01-28") == Date(timeIntervalSinceReferenceDate: 665020800.0))
        // Date is: "2022-01-28 00:00:00"
        #expect(try iso8601.year().month().day().dateSeparator(.omitted).parse("20220128") == Date(timeIntervalSinceReferenceDate: 665020800.0))

        // Time-only results: we use the default date of the format style, 1970-01-01, to supplement the parsed date without year, month or day
        // Date is: "1970-01-23 00:00:00"
        #expect(try iso8601.weekOfYear().day().dateSeparator(.dash).parse("W04-05") == Date(timeIntervalSinceReferenceDate: -976406400.0))
        // Date is: "1970-01-28 15:35:46"
        #expect(try iso8601.day().time(includingFractionalSeconds: false).timeSeparator(.colon).parse("028T15:35:46") == Date(timeIntervalSinceReferenceDate: -975918254.0))
        // Date is: "1970-01-01 15:35:46"
        #expect(try iso8601.time(includingFractionalSeconds: false).timeSeparator(.colon).parse("15:35:46") == Date(timeIntervalSinceReferenceDate: -978251054.0))
        // Date is: "1970-01-01 15:35:46"
        #expect(try iso8601.time(includingFractionalSeconds: false).timeZone(separator: .omitted).parse("15:35:46Z") == Date(timeIntervalSinceReferenceDate: -978251054.0))
        // Date is: "1970-01-01 15:35:46"
        #expect(try iso8601.time(includingFractionalSeconds: false).timeZone(separator: .colon).parse("15:35:46Z") == Date(timeIntervalSinceReferenceDate: -978251054.0))
        // Date is: "1970-01-01 15:35:46"
        #expect(try iso8601.timeZone(separator: .colon).time(includingFractionalSeconds: false).timeSeparator(.colon).parse("15:35:46Z") == Date(timeIntervalSinceReferenceDate: -978251054.0))
    }
    
    @Test func iso8601ParseComponents_fromString() throws {
        let components = try DateComponents.ISO8601FormatStyle().parse("2022-01-28T15:35:46Z")
        #expect(components == DateComponents(calendar: Calendar(identifier: .iso8601), timeZone: .gmt, year: 2022, month: 1, day: 28, hour: 15, minute: 35, second: 46))
        #expect(components.date != nil)
    }
    
    @Test func iso8601ParseComponents_missingComponents() throws {
        // Default style requires time
        #expect(throws: (any Error).self) {
            try DateComponents.ISO8601FormatStyle().parse("2022-01-28")
        }
    }

    /// See also the format-only tests in DateISO8601FormatStyleEssentialsTests
    @Test func iso8601ParseComponents() throws {
        let iso8601 = DateComponents.ISO8601FormatStyle()

        // Date is: "2022-01-28 15:35:46"
        #expect(try iso8601.parse("2022-01-28T15:35:46Z") == DateComponents(calendar: Calendar(identifier: .iso8601), timeZone: .gmt, year: 2022, month: 1, day: 28, hour: 15, minute: 35, second: 46))

        var iso8601Pacific = iso8601
        let tz = TimeZone(secondsFromGMT: -3600 * 8)!
        iso8601Pacific.timeZone = tz
        #expect(try iso8601Pacific.timeSeparator(.omitted).parse("2022-01-28T073546-0800") == DateComponents(calendar: Calendar(identifier: .iso8601), timeZone: tz, year: 2022, month: 1, day: 28, hour: 7, minute: 35, second: 46))

        // Day-only results: the default time is midnight for parsed date when the time piece is missing
        // Date is: "2022-01-28 00:00:00"
        #expect(try iso8601.year().month().day().dateSeparator(.dash).parse("2022-01-28") == DateComponents(calendar: Calendar(identifier: .iso8601), timeZone: .gmt, year: 2022, month: 1, day: 28))
        // Date is: "2022-01-28 00:00:00"
        #expect(try iso8601.year().month().day().dateSeparator(.omitted).parse("20220128") == DateComponents(calendar: Calendar(identifier: .iso8601), timeZone: .gmt, year: 2022, month: 1, day: 28))

        // Time-only results: we use the default date of the format style, 1970-01-01, to supplement the parsed date without year, month or day
        // Date is: "1970-01-23 00:00:00"
        // note: weekday as understood by Calendar is not the same integer value as the one in the ISO8601 format
        #expect(try iso8601.weekOfYear().day().dateSeparator(.dash).parse("W04-05") == DateComponents(calendar: Calendar(identifier: .iso8601), timeZone: .gmt, weekday: 6, weekOfYear: 4))
        // Date is: "1970-01-28 15:35:46"
        var expectedWithDayOfYear = DateComponents(calendar: Calendar(identifier: .iso8601), timeZone: .gmt, hour: 15, minute: 35, second: 46)
        expectedWithDayOfYear.dayOfYear = 28
        #expect(try iso8601.day().time(includingFractionalSeconds: false).timeSeparator(.colon).parse("028T15:35:46") == expectedWithDayOfYear)
        // Date is: "1970-01-01 15:35:46"
        #expect(try iso8601.time(includingFractionalSeconds: false).timeSeparator(.colon).parse("15:35:46") == DateComponents(calendar: Calendar(identifier: .iso8601), timeZone: .gmt, hour: 15, minute: 35, second: 46))
        // Date is: "1970-01-01 15:35:46"
        #expect(try iso8601.time(includingFractionalSeconds: false).timeZone(separator: .omitted).parse("15:35:46Z") == DateComponents(calendar: Calendar(identifier: .iso8601), timeZone: .gmt, hour: 15, minute: 35, second: 46))
        // Date is: "1970-01-01 15:35:46"
        #expect(try iso8601.time(includingFractionalSeconds: false).timeZone(separator: .colon).parse("15:35:46Z") == DateComponents(calendar: Calendar(identifier: .iso8601), timeZone: .gmt, hour: 15, minute: 35, second: 46))
        // Date is: "1970-01-01 15:35:46"
        #expect(try iso8601.timeZone(separator: .colon).time(includingFractionalSeconds: false).timeSeparator(.colon).parse("15:35:46Z") == DateComponents(calendar: Calendar(identifier: .iso8601), timeZone: .gmt, hour: 15, minute: 35, second: 46))
    }
        
    @Test func iso8601FractionalSecondsAreOptional() {
        let iso8601 = Date.ISO8601FormatStyle()
        let iso8601WithFraction = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        
        let str = "2022-01-28T15:35:46Z"
        let strWithFraction = "2022-01-28T15:35:46.123Z"
        
        #expect(throws: Never.self) {
            try iso8601.parse(str)
        }
        #expect(throws: Never.self) {
            try iso8601.parse(strWithFraction)
        }

        #expect(throws: Never.self) {
            try iso8601WithFraction.parse(str)
        }
        #expect(throws: Never.self) {
            try iso8601WithFraction.parse(strWithFraction)
        }
    }
    
    @Test(arguments: [
        ("2019-W52-07", "2019-12-29"),
        ("2020-W01-01", "2019-12-30"),
        ("2020-W01-02", "2019-12-31"),
        ("2020-W01-03", "2020-01-01"),
        ("2026-W53-01", "2026-12-28"),
        ("2026-W53-02", "2026-12-29"),
        ("2026-W53-03", "2026-12-30"),
        ("2026-W53-04", "2026-12-31"),
        ("2026-W53-05", "2027-01-01"),
        ("2026-W53-06", "2027-01-02"),
        ("2026-W53-07", "2027-01-03"),
        ("2027-W01-01", "2027-01-04"),
        ("2027-W01-02", "2027-01-05")
    ])
    func weekOfYear(date: (String, String)) throws {
        let iso8601 = Date.ISO8601FormatStyle()

        let parsedWoY = try iso8601.year().weekOfYear().day().parse(date.0)
        let parsedY = try iso8601.year().month().day().parse(date.1)
        #expect(parsedWoY == parsedY)
    }

    /// The ISO 8601 day of week (1 is Monday ... 7 is Sunday) is converted to the `DateComponents` weekday (1 is Sunday ... 7 is Saturday).
    /// The resulting `Date` can hide a mistake in that conversion, because `Calendar` resolves an out of range weekday relative to the rest of the week, so the components are checked as well.
    @Test(arguments: [
        ("2022-W01-01", 2, "2022-01-03"), // Monday
        ("2022-W01-02", 3, "2022-01-04"), // Tuesday
        ("2022-W01-03", 4, "2022-01-05"), // Wednesday
        ("2022-W01-04", 5, "2022-01-06"), // Thursday
        ("2022-W01-05", 6, "2022-01-07"), // Friday
        ("2022-W01-06", 7, "2022-01-08"), // Saturday
        ("2022-W01-07", 1, "2022-01-09"), // Sunday
    ])
    func weekdayOfWeekOfYear(test: (String, Int, String)) throws {
        let (parseMe, expectedWeekday, equivalentDate) = test

        let components = try DateComponents.ISO8601FormatStyle().year().weekOfYear().day().parse(parseMe)
        #expect(components.weekday == expectedWeekday)
        #expect(components.weekOfYear == 1)
        #expect(components.yearForWeekOfYear == 2022)

        let parsedWoY = try Date.ISO8601FormatStyle().year().weekOfYear().day().parse(parseMe)
        let parsedY = try Date.ISO8601FormatStyle().year().month().day().parse(equivalentDate)
        #expect(parsedWoY == parsedY)
    }

    @Test func zeroLeadingDigits() throws {
        // The parser allows for an arbitrary number of 0 pads in digits, including none.
        let iso8601 = Date.ISO8601FormatStyle()

        // Date is: "2022-01-28 15:35:46"
        #expect(try iso8601.parse("2022-01-28T15:35:46Z") == Date(timeIntervalSinceReferenceDate: 665076946.0))
        #expect(try iso8601.parse("002022-01-28T15:35:46Z") == Date(timeIntervalSinceReferenceDate: 665076946.0))
        #expect(try iso8601.parse("2022-0001-28T15:35:46Z") == Date(timeIntervalSinceReferenceDate: 665076946.0))
        #expect(try iso8601.parse("2022-01-0028T15:35:46Z") == Date(timeIntervalSinceReferenceDate: 665076946.0))
        #expect(try iso8601.parse("2022-1-28T15:35:46Z") == Date(timeIntervalSinceReferenceDate: 665076946.0))
        #expect(try iso8601.parse("2022-01-28T15:35:06Z") == Date(timeIntervalSinceReferenceDate: 665076906.0))
        #expect(try iso8601.parse("2022-01-28T15:35:6Z") == Date(timeIntervalSinceReferenceDate: 665076906.0))
        #expect(try iso8601.parse("2022-01-28T15:05:46Z") == Date(timeIntervalSinceReferenceDate: 665075146.0))
        #expect(try iso8601.parse("2022-01-28T15:5:46Z") == Date(timeIntervalSinceReferenceDate: 665075146.0))
    }
    
    @Test func timeZones() throws {
        let iso8601 = Date.ISO8601FormatStyle()
        let date = Date(timeIntervalSinceReferenceDate: 665076946.0)
        
        var iso8601Pacific = iso8601
        iso8601Pacific.timeZone = TimeZone(secondsFromGMT: -3600 * 8)!
        
        // Has a seconds component (-28830)
        var iso8601PacificIsh = iso8601
        iso8601PacificIsh.timeZone = TimeZone(secondsFromGMT: -3600 * 8 - 30)!
        
        #expect(try iso8601Pacific.timeSeparator(.omitted).parse("2022-01-28T073546-0800") == date)
        #expect(try iso8601Pacific.timeSeparator(.omitted).timeZoneSeparator(.colon).parse("2022-01-28T073546-08:00") == date)

        #expect(try iso8601PacificIsh.timeSeparator(.omitted).parse("2022-01-28T073516-080030") == date)
        #expect(try iso8601PacificIsh.timeSeparator(.omitted).timeZoneSeparator(.colon).parse("2022-01-28T073516-08:00:30") == date)
        
        var iso8601gmtP1 = iso8601
        iso8601gmtP1.timeZone = TimeZone(secondsFromGMT: 3600)!
        #expect(try iso8601gmtP1.timeSeparator(.omitted).parse("2022-01-28T163546+0100") == date)
        #expect(try iso8601gmtP1.timeSeparator(.omitted).parse("2022-01-28T163546+010000") == date)
        #expect(try iso8601gmtP1.timeSeparator(.omitted).timeZoneSeparator(.colon).parse("2022-01-28T163546+01:00") == date)
        #expect(try iso8601gmtP1.timeSeparator(.omitted).timeZoneSeparator(.colon).parse("2022-01-28T163546+01:00:00") == date)

        // Due to a quirk of the original implementation, colons are allowed to be present in the time zone even if the time zone separator is omitted
        #expect(try iso8601gmtP1.timeSeparator(.omitted).parse("2022-01-28T163546+01:00") == date)
        #expect(try iso8601gmtP1.timeSeparator(.omitted).parse("2022-01-28T163546+01:00:00") == date)
    }
    
    @Test func fractionalSeconds() throws {
        let expectedDate = Date(timeIntervalSinceReferenceDate: 646876592.34567)
        var iso8601 = Date.ISO8601FormatStyle().year().month().day().time(includingFractionalSeconds: true)
        iso8601.timeZone = .gmt

        let parsedWithFraction = try iso8601.parse("2021-07-01T23:56:32.34567")
        let parsedWithoutFraction = try iso8601.parse("2021-07-01T23:56:32")
        
        let parsedWithFraction1 = try iso8601.parse("2021-07-01T23:56:32.3")
        let parsedWithFraction2 = try iso8601.parse("2021-07-01T23:56:32.34")
        let parsedWithFraction3 = try iso8601.parse("2021-07-01T23:56:32.345")
        let parsedWithFraction4 = try iso8601.parse("2021-07-01T23:56:32.3456")

        #expect(abs(parsedWithoutFraction.timeIntervalSinceReferenceDate - expectedDate.timeIntervalSinceReferenceDate) <= 1.0)

        // More accurate due to inclusion of fraction
        #expect(abs(parsedWithFraction.timeIntervalSinceReferenceDate - expectedDate.timeIntervalSinceReferenceDate) <= 0.01)
        #expect(abs(parsedWithFraction1.timeIntervalSinceReferenceDate - expectedDate.timeIntervalSinceReferenceDate) <= 0.1)
        #expect(abs(parsedWithFraction2.timeIntervalSinceReferenceDate - expectedDate.timeIntervalSinceReferenceDate) <= 0.1)
        #expect(abs(parsedWithFraction3.timeIntervalSinceReferenceDate - expectedDate.timeIntervalSinceReferenceDate) <= 0.1)
        #expect(abs(parsedWithFraction4.timeIntervalSinceReferenceDate - expectedDate.timeIntervalSinceReferenceDate) <= 0.1)
    }
    
    @Test func specialTimeZonesAndSpaces() throws {
        let reference = try Date("2020-03-05T12:00:00+00:00", strategy: .iso8601)

        let tests : [(String, Date.ISO8601FormatStyle)] = [
            ("2020-03-05T12:00:00+00:00", Date.ISO8601FormatStyle()),
            ("2020-03-05T12:00:00+0000", Date.ISO8601FormatStyle()),
            ("2020-03-05T12:00:00GMT", Date.ISO8601FormatStyle()),
            ("2020-03-05T12:00:00UTC", Date.ISO8601FormatStyle()),
            ("2020-03-05T11:00:00-01:00", Date.ISO8601FormatStyle().year().month().day().time(includingFractionalSeconds: false).timeSeparator(.colon).timeZone(separator: .colon)),
            ("2020-03-05T12:00:00Z", Date.ISO8601FormatStyle().year().month().day().time(includingFractionalSeconds: false).timeSeparator(.colon).timeZone(separator: .colon)), // allow Z
            ("2020-03-05T12:00:00z", Date.ISO8601FormatStyle().year().month().day().time(includingFractionalSeconds: false).timeSeparator(.colon).timeZone(separator: .colon)), // allow z
            ("2020-03-05T12:00:00UTC", Date.ISO8601FormatStyle().year().month().day().time(includingFractionalSeconds: false).timeSeparator(.colon).timeZone(separator: .colon)), // allow UTC
            ("2020-03-05T12:00:00GMT", Date.ISO8601FormatStyle().year().month().day().time(includingFractionalSeconds: false).timeSeparator(.colon).timeZone(separator: .colon)), // allow GMT
            ("2020-03-05T13:00:00UTC+1:00", Date.ISO8601FormatStyle().year().month().day().time(includingFractionalSeconds: false).timeSeparator(.colon).timeZone(separator: .colon)), // allow UTC offsets
            ("2020-03-05T13:00:00UTC+01", Date.ISO8601FormatStyle().year().month().day().time(includingFractionalSeconds: false).timeSeparator(.colon).timeZone(separator: .colon)), // allow hours-only (2 digit)
            ("2020-03-05T11:00:00GMT-1:00", Date.ISO8601FormatStyle().year().month().day().time(includingFractionalSeconds: false).timeSeparator(.colon).timeZone(separator: .colon)), // allow GMT offsets
            ("2020-03-05 12:00:00+0000", Date.ISO8601FormatStyle().year().month().day().dateTimeSeparator(.space).time(includingFractionalSeconds: false).timeZone(separator: .omitted)),
            ("2020-03-05 11:00:00-0100", Date.ISO8601FormatStyle().year().month().day().dateTimeSeparator(.space).time(includingFractionalSeconds: false).timeZone(separator: .omitted)),
            ("2020-03-05   11:00:00-0100", Date.ISO8601FormatStyle().year().month().day().dateTimeSeparator(.space).time(includingFractionalSeconds: false).timeZone(separator: .omitted)), // spaces allowed between date/time and time
            ("2020-03-05   11:00:00 -0100", Date.ISO8601FormatStyle().year().month().day().dateTimeSeparator(.space).time(includingFractionalSeconds: false).timeZone(separator: .omitted)), // spaces allowed between date/time and time/timeZone
            ("2020-03-05   11:00:00    -0100", Date.ISO8601FormatStyle().year().month().day().dateTimeSeparator(.space).time(includingFractionalSeconds: false).timeZone(separator: .omitted)), // spaces allowed between date/time and time/timeZone
            ("2020-03-05   10:30:00    -0130", Date.ISO8601FormatStyle().year().month().day().dateTimeSeparator(.space).time(includingFractionalSeconds: false).timeZone(separator: .omitted)), // spaces allowed between date/time and time/timeZone - half hour offset
            ("2020-03-05   10:30:00    -0130", Date.ISO8601FormatStyle().year().month().day().dateTimeSeparator(.space).time(includingFractionalSeconds: false).timeZone(separator: .colon)), // separator can be colon, or missing
            ("2020-03-05   12:00:00    GMT", Date.ISO8601FormatStyle().year().month().day().dateTimeSeparator(.space).time(includingFractionalSeconds: false).timeZone(separator: .colon)), // spaces between time zone and GMT
            ("2020-03-05   11:00:00    GMT-0100", Date.ISO8601FormatStyle().year().month().day().dateTimeSeparator(.space).time(includingFractionalSeconds: false).timeZone(separator: .colon)), // spaces between time zone and GMT, GMT has offset
            ("2020-03-05   11:00:00    gMt-0100", Date.ISO8601FormatStyle().year().month().day().dateTimeSeparator(.space).time(includingFractionalSeconds: false).timeZone(separator: .colon)), // spaces between time zone and GMT, GMT has offset, GMT has different capitalization
            ("2020-03-05   12:00:00    GMT -0100", Date.ISO8601FormatStyle().year().month().day().dateTimeSeparator(.space).time(includingFractionalSeconds: false).timeZone(separator: .colon)), // spaces after GMT cause rest of time to be ignored (note here time of 12:00:00 instead of 11:00:00)
            ("2020-03-05   12:00:00    GMT +0100", Date.ISO8601FormatStyle().year().month().day().dateTimeSeparator(.space).time(includingFractionalSeconds: false).timeZone(separator: .colon)), // spaces after GMT cause rest of time to be ignored (note here time of 12:00:00 instead of 11:00:00)
            ("2020-03-05   12:00:00    Z +0100", Date.ISO8601FormatStyle().year().month().day().dateTimeSeparator(.space).time(includingFractionalSeconds: false).timeZone(separator: .colon)), // values after Z are ignored, spaces
            ("2020-03-05   12:00:00    Z+0100", Date.ISO8601FormatStyle().year().month().day().dateTimeSeparator(.space).time(includingFractionalSeconds: false).timeZone(separator: .colon)), // values after Z are ignored, no spaces
        ]

        for (parseMe, style) in tests {
            let parsed = try? style.parse(parseMe)
            #expect(parsed == reference, """

parsing : \(parseMe)
expected: \(reference) \(reference.timeIntervalSinceReferenceDate)
result  : \(parsed != nil ? parsed!.debugDescription : "nil") \(parsed != nil ? parsed!.timeIntervalSinceReferenceDate : 0)
""")
        }
    }
    
    /// Values which are out of the range of the calendar's field are rejected instead of silently producing a nonsense result.
    @Test(arguments: [
        // Year - there is no year 0 in the era, and the calendar has a maximum year. Negative years are not part of the format.
        "0000-01-28T15:35:46Z",
        "144684-01-28T15:35:46Z",
        "1234567890-01-28T15:35:46Z",
        // 10 digits which overflow a 32-bit Int, first when adding the last digit and then when multiplying
        "2147483648-01-28T15:35:46Z",
        "9999999999-01-28T15:35:46Z",
        "-2022-01-28T15:35:46Z",
        // Month
        "2022-00-28T15:35:46Z",
        "2022-13-28T15:35:46Z",
        "2022-99-28T15:35:46Z",
        // Day
        "2022-01-00T15:35:46Z",
        "2022-01-32T15:35:46Z",
        "2022-01-99T15:35:46Z",
        // Hour - note that 24 is allowed, but only as the end of the day
        "2022-01-28T25:35:46Z",
        "2022-01-28T99:35:46Z",
        "2022-01-28T24:35:46Z",
        "2022-01-28T24:00:01Z",
        "2022-01-28T24:00:00.500Z",
        // Minute
        "2022-01-28T15:60:46Z",
        "2022-01-28T15:99:46Z",
        // Second - note that 60 is allowed, for leap seconds
        "2022-01-28T15:35:61Z",
        "2022-01-28T15:35:99Z",
        // Fractional seconds - at most 9 digits of precision
        "2022-01-28T15:35:46.1234567890Z",
        "2022-01-28T15:35:46.9999999999Z",
        // Time zone offset - at most 18 hours from GMT, and the minutes and seconds have the same range as the time
        "2022-01-28T15:35:46+19:00",
        "2022-01-28T15:35:46+25:00",
        "2022-01-28T15:35:46+99:00",
        "2022-01-28T15:35:46-19:00",
        "2022-01-28T15:35:46+01:60",
        "2022-01-28T15:35:46+01:99",
        "2022-01-28T15:35:46+01:30:61",
        "2022-01-28T15:35:46+01:30:99",
    ])
    func badInputs(bad: String) {
        #expect(throws: (any Error).self) {
            try Date(bad, strategy: .iso8601)
        }
        #expect(throws: (any Error).self) {
            try DateComponents(bad, strategy: .iso8601)
        }
    }

    /// Out of range values for the week of year format, which is not part of the default style.
    @Test(arguments: [
        // Week of year is 1...53
        "2022-W00-01",
        "2022-W54-01",
        "2022-W99-01",
        // Day of week is 1 (Monday) ... 7 (Sunday)
        "2022-W01-00",
        "2022-W01-08",
        "2022-W01-99",
    ])
    func badWeekOfYearInputs(bad: String) {
        #expect(throws: (any Error).self) {
            try Date.ISO8601FormatStyle().year().weekOfYear().day().parse(bad)
        }
        #expect(throws: (any Error).self) {
            try DateComponents.ISO8601FormatStyle().year().weekOfYear().day().parse(bad)
        }
    }

    /// Out of range values for the ordinal day of year format, which is not part of the default style.
    @Test(arguments: [
        // Day of year is 1...366
        "2022-000T15:35:46",
        "2022-367T15:35:46",
        "2022-999T15:35:46",
    ])
    func badDayOfYearInputs(bad: String) {
        #expect(throws: (any Error).self) {
            try Date.ISO8601FormatStyle().year().day().time(includingFractionalSeconds: false).parse(bad)
        }
        #expect(throws: (any Error).self) {
            try DateComponents.ISO8601FormatStyle().year().day().time(includingFractionalSeconds: false).parse(bad)
        }
    }

    /// The values at the edges of the allowed ranges, including those which we adjust instead of rejecting.
    @Test func inBoundsInputs() throws {
        let iso8601 = Date.ISO8601FormatStyle()

        // Years past 9999 are allowed, up to the maximum of the calendar
        #expect(throws: Never.self) {
            try iso8601.parse("10000-01-28T15:35:46Z")
        }
        #expect(throws: Never.self) {
            try iso8601.parse("144683-01-28T15:35:46Z")
        }

        #expect(try iso8601.parse("2022-01-01T00:00:00Z") == Date(timeIntervalSinceReferenceDate: 662688000.0))
        #expect(try iso8601.parse("2022-12-31T23:59:59Z") == Date(timeIntervalSinceReferenceDate: 694223999.0))

        // An hour of 24 means the end of the day, and the rest of the time must be zero
        #expect(try iso8601.parse("2022-01-28T24:00:00Z") == iso8601.parse("2022-01-29T00:00:00Z"))
        #expect(try iso8601.parse("2022-01-28T24:00:00.000Z") == iso8601.parse("2022-01-29T00:00:00Z"))
        #expect(try Date.ISO8601FormatStyle(timeSeparator: .omitted).parse("2022-01-28T240000Z") == iso8601.parse("2022-01-29T00:00:00Z"))

        // Foundation does not support leap seconds, so a second of 60 is adjusted to 59
        #expect(try iso8601.parse("2022-01-28T15:35:60Z") == iso8601.parse("2022-01-28T15:35:59Z"))
        #expect(try DateComponents("2022-01-28T15:35:60Z", strategy: .iso8601).second == 59)
        #expect(try iso8601.parse("2022-01-28T15:35:46+01:30:60") == iso8601.parse("2022-01-28T15:35:46+01:30:59"))

        // The time zone offset can be up to 18 hours from GMT
        #expect(try DateComponents("2022-01-28T15:35:46+18:00", strategy: .iso8601).timeZone == TimeZone(secondsFromGMT: 18 * 3600))
        #expect(try DateComponents("2022-01-28T15:35:46-18:00", strategy: .iso8601).timeZone == TimeZone(secondsFromGMT: -18 * 3600))

        // Each value is validated against the range of its own field only. Combinations which do not exist in the calendar, like February 31st, still parse and roll over into the next month.
        #expect(try iso8601.parse("2022-02-31T15:35:46Z") == iso8601.parse("2022-03-03T15:35:46Z"))
    }
}

@Suite("Date ISO8601FormatStyle Pattern Matching")
private struct DateISO8601FormatStylePatternMatchingTests {

    func _matchFullRange(_ str: String, formatStyle: Date.ISO8601FormatStyle, expectedUpperBound: String.Index?, expectedDate: Date?, sourceLocation: SourceLocation = #_sourceLocation) {
        _matchRange(str, formatStyle: formatStyle, range: nil, expectedUpperBound: expectedUpperBound, expectedDate: expectedDate, sourceLocation: sourceLocation)
    }

    func _matchFullRange(_ str: String, formatStyle: DateComponents.ISO8601FormatStyle, expectedUpperBound: String.Index?, expectedDateComponents: DateComponents?, sourceLocation: SourceLocation = #_sourceLocation) {
        _matchRange(str, formatStyle: formatStyle, range: nil, expectedUpperBound: expectedUpperBound, expectedDateComponents: expectedDateComponents, sourceLocation: sourceLocation)
    }

    func _matchRange(_ str: String, formatStyle: Date.ISO8601FormatStyle, range: Range<String.Index>?, expectedUpperBound: String.Index?, expectedDate: Date?, sourceLocation: SourceLocation = #_sourceLocation) {
        // FIXME: Need tests that starts from somewhere else
        let m = try? formatStyle.consuming(str, startingAt: str.startIndex, in: range ?? str.startIndex..<str.endIndex)
        let upperBound = m?.upperBound
        let match = m?.output

        let upperBoundDescription = upperBound?.utf16Offset(in: str)
        let expectedUpperBoundDescription = expectedUpperBound?.utf16Offset(in: str)
        #expect(upperBound == expectedUpperBound, "found upperBound: \(String(describing: upperBoundDescription)); expected: \(String(describing: expectedUpperBoundDescription))", sourceLocation: sourceLocation)
        if let match, let expectedDate {
            #expect(
                abs(match.timeIntervalSinceReferenceDate - expectedDate.timeIntervalSinceReferenceDate) <= 0.001,
                sourceLocation: sourceLocation
            )
        }
    }

    func _matchRange(_ str: String, formatStyle: DateComponents.ISO8601FormatStyle, range: Range<String.Index>?, expectedUpperBound: String.Index?, expectedDateComponents: DateComponents?, sourceLocation: SourceLocation = #_sourceLocation) {
        // FIXME: Need tests that starts from somewhere else
        let m = try? formatStyle.consuming(str, startingAt: str.startIndex, in: range ?? str.startIndex..<str.endIndex)
        let upperBound = m?.upperBound
        let match = m?.output

        let upperBoundDescription = upperBound?.utf16Offset(in: str)
        let expectedUpperBoundDescription = expectedUpperBound?.utf16Offset(in: str)
        #expect(upperBound == expectedUpperBound, "found upperBound: \(String(describing: upperBoundDescription)); expected: \(String(describing: expectedUpperBoundDescription))", sourceLocation: sourceLocation)
        if let match, let expectedDateComponents {
            // Only verify the components that are set in the expected. Skip them if they are nil. We don't provide a way to verify the output is nil in this function.
            let comps : [Calendar.Component] = [.era, .year, .month, .day, .hour, .minute, .second, .weekday, .weekdayOrdinal, .quarter, .weekOfMonth, .weekOfYear, .yearForWeekOfYear, .nanosecond, .dayOfYear]
            for c in comps {
                if let expected = expectedDateComponents.value(for: c) {
                    #expect(
                        match.value(for: c) == expected,
                        sourceLocation: sourceLocation)
                }
            }
            
            if let tz = expectedDateComponents.timeZone {
                #expect(match.timeZone == tz, sourceLocation: sourceLocation)
            }
        }
        
        if match != nil, expectedDateComponents == nil {
            Issue.record("Expected no result, but got one anyway", sourceLocation: sourceLocation)
        }
    }

    @Test func matchDefaultISO8601Style() throws {
        func verify(_ str: String, expectedUpperBound: String.Index?, expectedDate: Date?, sourceLocation: SourceLocation = #_sourceLocation) {
            let iso8601FormatStyle = Date.ISO8601FormatStyle()
            _matchFullRange(str, formatStyle: iso8601FormatStyle, expectedUpperBound: expectedUpperBound, expectedDate: expectedDate, sourceLocation: sourceLocation)
        }
        
        func verify(_ str: String, expectedUpperBound: String.Index?, expectedDateComponents: DateComponents?, sourceLocation: SourceLocation = #_sourceLocation) {
            let iso8601ComponentsFormatStyle = DateComponents.ISO8601FormatStyle()
            _matchFullRange(str, formatStyle: iso8601ComponentsFormatStyle, expectedUpperBound: expectedUpperBound, expectedDateComponents: expectedDateComponents, sourceLocation: sourceLocation)
        }

        // dateFormatter.date(from: "2021-07-01 15:56:32")!
        let expectedDate = Date(timeIntervalSinceReferenceDate: 646847792.0)
        let expectedDateComponents = DateComponents(year: 2021, month: 7, day: 1, hour: 15, minute: 56, second: 32)
        
        let str = "2021-07-01T15:56:32Z"
        verify(str, expectedUpperBound: str.endIndex, expectedDate: expectedDate)
        verify(str, expectedUpperBound: str.endIndex, expectedDateComponents: expectedDateComponents)
        verify("\(str) text", expectedUpperBound: str.endIndex, expectedDate: expectedDate)
        verify("\(str) text", expectedUpperBound: str.endIndex, expectedDateComponents: expectedDateComponents)

        verify("some \(str)", expectedUpperBound: nil, expectedDate: nil) // We can't find a matched date because the matching starts at the first character
        verify("some \(str)", expectedUpperBound: nil, expectedDateComponents: nil) // We can't find a matched date because the matching starts at the first character
        verify("9999-37-40T35:70:99Z", expectedUpperBound: nil, expectedDate: nil) // This is not a valid date
        verify("9999-37-40T35:70:99Z", expectedUpperBound: nil, expectedDateComponents: nil) // This is not a valid date
    }

    @Test func partialMatchISO8601() throws {
        func verify(_ str: String, _ style: Date.ISO8601FormatStyle, expectedDate: Date?, expectedLength: Int?, sourceLocation: SourceLocation = #_sourceLocation) {
            let expectedUpperBoundStrIndx = (expectedLength != nil) ? str.index(str.startIndex, offsetBy: expectedLength!) : nil
            _matchFullRange(str, formatStyle: style, expectedUpperBound: expectedUpperBoundStrIndx, expectedDate: expectedDate, sourceLocation: sourceLocation)
        }

        func verify(_ str: String, _ style: DateComponents.ISO8601FormatStyle, expectedDateComponents: DateComponents?, expectedLength: Int?, sourceLocation: SourceLocation = #_sourceLocation) {
            let expectedUpperBoundStrIndx = (expectedLength != nil) ? str.index(str.startIndex, offsetBy: expectedLength!) : nil
            _matchFullRange(str, formatStyle: style, expectedUpperBound: expectedUpperBoundStrIndx, expectedDateComponents: expectedDateComponents, sourceLocation: sourceLocation)
        }

        let gmt = TimeZone(secondsFromGMT: 0)!
        let pst = TimeZone(secondsFromGMT: -3600*8)!

        // This format requires a time zone
        do {
            let expectedDate : Date? = nil
            let expectedLength : Int? = nil
            verify("2021-07-01T23:56:32",  .iso8601WithTimeZone(), expectedDate: expectedDate, expectedLength: expectedLength)
            verify("2021-07-01T235632",    .iso8601WithTimeZone(), expectedDate: expectedDate, expectedLength: expectedLength)
            verify("2021-07-01 23:56:32Z", .iso8601WithTimeZone(), expectedDate: expectedDate, expectedLength: expectedLength)
            
            let expectedDateComponents : DateComponents? = nil
            verify("2021-07-01T23:56:32",  .iso8601ComponentsWithTimeZone(), expectedDateComponents: expectedDateComponents, expectedLength: expectedLength)
            verify("2021-07-01T235632",    .iso8601ComponentsWithTimeZone(), expectedDateComponents: expectedDateComponents, expectedLength: expectedLength)
            verify("2021-07-01 23:56:32Z", .iso8601ComponentsWithTimeZone(), expectedDateComponents: expectedDateComponents, expectedLength: expectedLength)
        }
        // This format matches up before the time zone, and creates the date using the specified time zone
        do {
            // dateFormatter.date(from: "2021-07-01 23:56:32")!
            let expectedDate = Date(timeIntervalSinceReferenceDate: 646876592.0)
            let expectedLength = "2021-07-01T23:56:32".count
            verify("2021-07-01T23:56:32",       .iso8601(timeZone: gmt), expectedDate: expectedDate, expectedLength: expectedLength)
            verify("2021-07-01T23:56:32Z",      .iso8601(timeZone: gmt), expectedDate: expectedDate, expectedLength: expectedLength)
            verify("2021-07-01T15:56:32Z",      .iso8601(timeZone: pst), expectedDate: expectedDate, expectedLength: expectedLength)
            verify("2021-07-01T15:56:32+00",    .iso8601(timeZone: pst), expectedDate: expectedDate, expectedLength: expectedLength)
            verify("2021-07-01T15:56:32+0000",  .iso8601(timeZone: pst), expectedDate: expectedDate, expectedLength: expectedLength)
            verify("2021-07-01T15:56:32+00:00", .iso8601(timeZone: pst), expectedDate: expectedDate, expectedLength: expectedLength)
            
            let expectedDateComponentsGMT = DateComponents(timeZone: gmt, year: 2021, month: 7, day: 1, hour: 23, minute: 56, second: 32)
            verify("2021-07-01T23:56:32",       .iso8601Components(timeZone: gmt), expectedDateComponents: expectedDateComponentsGMT, expectedLength: expectedLength)
            verify("2021-07-01T23:56:32Z",      .iso8601Components(timeZone: gmt), expectedDateComponents: expectedDateComponentsGMT, expectedLength: expectedLength)
            
            let expectedDateComponentsPST = DateComponents(timeZone: pst, year: 2021, month: 7, day: 1, hour: 15, minute: 56, second: 32)
            verify("2021-07-01T15:56:32Z",      .iso8601Components(timeZone: pst), expectedDateComponents: expectedDateComponentsPST, expectedLength: expectedLength)
            verify("2021-07-01T15:56:32+00",    .iso8601Components(timeZone: pst), expectedDateComponents: expectedDateComponentsPST, expectedLength: expectedLength)
            verify("2021-07-01T15:56:32+0000",  .iso8601Components(timeZone: pst), expectedDateComponents: expectedDateComponentsPST, expectedLength: expectedLength)
            verify("2021-07-01T15:56:32+00:00", .iso8601Components(timeZone: pst), expectedDateComponents: expectedDateComponentsPST, expectedLength: expectedLength)
        }

        do {
            let expectedLength = "2021-07-01T23:56:32.34567".count
            // fractionalDateFormatter.date(from: "2021-07-01 23:56:32.34567")!
            let expectedDate = Date(timeIntervalSinceReferenceDate: 646876592.345)
            verify("2021-07-01T23:56:32.34567", .iso8601(timeZone: gmt, includingFractionalSeconds: true), expectedDate: expectedDate, expectedLength: expectedLength)
            verify("2021-07-01T23:56:32.34567Z", .iso8601(timeZone: gmt, includingFractionalSeconds: true), expectedDate: expectedDate, expectedLength: expectedLength)
            
            let expectedDateComponents = DateComponents(timeZone: gmt, year: 2021, month: 7, day: 1, hour: 23, minute: 56, second: 32)
            verify("2021-07-01T23:56:32.34567", .iso8601Components(timeZone: gmt, includingFractionalSeconds: true), expectedDateComponents: expectedDateComponents, expectedLength: expectedLength)
            verify("2021-07-01T23:56:32.34567Z", .iso8601Components(timeZone: gmt, includingFractionalSeconds: true), expectedDateComponents: expectedDateComponents, expectedLength: expectedLength)
        }

        do {
            let expectedLength = "20210701T235632".count
            // dateFormatter.date(from: "2021-07-01 23:56:32")!
            let expectedDate = Date(timeIntervalSinceReferenceDate: 646876592.0)
            verify("20210701T235632", .iso8601(timeZone: gmt, dateSeparator: .omitted, timeSeparator: .omitted), expectedDate: expectedDate, expectedLength: expectedLength)
            verify("20210701 235632", .iso8601(timeZone: gmt, dateSeparator: .omitted, dateTimeSeparator: .space, timeSeparator: .omitted), expectedDate: expectedDate, expectedLength: expectedLength)
            
            let expectedDateComponents = DateComponents(timeZone: gmt, year: 2021, month: 7, day: 1, hour: 23, minute: 56, second: 32)
            verify("20210701T235632", .iso8601Components(timeZone: gmt, dateSeparator: .omitted, timeSeparator: .omitted), expectedDateComponents: expectedDateComponents, expectedLength: expectedLength)
            verify("20210701 235632", .iso8601Components(timeZone: gmt, dateSeparator: .omitted, dateTimeSeparator: .space, timeSeparator: .omitted), expectedDateComponents: expectedDateComponents, expectedLength: expectedLength)
        }

        // This format matches the date part only, and creates the date using the specified time zone
        do {
            // dateFormatter.date(from: "2021-07-01 00:00:00")!
            let expectedDate = Date(timeIntervalSinceReferenceDate: 646790400.0)
            let expectedLength = "2021-07-01".count
            let expectedDateComponents = DateComponents(timeZone: gmt, year: 2021, month: 7, day: 1)

            verify("2021-07-01",                .iso8601Date(timeZone: gmt), expectedDate: expectedDate, expectedLength: expectedLength)
            verify("2021-07-01T15:56:32+08:00", .iso8601Date(timeZone: gmt), expectedDate: expectedDate, expectedLength: expectedLength)
            verify("2021-07-01 15:56:32+08:00", .iso8601Date(timeZone: gmt), expectedDate: expectedDate, expectedLength: expectedLength)
            verify("2021-07-01 i love summer",  .iso8601Date(timeZone: gmt), expectedDate: expectedDate, expectedLength: expectedLength)
            
            verify("2021-07-01",                .iso8601DateComponents(timeZone: gmt), expectedDateComponents: expectedDateComponents, expectedLength: expectedLength)
            verify("2021-07-01T15:56:32+08:00", .iso8601DateComponents(timeZone: gmt), expectedDateComponents: expectedDateComponents, expectedLength: expectedLength)
            verify("2021-07-01 15:56:32+08:00", .iso8601DateComponents(timeZone: gmt), expectedDateComponents: expectedDateComponents, expectedLength: expectedLength)
            verify("2021-07-01 i love summer",  .iso8601DateComponents(timeZone: gmt), expectedDateComponents: expectedDateComponents, expectedLength: expectedLength)
        }

        do {
            // dateFormatter.date(from: "2021-07-01 00:00:00")!
            let expectedDate = Date(timeIntervalSinceReferenceDate: 646790400.0)
            let expectedLength = "20210701".count
            let expectedDateComponents = DateComponents(timeZone: gmt, year: 2021, month: 7, day: 1)
            verify("20210701",             .iso8601Date(timeZone: gmt, dateSeparator: .omitted), expectedDate: expectedDate, expectedLength: expectedLength)
            verify("20210701T155632+0800", .iso8601Date(timeZone: gmt, dateSeparator: .omitted), expectedDate: expectedDate, expectedLength: expectedLength)
            verify("20210701 155632+0800", .iso8601Date(timeZone: gmt, dateSeparator: .omitted), expectedDate: expectedDate, expectedLength: expectedLength)
            
            verify("20210701",             .iso8601DateComponents(timeZone: gmt, dateSeparator: .omitted), expectedDateComponents: expectedDateComponents, expectedLength: expectedLength)
            verify("20210701T155632+0800", .iso8601DateComponents(timeZone: gmt, dateSeparator: .omitted), expectedDateComponents: expectedDateComponents, expectedLength: expectedLength)
            verify("20210701 155632+0800", .iso8601DateComponents(timeZone: gmt, dateSeparator: .omitted), expectedDateComponents: expectedDateComponents, expectedLength: expectedLength)
        }
    }

    @Test func fullMatch() {

        func verify(_ str: String, _ style: Date.ISO8601FormatStyle, expectedDate: Date, sourceLocation: SourceLocation = #_sourceLocation) {
            _matchFullRange(str, formatStyle: style, expectedUpperBound: str.endIndex, expectedDate: expectedDate, sourceLocation: sourceLocation)
        }

        func verify(_ str: String, _ style: DateComponents.ISO8601FormatStyle, expectedDateComponents: DateComponents, sourceLocation: SourceLocation = #_sourceLocation) {
            _matchFullRange(str, formatStyle: style, expectedUpperBound: str.endIndex, expectedDateComponents: expectedDateComponents, sourceLocation: sourceLocation)
        }

        do {
            // dateFormatter.date(from: "2021-07-01 23:56:32")!
            let expectedDate = Date(timeIntervalSinceReferenceDate: 646876592.0)
            let expectedDateComponentsGMT = DateComponents(timeZone: .gmt, year: 2021, month: 7, day: 1, hour: 23, minute: 56, second: 32)
            verify("2021-07-01T23:56:32Z", .iso8601WithTimeZone(), expectedDate: expectedDate)
            verify("20210701 23:56:32Z", .iso8601WithTimeZone(dateSeparator: .omitted, dateTimeSeparator: .space), expectedDate: expectedDate)
            verify("2021-07-01 15:56:32-0800", .iso8601WithTimeZone(dateTimeSeparator: .space), expectedDate: expectedDate)
            verify("2021-07-01T15:56:32-08:00", .iso8601WithTimeZone(timeZoneSeparator: .colon), expectedDate: expectedDate)
            
            verify("2021-07-01T23:56:32Z", .iso8601ComponentsWithTimeZone(), expectedDateComponents: expectedDateComponentsGMT)
            verify("20210701 23:56:32Z", .iso8601ComponentsWithTimeZone(dateSeparator: .omitted, dateTimeSeparator: .space), expectedDateComponents: expectedDateComponentsGMT)
            
            let expectedDateComponentsPST = DateComponents(timeZone: TimeZone(secondsFromGMT: -3600*8)!, year: 2021, month: 7, day: 1, hour: 15, minute: 56, second: 32)

            verify("2021-07-01 15:56:32-0800", .iso8601ComponentsWithTimeZone(dateTimeSeparator: .space), expectedDateComponents: expectedDateComponentsPST)
            verify("2021-07-01T15:56:32-08:00", .iso8601ComponentsWithTimeZone(timeZoneSeparator: .colon), expectedDateComponents: expectedDateComponentsPST)

        }

        do {
            // fractionalDateFormatter.date(from: "2021-07-01 23:56:32.314")!
            let expectedDate = Date(timeIntervalSinceReferenceDate: 646876592.3139999)
            let expectedDateComponents = DateComponents(timeZone: .gmt, year: 2021, month: 7, day: 1, hour: 23, minute: 56, second: 32, nanosecond: 314000000)

            verify("2021-07-01T23:56:32.314Z", .iso8601WithTimeZone(includingFractionalSeconds: true), expectedDate: expectedDate)
            verify("2021-07-01T235632.314Z", .iso8601WithTimeZone(includingFractionalSeconds: true, timeSeparator: .omitted), expectedDate: expectedDate)
            verify("2021-07-01T23:56:32.314000Z", .iso8601WithTimeZone(includingFractionalSeconds: true), expectedDate: expectedDate)
            
            verify("2021-07-01T23:56:32.314Z", .iso8601ComponentsWithTimeZone(includingFractionalSeconds: true), expectedDateComponents: expectedDateComponents)
            verify("2021-07-01T235632.314Z", .iso8601ComponentsWithTimeZone(includingFractionalSeconds: true, timeSeparator: .omitted), expectedDateComponents: expectedDateComponents)
            verify("2021-07-01T23:56:32.314000Z", .iso8601ComponentsWithTimeZone(includingFractionalSeconds: true), expectedDateComponents: expectedDateComponents)
        }
    }
}
