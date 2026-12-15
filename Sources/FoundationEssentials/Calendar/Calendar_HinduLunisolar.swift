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
internal final class _CalendarHinduLunisolar: Sendable {
}

extension _CalendarHinduLunisolar {
    // The astronomy of the lunisolar months, in Julian days in Universal Time. A day is the Julian day at 0h UT that stands for a local civil date.
    enum Rules {
        // A lunation from one new moon to the next. The name is the month from 1 (Chaitra) to 12 (Phalguna). A lunation without a sankranti is a leap month and takes the name of the next month.
        struct Lunation: Equatable {
            var newMoon: Double
            var nextNewMoon: Double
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
            return Lunation(newMoon: newMoon, nextNewMoon: nextNewMoon, name: sign % 12 + 1, isLeap: sign == self.sign(at: nextNewMoon))
        }

        // The Saka year of a moment in a month: the count of sidereal years of 365.25636 days since the start of the Kali Yuga, moved by the month so that the year changes with Chaitra.
        static func sakaYear(at moment: Double, month: Int) -> Int {
            Int((moment - 588465.5 + Double(4 - month) * 30.0) / 365.25636) - 3179
        }
    }
}

#endif
