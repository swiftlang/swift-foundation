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

#if canImport(FoundationEssentials)
import FoundationEssentials
#endif

#if ICU

// Only ICUPatternGenerator, ICUDateIntervalFormatter and ICUDateFormatter use these.
@available(macOS 12.0, iOS 15.0, tvOS 15.0, watchOS 8.0, *)
extension Date.FormatStyle.DateFieldCollection {
    // Swap regular hour for conversational-style hour option if needed
    func preferredHour(withLocale locale: Locale?) -> Date.FormatStyle.Symbol.SymbolType.HourOption? {
        guard let hour, let locale else {
            return nil
        }

        var showingDayPeriod: Bool
        switch locale.hourCycle {
        case .zeroToEleven:
            showingDayPeriod = true
        case .oneToTwelve:
            showingDayPeriod = true
        case .zeroToTwentyThree:
            showingDayPeriod = false
        case .oneToTwentyFour:
            showingDayPeriod = false
        }

        // default options (template "J" or "j") may display the hour as
        // 12-hour and 24-hour depending on regional preferences, while
        // conversational options (template "C") always shows 12-hour.
        // Only proceed to override J/j with C if displaying 12-hour.
        guard showingDayPeriod else {
            return hour
        }

        var preferredHour: Date.FormatStyle.Symbol.SymbolType.HourOption?

        if locale.language.languageCode == .chinese && locale.region == .taiwan {
            switch hour {
            case .defaultDigitsWithAbbreviatedAMPM:
                preferredHour = .conversationalDefaultDigitsWithAbbreviatedAMPM
            case .twoDigitsWithAbbreviatedAMPM:
                preferredHour = .conversationalTwoDigitsWithAbbreviatedAMPM
            case .defaultDigitsWithWideAMPM:
                preferredHour = .conversationalDefaultDigitsWithWideAMPM
            case .twoDigitsWithWideAMPM:
                preferredHour = .conversationalTwoDigitsWithWideAMPM
            case .defaultDigitsWithNarrowAMPM:
                preferredHour = .conversationalDefaultDigitsWithNarrowAMPM
            case .twoDigitsWithNarrowAMPM:
                preferredHour = .conversationalTwoDigitsWithNarrowAMPM
            case .defaultDigitsNoAMPM, .twoDigitsNoAMPM, .conversationalDefaultDigitsWithAbbreviatedAMPM, .conversationalTwoDigitsWithAbbreviatedAMPM, .conversationalDefaultDigitsWithWideAMPM, .conversationalTwoDigitsWithWideAMPM, .conversationalDefaultDigitsWithNarrowAMPM, .conversationalTwoDigitsWithNarrowAMPM:
                preferredHour = hour
            }
        } else {
            preferredHour = hour
        }

        return preferredHour
    }

    func formatterTemplate(overridingDayPeriodWithLocale locale: Locale?) -> String {
        var ret = ""
        ret.append(era?.rawValue ?? "")
        ret.append(year?.rawValue ?? "")
        ret.append(quarter?.rawValue ?? "")
        ret.append(month?.rawValue ?? "")
        ret.append(week?.rawValue ?? "")
        ret.append(day?.rawValue ?? "")
        ret.append(dayOfYear?.rawValue ?? "")
        ret.append(weekday?.rawValue ?? "")
        ret.append(dayPeriod?.rawValue ?? "")
        let preferredHour = preferredHour(withLocale: locale)
        ret.append(preferredHour?.rawValue ?? "")
        ret.append(minute?.rawValue ?? "")
        ret.append(second?.rawValue ?? "")
        ret.append(secondFraction?.rawValue ?? "")
        ret.append(timeZoneSymbol?.rawValue ?? "")
        return ret
    }

    // Only contains fields greater or equal than `day`, excluding time parts.
    var dateFields: Self {
        Self(era: era, year: year, quarter: quarter, month: month, week: week, day: day, dayOfYear: dayOfYear, weekday: weekday, dayPeriod: dayPeriod)
    }
}

#endif // ICU
