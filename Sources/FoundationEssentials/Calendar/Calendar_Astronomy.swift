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

// Below is for sin/cos

#if canImport(Darwin)
import Darwin
#elseif canImport(Bionic)
@preconcurrency import Bionic
#elseif canImport(Glibc)
@preconcurrency import Glibc
#elseif canImport(Musl)
@preconcurrency import Musl
#elseif canImport(CRT)
import CRT
#elseif os(WASI)
@preconcurrency import WASILibc
#elseif os(Emscripten)
@preconcurrency import EmscriptenLibc
#elseif canImport(math_h)
import math_h
#endif

/// `Docs/Chinese_Calendar_Math.md` explains how all of this works: the two time scales and delta-T, the solar longitude and new-moon series, how a moment becomes a day, and the precision limits. Shared astronomical and Gregorian day-number toolkit for the non-arithmetic calendars (Chinese today; Islamic and Hindu variants can build on it). Solar/lunar theory follows Reingold & Dershowitz, Calendrical Calculations (built on the Meeus and Bretagnon & Simon series); all APIs are calendar-agnostic.
internal enum _CalendarAstronomy {
    static let meanSynodicMonth = 29.530588861
    // J2000, the reference moment of astronomy (2000-01-01 12:00 dynamical time), as a moment in Rata Die days.
    static let j2000 = 730120.5
    static let newMoonZero = 11.458922815770109

    static func polynomial<let count: Int>(_ x: Double, _ coefficients: InlineArray<count, Double>) -> Double {
        var result = 0.0
        var power = 1.0
        for i in 0..<count {
            result += coefficients[i] * power
            power *= x
        }
        return result
    }

    static func mod360(_ x: Double) -> Double {
        var r = x.truncatingRemainder(dividingBy: 360.0)
        if r < 0 { r += 360.0 }
        return r
    }

    static func sinDegrees(_ d: Double) -> Double { sin(d * .pi / 180.0) }
    static func cosDegrees(_ d: Double) -> Double { cos(d * .pi / 180.0) }

    // Proleptic Gregorian y/m/d -> Rata Die (day 1 = 0001-01-01).
    static func gregorianRataDie(_ y: Int, _ m: Int, _ d: Int) -> Int {
        func floorDivide(_ a: Int, _ b: Int) -> Int { a >= 0 ? a / b : -((-a + b - 1) / b) }
        let ym1 = y - 1
        let leap = (floorDivide(y, 4) * 4 == y && floorDivide(y, 100) * 100 != y) || floorDivide(y, 400) * 400 == y
        var r = 365 * ym1 + floorDivide(ym1, 4) - floorDivide(ym1, 100) + floorDivide(ym1, 400)
        r += floorDivide(367 * m - 362, 12) + (m <= 2 ? 0 : (leap ? -1 : -2)) + d
        return r
    }

    static func gregorianYear(ofRataDie day: Int) -> Int {
        var y = Int((Double(day) / 365.2425).rounded(.down)) + 1
        while gregorianRataDie(y, 1, 1) > day { y -= 1 }
        while gregorianRataDie(y + 1, 1, 1) <= day { y += 1 }
        return y
    }

    // The proleptic Gregorian year and month of a Julian day, after Meeus, chapter 7.
    static func gregorianYearAndMonth(julianDay: Double) -> (year: Int, month: Int) {
        let wholeDays = (julianDay + 0.5).rounded(.down)
        let centuryCorrection = ((wholeDays - 1867216.25) / 36524.25).rounded(.down)
        let shiftedDays = wholeDays + 1 + centuryCorrection - (centuryCorrection / 4.0).rounded(.down) + 1524
        let yearCount = ((shiftedDays - 122.1) / 365.25).rounded(.down)
        let monthCount = ((shiftedDays - (365.25 * yearCount).rounded(.down)) / 30.6001).rounded(.down)
        let month = monthCount < 14 ? Int(monthCount) - 1 : Int(monthCount) - 13
        return (month > 2 ? Int(yearCount) - 4716 : Int(yearCount) - 4715, month)
    }

    // Yearly values of dynamical time minus universal time for 1900 to 2050, measured up to 2023 and predicted after. They are in milliseconds, stored as changes from the year before.
    private static let deltaTChanges: [Int16] = [
        1233, 1369, 1443, 1458, 1412, 1320, 1249, 1211, 1209, 1241, 1295, 1322, 1309, 1257, 1165, 1042, 923, 817, 723, 643, 571, 503, 435, 369, 301,
        236, 175, 121, 73, 31, -6, -34, -57, -72, -80, -78, -46, 19, 119, 253, 404, 518, 579, 586, 540, 455, 387, 347, 337, 357,
        390, 378, 481, 443, 447, 280, 331, 500, 500, 470, 440, 410, 470, 560, 700, 810, 890, 860, 910, 980, 990, 1061, 1140, 1114, 991,
        981, 1065, 1013, 1052, 952, 842, 786, 790, 831, 554, 529, 451, 497, 481, 555, 710, 744, 813, 863, 801, 843, 666, 671, 501, 361,
        262, 209, 174, 100, 114, 158, 301, 311, 319, 293, 255, 278, 304, 374, 363, 459, 490, 375, 252, 141, -2, -65, -111, -83, -100,
        -100, -100, 0, 237, 239, 242, 244, 246, 249, 251, 253, 256, 259, 261, 263, 266, 269, 271, 274, 277, 279, 282, 285, 287, 291,
    ]

    private static let deltaTTable: [Double] = {
        var milliseconds = -2053
        var table = [Double(milliseconds) / 1000]
        for change in deltaTChanges {
            milliseconds += Int(change)
            table.append(Double(milliseconds) / 1000)
        }
        return table
    }()

    // Delta T, dynamical minus universal time, as a fraction of a day. From 1900 to 2050 it reads the table by month, and outside it uses the polynomials of Espenak and Meeus (NASA Goddard).
    static func ephemerisCorrection(_ moment: Double) -> Double {
        let date = gregorianYearAndMonth(julianDay: moment + 1721424.5)
        let fractionalYear = Double(date.year) + (Double(date.month) - 0.5) / 12.0
        if fractionalYear >= 1900 && fractionalYear < 2051 {
            let offset = fractionalYear - 1900
            let index = min(Int(offset), deltaTTable.count - 2)
            return (deltaTTable[index] + (offset - Double(index)) * (deltaTTable[index + 1] - deltaTTable[index])) / 86400.0
        }
        let yearInt = date.year
        let fixedMidYear = gregorianRataDie(yearInt, 7, 1)
        let c = (Double(fixedMidYear) - 693596.0) / 36525.0
        let y1700 = Double(yearInt - 1700)
        let y1600 = Double(yearInt - 1600)
        let y1000 = Double(yearInt - 1000) / 100.0
        let y0 = Double(yearInt) / 100.0
        let y1820 = Double(yearInt - 1820) / 100.0

        switch yearInt {
        case 2051...2150:
            return (-20.0 + 32.0 * Double((yearInt - 1820) * (yearInt - 1820)) / 10000.0
                    - 0.5628 * Double(2150 - yearInt)) / 86400.0
        case 1800...1899:
            return polynomial(c, [-0.000009, 0.003844, 0.083563, 0.865736,
                            4.867575, 15.845535, 31.332267, 38.291999,
                            28.316289, 11.636204, 2.043794])
        case 1700...1799:
            return polynomial(y1700, [8.118780842, -0.005092142, 0.003336121,
                                -0.0000266484]) / 86400.0
        case 1600...1699:
            return polynomial(y1600, [120.0, -0.9808, -0.01532, 0.000140272128]) / 86400.0
        case 500...1599:
            return polynomial(y1000, [1574.2, -556.01, 71.23472, 0.319781,
                                -0.8503463, -0.005050998, 0.0083572073]) / 86400.0
        case -499...499:
            return polynomial(y0, [10583.6, -1014.41, 33.78311, -5.952053,
                             -0.1798452, 0.022174192, 0.0090316521]) / 86400.0
        default:
            return (-20.0 + 32.0 * y1820 * y1820) / 86400.0
        }
    }

    static func universalFromDynamical(_ dynamical: Double) -> Double {
        dynamical - ephemerisCorrection(dynamical)
    }

    static func julianCenturies(_ moment: Double) -> Double {
        (moment + ephemerisCorrection(moment) - j2000) / 36525.0
    }

    static func nutation(_ c: Double) -> Double {
        let a = 124.90 - 1934.134 * c + 0.002063 * c * c
        let b = 201.11 + 72001.5377 * c + 0.00057 * c * c
        return -0.004778 * sinDegrees(a) - 0.0003667 * sinDegrees(b)
    }

    static func aberration(_ c: Double) -> Double {
        0.0000974 * cosDegrees(177.63 + 35999.01848 * c) - 0.005575
    }

    private static let solarTerms: InlineArray<49, (coefficient: Double, addend: Double, multiplier: Double)> = [
        (403406, 270.54861, 0.9287892),
        (195207, 340.19128, 35999.1376958),
        (119433, 63.91854, 35999.4089666),
        (112392, 331.26220, 35998.7287385),
        (3891, 317.843, 71998.20261),
        (2819, 86.631, 71998.4403),
        (1721, 240.052, 36000.35726),
        (660, 310.26, 71997.4812),
        (350, 247.23, 32964.4678),
        (334, 260.87, -19.4410),
        (314, 297.82, 445267.1117),
        (268, 343.14, 45036.8840),
        (242, 166.79, 3.1008),
        (234, 81.53, 22518.4434),
        (158, 3.50, -19.9739),
        (132, 132.75, 65928.9345),
        (129, 182.95, 9038.0293),
        (114, 162.03, 3034.7684),
        (99, 29.8, 33718.148),
        (93, 266.4, 3034.448),
        (86, 249.2, -2280.773),
        (78, 157.6, 29929.992),
        (72, 257.8, 31556.493),
        (68, 185.1, 149.588),
        (64, 69.9, 9037.750),
        (46, 8.0, 107997.405),
        (38, 197.1, -4444.176),
        (37, 250.4, 151.771),
        (32, 65.3, 67555.316),
        (29, 162.7, 31556.080),
        (28, 341.5, -4561.540),
        (27, 291.6, 107996.706),
        (27, 98.5, 1221.655),
        (25, 146.7, 62894.167),
        (24, 110.0, 31437.369),
        (21, 5.2, 14578.298),
        (21, 342.6, -31931.757),
        (20, 230.9, 34777.243),
        (18, 256.1, 1221.999),
        (17, 45.3, 62894.511),
        (14, 242.9, -4442.039),
        (13, 115.2, 107997.909),
        (13, 151.8, 119.066),
        (13, 285.3, 16859.071),
        (12, 53.3, -4.578),
        (10, 126.6, 26895.292),
        (10, 205.7, -39.127),
        (10, 85.9, 12297.536),
        (10, 146.1, 90073.778),
    ]

    // Solar longitude in degrees [0, 360), 49-term Bretagnon & Simon series.
    static func solarLongitude(at moment: Double) -> Double {
        let c = julianCenturies(moment)
        var lambda = 0.0
        for i in 0..<49 {
            let term = solarTerms[i]
            lambda += term.coefficient * sinDegrees(term.addend + term.multiplier * c)
        }
        lambda *= 0.000005729577951308232
        lambda += 282.7771834 + 36000.76953744 * c
        return mod360(lambda + aberration(c) + nutation(c))
    }


    private static let newMoonTerms: InlineArray<24, (sine: Double, solar: Double, lunar: Double, argument: Double)> = [
        (sine: -0.40720, solar: 0, lunar: 1, argument: 0),
        (sine: 0.17241, solar: 1, lunar: 0, argument: 0),
        (sine: 0.01608, solar: 0, lunar: 2, argument: 0),
        (sine: 0.01039, solar: 0, lunar: 0, argument: 2),
        (sine: 0.00739, solar: -1, lunar: 1, argument: 0),
        (sine: -0.00514, solar: 1, lunar: 1, argument: 0),
        (sine: 0.00208, solar: 2, lunar: 0, argument: 0),
        (sine: -0.00111, solar: 0, lunar: 1, argument: -2),
        (sine: -0.00057, solar: 0, lunar: 1, argument: 2),
        (sine: 0.00056, solar: 1, lunar: 2, argument: 0),
        (sine: -0.00042, solar: 0, lunar: 3, argument: 0),
        (sine: 0.00042, solar: 1, lunar: 0, argument: 2),
        (sine: 0.00038, solar: 1, lunar: 0, argument: -2),
        (sine: -0.00024, solar: -1, lunar: 2, argument: 0),
        (sine: -0.00007, solar: 2, lunar: 1, argument: 0),
        (sine: 0.00004, solar: 0, lunar: 2, argument: -2),
        (sine: 0.00004, solar: 3, lunar: 0, argument: 0),
        (sine: 0.00003, solar: 1, lunar: 1, argument: -2),
        (sine: 0.00003, solar: 0, lunar: 2, argument: 2),
        (sine: -0.00003, solar: 1, lunar: 1, argument: 2),
        (sine: 0.00003, solar: -1, lunar: 1, argument: 2),
        (sine: -0.00002, solar: -1, lunar: 1, argument: -2),
        (sine: -0.00002, solar: 1, lunar: 3, argument: 0),
        (sine: 0.00002, solar: 0, lunar: 4, argument: 0),
    ]

    private static let newMoonExtraTerms: InlineArray<13, (addend: Double, multiplier: Double, coefficient: Double)> = [
        (addend: 251.88, multiplier: 0.016321, coefficient: 0.000165),
        (addend: 251.83, multiplier: 26.651886, coefficient: 0.000164),
        (addend: 349.42, multiplier: 36.412478, coefficient: 0.000126),
        (addend: 84.66, multiplier: 18.206239, coefficient: 0.000110),
        (addend: 141.74, multiplier: 53.303771, coefficient: 0.000062),
        (addend: 207.14, multiplier: 2.453732, coefficient: 0.000060),
        (addend: 154.84, multiplier: 7.306860, coefficient: 0.000056),
        (addend: 34.52, multiplier: 27.261239, coefficient: 0.000047),
        (addend: 207.19, multiplier: 0.121824, coefficient: 0.000042),
        (addend: 291.34, multiplier: 1.844379, coefficient: 0.000040),
        (addend: 161.72, multiplier: 24.198154, coefficient: 0.000037),
        (addend: 239.56, multiplier: 25.513099, coefficient: 0.000035),
        (addend: 331.55, multiplier: 3.592518, coefficient: 0.000023),
    ]

    // Moment of the nth new moon since the 24724-indexed epoch; Meeus 24+13 terms.
    static func nthNewMoon(_ n: Int) -> Double {
        let k = Double(n) - 24724.0
        let c = k / 1236.85
        let approx = j2000
            + (5.09766 + meanSynodicMonth * 1236.85 * c
               + 0.00015437 * c * c
               - 0.00000015 * c * c * c
               + 0.00000000073 * c * c * c * c)
        let e = 1.0 - 0.002516 * c - 0.0000074 * c * c
        let solarAnomaly = 2.5534 + 1236.85 * 29.10535670 * c
            - 0.0000014 * c * c - 0.00000011 * c * c * c
        let lunarAnomaly = 201.5643 + 385.81693528 * 1236.85 * c
            + 0.0107582 * c * c + 0.00001238 * c * c * c
            - 0.000000058 * c * c * c * c
        let moonArgument = 160.7108 + 390.67050284 * 1236.85 * c
            - 0.0016118 * c * c - 0.00000227 * c * c * c
            + 0.000000011 * c * c * c * c
        let omega = 124.7746 + (-1.56375588) * 1236.85 * c
            + 0.0020672 * c * c + 0.00000215 * c * c * c

        var correction = -0.00017 * sinDegrees(omega)
        for i in 0..<24 {
            let term = newMoonTerms[i]
            let ePow = pow(e, term.solar.magnitude)
            let arg = term.solar * solarAnomaly + term.lunar * lunarAnomaly + term.argument * moonArgument
            correction += term.sine * ePow * sinDegrees(arg)
        }
        let extra = 0.000325 * sinDegrees(299.77 + 132.8475848 * c - 0.009173 * c * c)
        var additional = 0.0
        for i in 0..<13 {
            let term = newMoonExtraTerms[i]
            additional += term.coefficient * sinDegrees(term.addend + term.multiplier * k)
        }
        return universalFromDynamical(approx + correction + extra + additional)
    }

    static func numberOfNewMoonAtOrAfter(_ moment: Double) -> Int {
        let rawN = ((moment - newMoonZero) / meanSynodicMonth).rounded()
        var n = Int(rawN)
        while nthNewMoon(n) < moment { n += 1 }
        while nthNewMoon(n - 1) >= moment { n -= 1 }
        return n
    }

    static func newMoonAtOrAfter(_ moment: Double) -> Double {
        nthNewMoon(numberOfNewMoonAtOrAfter(moment))
    }

    static func newMoonBefore(_ moment: Double) -> Double {
        nthNewMoon(numberOfNewMoonAtOrAfter(moment) - 1)
    }
}

// MARK: - A simple model of the moon

extension _CalendarAstronomy {
    /// A simple model of the sun and the moon, from the formulas of Duffett-Smith, "Practical Astronomy with your Calculator".
    /// For 1899 to 2100 a table corrects the position of the sun by up to 0.07 degrees. Other years have no corrections.
    /// `.islamic` computes its months with this model: a month starts on the first day whose 00:00 UTC comes after a new moon.
    enum SimpleMoon {
        /// How far the moon is ahead of the sun along their path in the sky, in degrees from -180 to 180. The time is in milliseconds since 1970. It is 0 at the new moon and positive after it.
        static func angleFromSun(atMillisecondsSince1970 time: Double) -> Double {
            let day = (time - julianEpochMilliseconds) / 86_400_000.0 - epochJulianDay

            // The sun: where it would be if it moved at an even speed (its mean anomaly), then its true place on its elliptic orbit, from Kepler's equation.
            let epochAngle = norm2Pi(Double.pi * 2.0 / tropicalYear * day)
            let meanAnomalySun = norm2Pi(epochAngle + sunLongitudeAtEpoch - sunLongitudeOfPerigee)
            let sunLongitude = correctedSunLongitude(norm2Pi(trueAnomaly(meanAnomalySun, eccentricity: sunEccentricity) + sunLongitudeOfPerigee), atMillisecondsSince1970: time)

            // The moon: its mean longitude and anomaly, with the corrections for evection, the annual equation, the equation of the center and the variation.
            let meanLongitude = norm2Pi(moonDegreesPerDay * Double.pi / 180 * day + moonLongitudeAtEpoch)
            var meanAnomalyMoon = norm2Pi(meanLongitude - 0.1114041 * Double.pi / 180 * day - moonLongitudeOfPerigee)
            let evection = 1.2739 * Double.pi / 180 * sin(2 * (meanLongitude - sunLongitude) - meanAnomalyMoon)
            let annual = 0.1858 * Double.pi / 180 * sin(meanAnomalySun)
            let anomalyCorrection = 0.3700 * Double.pi / 180 * sin(meanAnomalySun)
            meanAnomalyMoon += evection - annual - anomalyCorrection
            let center = 6.2886 * Double.pi / 180 * sin(meanAnomalyMoon)
            let longitudeCorrection = 0.2140 * Double.pi / 180 * sin(2 * meanAnomalyMoon)
            var moonLongitude = meanLongitude + evection + center - annual + longitudeCorrection
            moonLongitude += 0.6583 * Double.pi / 180 * sin(2 * (moonLongitude - sunLongitude))

            // From the plane of the moon's orbit to the ecliptic.
            var nodeLongitude = norm2Pi(moonLongitudeOfNode - 0.0529539 * Double.pi / 180 * day)
            nodeLongitude -= 0.16 * Double.pi / 180 * sin(meanAnomalySun)
            let sinFromNode = sin(moonLongitude - nodeLongitude)
            let cosFromNode = cos(moonLongitude - nodeLongitude)
            let moonEclipticLongitude = atan2(sinFromNode * cos(moonInclination), cosFromNode) + nodeLongitude

            let age = norm2Pi(moonEclipticLongitude - sunLongitude) * 180 / Double.pi
            return age > 180 ? age - 360 : age
        }

        /// The mean number of days from one new moon to the next in this model.
        static let meanDaysBetweenNewMoons = 360 / (moonDegreesPerDay - 360 / tropicalYear)

        private static let julianEpochMilliseconds = -210_866_760_000_000.0
        private static let epochJulianDay = 2_447_891.5
        private static let tropicalYear = 365.242191
        private static let moonDegreesPerDay = 13.1763966
        private static let sunLongitudeAtEpoch = 279.403303 * Double.pi / 180
        private static let sunLongitudeOfPerigee = 282.768422 * Double.pi / 180
        private static let sunEccentricity = 0.016713
        private static let moonLongitudeAtEpoch = 318.351648 * Double.pi / 180
        private static let moonLongitudeOfPerigee = 36.340410 * Double.pi / 180
        private static let moonLongitudeOfNode = 318.510107 * Double.pi / 180
        private static let moonInclination = 5.145366 * Double.pi / 180

        private static func norm2Pi(_ angle: Double) -> Double {
            angle - Double.pi * 2.0 * (angle / (Double.pi * 2.0)).rounded(.down)
        }

        // Solves Kepler's equation by Newton's method, then gives the true anomaly.
        private static func trueAnomaly(_ meanAnomaly: Double, eccentricity: Double) -> Double {
            var eccentricAnomaly = meanAnomaly
            var delta: Double
            repeat {
                delta = eccentricAnomaly - eccentricity * sin(eccentricAnomaly) - meanAnomaly
                eccentricAnomaly = eccentricAnomaly - delta / (1 - eccentricity * cos(eccentricAnomaly))
            } while abs(delta) > 1e-5
            return 2.0 * atan(tan(eccentricAnomaly / 2) * ((1 + eccentricity) / (1 - eccentricity)).squareRoot())
        }

        // Apple's correction of the computed sun longitude. Between two winter solstices, it changes in straight lines between the values at the solstice, the equinoxes and the summer solstice.
        private static func correctedSunLongitude(_ longitude: Double, atMillisecondsSince1970 time: Double) -> Double {
            let first = 10_000.0 * Double(winterSolstice(0))
            let last = 10_000.0 * Double(winterSolstice(winterSolsticeOffsets.count - 1))
            guard time >= first && time < last else { return longitude }
            var index = Int(Int32(Double(winterSolsticeOffsets.count) * (time - first) / (last - first)))
            var current = Int32(time / 10_000.0)
            while index > 0 && current < winterSolstice(index) { index -= 1 }
            while index < winterSolsticeOffsets.count - 2 && current >= winterSolstice(index + 1) { index += 1 }
            current -= winterSolstice(index)
            // The average times from a winter solstice to the next equinoxes and summer solstice, in units of 10 seconds.
            let springEquinox: Int32 = 768_903, summerSolstice: Int32 = 1_570_332, autumnEquinox: Int32 = 2_379_459
            let factor: Double
            let (start, end): (Int8, Int8)
            if current < springEquinox {
                factor = Double(current) / Double(springEquinox)
                (start, end) = (sunCorrections[4 * index], sunCorrections[4 * index + 1])
            } else if current < summerSolstice {
                factor = Double(current - springEquinox) / Double(summerSolstice - springEquinox)
                (start, end) = (sunCorrections[4 * index + 1], sunCorrections[4 * index + 2])
            } else if current < autumnEquinox {
                factor = Double(current - summerSolstice) / Double(autumnEquinox - summerSolstice)
                (start, end) = (sunCorrections[4 * index + 2], sunCorrections[4 * index + 3])
            } else {
                factor = Double(current - autumnEquinox) / Double(winterSolstice(index + 1) - winterSolstice(index) - autumnEquinox)
                (start, end) = (sunCorrections[4 * index + 3], sunCorrections[4 * index + 4])
            }
            var corrected = longitude + (Double(start) + factor * Double(Int(end) - Int(start))) / 100_000.0
            if corrected >= 2 * Double.pi {
                corrected -= 2 * Double.pi
            } else if corrected < 0 {
                corrected += 2 * Double.pi
            }
            return corrected
        }

        // The December solstices of 1899 to 2100, in units of 10 seconds since 1970. One comes every 3,155,697 units (365.2422 days), and the table holds how far each one is from that.
        private static let firstWinterSolstice: Int32 = -220_984_881
        private static let winterSolsticeOffsets: InlineArray<202, Int8> = [
            -63, -90, -51, 0, -27, 0, 3, 0, 51, 6, -9, 6, -45, -30, -27, -42, // 1899-1914
            -15, -54, -69, -36, -57, -54, -45, -48, -9, 6, 21, 60, 33, 12, 9, -12, // 1915-1930
            -9, -36, -69, -60, -69, -66, -33, -24, -3, -6, -9, 24, 27, 6, -3, 0, // 1931-1946
            3, 6, 9, 12, -3, -42, -51, -30, -45, -48, -51, -42, -15, 0, 21, 60, // 1947-1962
            45, 30, 39, 30, 21, -12, -45, -30, -39, -42, -9, -18, -21, -18, -27, 24, // 1963-1978
            21, 0, 33, 18, 33, 54, 27, 54, 21, -24, 3, -24, -45, -42, -81, -36, // 1979-1994
            -9, -12, 57, 54, 45, 72, 33, 54, 57, -12, 9, -6, -33, 12, -27, -18, // 1995-2010
            -3, -48, 9, 24, -3, 36, 3, 30, 75, 36, 81, 78, 15, 36, -3, -18, // 2011-2026
            -3, -72, -45, -12, -33, 36, 33, 30, 75, 30, 57, 90, 21, 42, 15, -6, // 2027-2042
            39, 0, 9, 30, -33, 0, 3, -18, 15, -18, -3, 60, 39, 78, 87, 48, // 2043-2058
            69, 30, 15, 42, -21, -36, -21, -48, 3, 0, 3, 48, 15, 36, 63, 36, // 2059-2074
            51, 30, 15, 60, 45, 36, 39, -6, -9, -18, -33, -6, -27, -36, 3, 12, // 2075-2090
            45, 66, 63, 84, 69, 48, 51, 18, -15, -30, // 2091-2100
        ]

        private static func winterSolstice(_ index: Int) -> Int32 {
            firstWinterSolstice + Int32(index) * 3_155_697 + Int32(winterSolsticeOffsets[index])
        }

        // The corrections of the sun longitude, in radians times 100,000. Each winter solstice above has four: at that solstice, and at the spring equinox, summer solstice and autumn equinox after it.
        private static let sunCorrections: InlineArray<808, Int8> = [
            85, 25, -89, -32, 90, 30, -88, -33, 81, 26, -86, -29, 69, 14, -87, -30, // 1899-1902
            74, 21, -84, -38, 68, 7, -98, -40, 66, 0, -100, -35, 66, 10, -91, -41, // 1903-1906
            54, 3, -100, -42, 63, 7, -97, -40, 65, 6, -90, -36, 61, 3, -88, -33, // 1907-1910
            70, 20, -79, -36, 66, 19, -84, -31, 65, 14, -80, -22, 67, 25, -64, -24, // 1911-1914
            61, 16, -71, -26, 68, 14, -72, -22, 70, 15, -68, -19, 62, 9, -74, -20, // 1915-1918
            66, 20, -71, -24, 64, 16, -80, -28, 61, 6, -82, -29, 61, 15, -67, -34, // 1919-1922
            52, 12, -76, -43, 48, 8, -78, -37, 44, 8, -68, -32, 35, -2, -72, -33, // 1923-1926
            40, 2, -67, -32, 43, 0, -74, -30, 43, -6, -78, -24, 46, 7, -62, -22, // 1927-1930
            45, 8, -69, -27, 49, 7, -69, -23, 55, 13, -54, -17, 52, 10, -56, -22, // 1931-1934
            53, 22, -49, -21, 52, 23, -52, -19, 44, 12, -54, -17, 41, 16, -40, -18, // 1935-1938
            36, 8, -49, -26, 36, 0, -59, -25, 35, -2, -52, -20, 28, -7, -60, -26, // 1939-1942
            26, -2, -62, -27, 30, -2, -63, -28, 31, -11, -68, -30, 29, -1, -51, -29, // 1943-1946
            27, 4, -55, -34, 26, 1, -59, -29, 24, 3, -40, -16, 23, 1, -41, -21, // 1947-1950
            25, 3, -40, -19, 32, 4, -38, -11, 33, 0, -44, -12, 28, 8, -31, -8, // 1951-1954
            30, 11, -35, -14, 30, 4, -45, -17, 29, 4, -30, -10, 27, 2, -35, -22, // 1955-1958
            20, 3, -39, -25, 16, 3, -38, -18, 11, -6, -44, -24, 2, -9, -34, -23, // 1959-1962
            4, -10, -39, -28, 6, -18, -50, -29, 4, -16, -37, -15, 4, -11, -38, -22, // 1963-1966
            5, -7, -40, -21, 11, -4, -32, -12, 17, -3, -31, -16, 13, 5, -16, -13, // 1967-1970
            14, 11, -14, -12, 14, 9, -21, -11, 6, 2, -7, 1, 7, 0, -7, -7, // 1971-1974
            7, -3, -18, -12, 5, -8, -19, -2, 6, -11, -28, -12, -4, -11, -24, -14, // 1975-1978
            -5, -10, -27, -18, -1, -15, -38, -27, -9, -19, -25, -18, -7, -14, -21, -26, // 1979-1982
            -11, -9, -27, -29, -16, -11, -19, -12, -11, -11, -16, -16, -18, -11, -7, -12, // 1983-1986
            -12, -9, -3, -7, -4, -9, -12, -10, -10, -12, -2, 6, -6, -5, 0, 1, // 1987-1990
            -2, -2, -6, -6, -4, -7, -3, 5, 2, -5, -2, -4, -7, -3, 0, -10, // 1991-1994
            -13, -2, 0, -8, -13, -6, -9, -17, -29, -18, -2, -9, -29, -22, 0, -14, // 1995-1998
            -28, -22, -11, -23, -34, -31, -12, -9, -27, -26, -10, -11, -33, -21, -7, -15, // 1999-2002
            -34, -20, -4, -8, -21, -15, -4, -13, -26, -19, 5, -4, -24, -11, 15, -2, // 2003-2006
            -19, -2, 10, -7, -29, -10, 12, 9, -22, -10, 19, 7, -25, -10, 21, 0, // 2007-2010
            -29, -15, 17, 4, -21, -14, 9, -2, -33, -22, 11, 1, -37, -21, 13, 0, // 2011-2014
            -33, -16, 5, -15, -42, -29, 3, -6, -36, -25, 10, -10, -42, -18, 12, -18, // 2015-2018
            -53, -22, 12, -9, -45, -20, 11, -10, -56, -29, 19, -4, -56, -31, 26, 0, // 2019-2022
            -44, -23, 20, -7, -49, -31, 17, 8, -42, -25, 24, 12, -40, -15, 27, 3, // 2023-2026
            -44, -19, 24, 9, -31, -13, 28, 4, -37, -15, 34, 4, -45, -16, 37, 5, // 2027-2030
            -41, -6, 34, -3, -56, -21, 30, 5, -57, -27, 37, 7, -57, -24, 36, -5, // 2031-2034
            -67, -37, 24, -1, -59, -36, 23, -1, -65, -37, 25, -1, -73, -41, 26, 0, // 2035-2038
            -60, -29, 26, -8, -65, -37, 24, 0, -60, -35, 34, 5, -57, -17, 42, -1, // 2039-2042
            -67, -22, 37, 6, -60, -20, 45, 10, -63, -23, 53, 10, -68, -29, 54, 13, // 2043-2046
            -56, -20, 51, 9, -64, -27, 46, 17, -65, -30, 49, 20, -62, -19, 54, 8, // 2047-2050
            -70, -29, 43, 9, -64, -31, 44, 6, -68, -30, 51, 1, -82, -36, 47, 0, // 2051-2054
            -78, -28, 47, -1, -87, -39, 44, 4, -90, -48, 48, 9, -83, -37, 56, 1, // 2055-2058
            -88, -44, 44, 6, -81, -41, 46, 12, -79, -33, 58, 12, -85, -37, 55, 13, // 2059-2062
            -73, -26, 62, 14, -71, -27, 64, 17, -75, -30, 69, 22, -70, -13, 80, 18, // 2063-2066
            -82, -21, 70, 19, -82, -28, 71, 24, -84, -30, 80, 19, -94, -43, 69, 13, // 2067-2070
            -88, -40, 63, 12, -93, -45, 58, 14, -100, -53, 55, 15, -95, -40, 63, 7, // 2071-2074
            -99, -43, 55, 3, -96, -47, 57, 8, -94, -37, 73, 8, -104, -38, 70, 7, // 2075-2078
            -102, -33, 74, 14, -101, -34, 82, 22, -102, -43, 84, 27, -94, -32, 94, 27, // 2079-2082
            -94, -33, 85, 28, -93, -39, 81, 34, -91, -31, 95, 34, -97, -36, 85, 25, // 2083-2086
            -94, -35, 83, 24, -93, -36, 86, 23, -102, -44, 81, 19, -105, -33, 89, 17, // 2087-2090
            -113, -37, 80, 14, -118, -52, 75, 15, -118, -50, 91, 17, -123, -56, 83, 10, // 2091-2094
            -121, -54, 79, 17, -118, -51, 86, 26, -119, -55, 84, 25, -113, -41, 97, 28, // 2095-2098
            -108, -39, 94, 27, -105, 0, 0, 0, // 2099-2100
        ]
    }
}

#if !hasFeature(Embedded)

// The apparent positions of the sun and the moon, the Lahiri ayanamsa, and sunrise and sunset, for the Hindu calendars. Times are Julian days in Universal Time.
// `Docs/Hindu_Calendar_Math.md` explains how this works: the two time scales, the sun, the ayanamsa, the Surya Siddhanta sun, sunrise and sunset, the moon, and the place.
// The sun is Moshier's truncation of the VSOP87 series of Bretagnon and Francou, with the IAU 1980 nutation and the annual aberration. Sunrise and sunset follow Meeus, chapter 15.
internal enum _CalendarEphemeris {
    static let radiansPerDegree = Double.pi / 180.0
    static let degreesPerRadian = 180.0 / Double.pi
    static let radiansPerArcsecond = 4.8481368110953599359e-6
    // J2000, the reference moment of astronomy (2000-01-01 12:00 dynamical time), as a Julian day.
    static let julianDayJ2000 = 2451545.0

    // An angle in degrees from 0 up to 360. A tiny negative angle gives 0, because 360 minus it rounds to 360.
    static func normalizedDegrees(_ angle: Double) -> Double {
        var result = angle.truncatingRemainder(dividingBy: 360.0)
        if result < 0 { result += 360.0 }
        return result < 360.0 ? result : 0.0
    }

    // MARK: Years far from today

    // The mean lengths of a lunation and of a sidereal year in days. The searches for new moons and sankrantis start from guesses that move by these lengths.
    static let meanLunation = 29.530588853
    static let siderealYear = 365.25636

    // The Julian days of 1 January -9999 and 1 January 10000. Far from today the series are not sound, so outside these days the sun and the moon move at their mean speeds.
    private static let seriesRange = -1930999.5...5373484.5

    // An angle outside the range of the series. It is the series value at the nearer end of the range, moved by a constant number of degrees for each day. It is nil inside the range.
    private static func meanAngle(_ julianDay: Double, degreesPerDay: Double, series: (Double) -> Double) -> Double? {
        if seriesRange.contains(julianDay) { return nil }
        let end = julianDay < seriesRange.lowerBound ? seriesRange.lowerBound : seriesRange.upperBound
        return normalizedDegrees(series(end) + (julianDay - end) * degreesPerDay)
    }

    // MARK: The sun

    private static let planetFrequencies: [Double] = [53810162868.8982, 21066413643.3548, 12959774228.3429, 6890507749.3988, 1092566037.7991, 439960985.5372, 154248119.3933, 78655032.0744, 52272245.1795]
    private static let planetPhases: [Double] = [252.25090552 * 3600.0, 181.97980085 * 3600.0, 100.46645683 * 3600.0, 355.43299958 * 3600.0, 34.35151874 * 3600.0, 50.07744430 * 3600.0, 314.05500511 * 3600.0, 304.34866548 * 3600.0, 860492.1546]
    private static let maximumHarmonics: [Int] = [1, 9, 14, 17, 5, 5, 2, 1, 0]
    private static let harmonicStride = 17

    // The amplitudes of the series for the longitude of the Earth-Moon barycenter, in arcseconds.
    private static let earthTerms: [Double] = [
        -65.54655, -232.74963, 12959774227.57587, 361678.59587, 2.52679, -4.93511, 2.46852, -8.88928, 6.66257, -1.94502, 0.66887, -0.06141, 0.08893, 0.18971, 0.00068, -0.00307,
        0.03092, 0.03214, -0.14321, 0.22548, 0.00314, -0.00221, 8.98017, 7.25747, -1.06655, 1.19671, -2.42276, 0.29621, 1.55635, 0.99167, -0.00026, 0.00187,
        0.00189, 0.02742, 0.00158, 0.01475, 0.00353, -0.02048, -0.01775, -0.01023, 0.01927, -0.03122, -1.55440, -4.97423, 2.14765, -2.77045, 1.02707, 0.55507,
        -0.08066, 0.18479, 0.00750, 0.00583, -0.16977, 0.35555, 0.32036, 0.01309, 0.54625, 0.08167, 0.10681, 0.17231, -0.02287, 0.01631, -0.00866, -0.00190,
        0.00016, -0.01514, -0.00073, 0.04205, -0.00072, 0.01490, -0.38831, 0.41043, -1.11857, -0.84329, 1.15123, -1.34167, 0.01026, -0.00432, -0.02833, -0.00705,
        -0.00285, 0.01645, -0.01234, 0.05609, -0.01893, -0.00171, -0.30527, 0.45390, 0.56713, 0.70030, 1.27125, -0.76481, 0.34857, -2.60318, -0.00160, 0.00643,
        0.28492, -0.37998, 0.23347, 0.00540, 0.00342, 0.04406, 0.00037, -0.02449, 0.01469, 1.59358, 0.24956, 0.71066, 0.25477, -0.98371, -0.69412, 0.19687,
        -0.44423, -0.83331, 0.49647, -0.31021, 0.05696, -0.00802, -0.14423, -0.04719, 0.16762, -0.01234, 0.02481, 0.03465, 0.01091, 0.02123, 0.08212, -0.07375,
        0.01524, -0.07388, 0.06673, -0.22486, 0.10026, -0.00559, 0.14711, -0.11680, 0.05460, 0.02749, -1.04467, 0.34273, -0.67582, -2.15117, 2.47372, -0.04332,
        0.05016, -0.03991, 0.01908, 0.00943, 0.07321, -0.23637, 0.10564, -0.00446, -0.09523, -0.30710, 0.17400, -0.10681, 0.05104, -0.14078, 0.01390, 0.07288,
        -0.26308, -0.20717, 0.20773, -0.37096, -0.00205, -0.27274, -0.00792, -0.00183, 0.02985, 0.04895, 0.03785, -0.14731, 0.02976, -0.02495, -0.02644, -0.04085,
        -0.00843, 0.00027, 0.00090, 0.00611, 0.00040, 4.83425, 0.01692, -0.01335, 0.04482, -0.03602, 0.01672, 0.00838, 0.03682, -0.11206, 0.05163, -0.00219,
        -0.08381, -0.20911, 0.16400, -0.13325, -0.05945, 0.02114, -0.00710, -0.04695, -0.01657, -0.00513, -0.06999, -0.23054, 0.13128, -0.07975, 0.00054, -0.00699,
        -0.01253, -0.04007, 0.00658, -0.00607, -0.48696, 0.31859, -0.84292, -0.87950, 1.30507, -0.94042, -0.00234, 0.00339, -0.30647, -0.24605, 0.24948, -0.43369,
        -0.64033, 0.20754, -0.43829, -1.31801, 1.55412, -0.02893, -0.02323, 0.02181, -0.00398, -0.01548, -0.08005, -0.01537, -0.00362, -0.02033, 0.00028, -0.03732,
        -0.14083, -7.21175, -0.07430, 0.01886, -0.00223, 0.01915, -0.02270, -0.03702, 0.10167, -0.02917, 0.00879, -2.04198, -0.00433, -0.41764, 0.00671, -0.00030,
        0.00070, -0.01066, 0.01144, -0.03190, -0.29653, 0.38638, -0.16611, -0.07661, 0.22071, 0.14665, 0.02487, 0.13524, -275.60942, -335.52251, -413.89009, 359.65390,
        1396.49813, 1118.56095, 2559.41622, -3393.39088, -6717.66079, -1543.17403, -1.90405, -0.22958, -0.57989, -0.36584, -0.04547, -0.14164, 0.00749, -0.03973, 0.00033, 0.01842,
        -0.08301, -0.03523, -0.00408, -0.02008, 0.00008, 0.00778, -0.00046, 0.02760, -0.03135, 0.07710, 0.06130, 0.04003, -0.04703, 0.00671, -0.00754, -0.01000,
        -0.01902, -0.00125, -0.00264, -0.00903, -0.02672, 0.12765, -0.03872, 0.03532, -0.01534, -0.00710, -0.01087, 0.01124, -0.01664, 0.06304, -0.02779, 0.00214,
        -0.01279, -5.51814, 0.05847, -0.02093, 0.03950, 0.06696, -0.04064, 0.02687, 0.01478, -0.02169, 0.05821, 0.03301, -0.03861, 0.07535, 0.00290, -0.00644,
        0.00631, 0.12905, 0.02400, 0.13194, -0.14339, 0.00529, 0.00343, 0.00819, 0.02692, -0.03332, -0.07284, -0.02064, 0.07038, 0.03999, 0.02759, 0.07599,
        0.00033, 0.00641, 0.00128, 0.02032, -0.00852, 0.00680, 0.23019, 0.17100, 0.09861, 0.55013, -0.00192, 0.00953, -0.00943, 0.01783, 0.05975, 0.01486,
        0.00160, 0.01558, -0.01629, -0.02035, 0.01533, 2.73176, 0.05858, -0.01327, 0.00209, -0.01506, 0.00755, 0.03300, -0.00796, -0.65270, 0.02305, 0.00165,
        -0.02512, 0.06560, 0.16108, -0.02087, 0.00016, 0.10729, 0.04175, 0.00559, 0.01176, 0.00110, 15.15730, -0.52460, -37.16535, -25.85564, -60.94577, 4.29961,
        57.11617, 67.96463, 31.41414, -64.75731, 0.00848, 0.02971, -0.03690, -0.00010, -0.03568, 0.06325, 0.11311, 0.02431, -0.00383, 0.00421, -0.00140, 0.00680,
        0.00069, -0.21036, 0.00386, 0.04210, -0.01324, 0.16454, -0.01398, -0.00109, 0.02548, -0.03842, -0.06504, -0.02204, 0.01359, 0.00232, 0.07634, -1.64648,
        -1.73103, 0.89176, 0.81398, 0.65209, 0.00021, -0.08441, -0.00012, 0.01262, -0.00666, -0.00050, -0.00130, 0.01596, -0.00485, -0.00213, 0.00009, -0.03941,
        -0.02266, -0.04421, -0.01341, 0.01083, -0.00011, 0.00004, 0.00003, -0.02017, 0.00003, -0.01096, 0.00002, -0.00623,
    ]

    // For each term: the number of planets, then pairs of harmonic and planet, then the polynomial degree. A term with no planets is a polynomial. The list ends with -1.
    private static let earthArguments: [Int8] = [
        0, 3, 3, 4, 3, -8, 4, 3, 5, 2, 2, 2, 5, -5, 6, 1, 3, 2, 2, 1, 3, -8, 4, 0, 3, 3, 2, -7, 3, 4, 4, 1, 3, 7, 3, -13, 4, -1, 5, 0, 2, 8, 2, -13, 3, 3, 3, 1,
        2, -8, 3, 12, 4, 0, 1, 1, 8, 0, 1, 1, 7, 0, 2, 1, 5, -2, 6, 0, 3, 3, 3, -6, 4, 2, 5, 1, 2, 8, 3, -15, 4, 3, 2, 2, 5, -4, 6, 0, 1, 1, 6, 1, 2, 9, 3, -17,
        4, 2, 3, 3, 2, -5, 3, 1, 5, 0, 3, 2, 3, -4, 4, 2, 5, 0, 3, 3, 2, -5, 3, 2, 5, 0, 2, 1, 5, -1, 6, 0, 2, 1, 3, -2, 4, 2, 2, 2, 5, -3, 6, 0, 1, 2, 6, 1,
        2, 3, 5, -5, 6, 1, 1, 1, 5, 3, 2, 1, 5, -5, 6, 0, 2, 7, 3, -13, 4, 2, 2, 2, 5, -2, 6, 0, 2, 3, 2, -5, 3, 2, 2, 2, 3, -4, 4, 2, 2, 5, 2, -8, 3, 1, 2, 6,
        3, -11, 4, 1, 2, 1, 1, -4, 3, 0, 1, 2, 5, 1, 2, 3, 3, -6, 4, 1, 2, 5, 3, -9, 4, 1, 2, 2, 2, -3, 3, 2, 2, 4, 3, -8, 4, 1, 2, 4, 3, -7, 4, 1, 2, 3, 3, -5,
        4, 1, 2, 1, 2, -2, 3, 1, 2, 2, 3, -3, 4, 1, 2, 1, 3, -1, 4, 0, 2, 4, 2, -7, 3, 0, 2, 4, 2, -6, 3, 1, 1, 1, 4, 1, 2, 1, 3, -3, 4, 0, 2, 7, 3, -12, 4, 0,
        2, 1, 2, -1, 3, 0, 2, 1, 3, -4, 5, 0, 2, 6, 3, -10, 4, 1, 2, 5, 3, -8, 4, 1, 2, 1, 3, -3, 5, 1, 2, 2, 2, -4, 3, 1, 2, 6, 2, -9, 3, 0, 2, 4, 3, -6, 4, 1,
        3, 1, 3, -3, 5, 2, 6, 0, 2, 1, 3, -5, 6, 1, 2, 1, 3, -2, 5, 2, 3, 1, 3, -4, 5, 5, 6, 0, 2, 3, 3, -4, 4, 1, 2, 3, 2, -4, 3, 2, 2, 1, 3, -3, 6, 1, 3, 1,
        3, 1, 5, -5, 6, 1, 2, 1, 3, -1, 5, 1, 3, 1, 3, -3, 5, 5, 6, 1, 2, 1, 3, -2, 6, 1, 2, 2, 3, -2, 4, 0, 2, 1, 3, -1, 6, 0, 2, 1, 3, -2, 7, 0, 2, 1, 3, -1,
        7, 0, 2, 8, 2, -14, 3, 0, 3, 1, 3, 2, 5, -5, 6, 1, 3, 5, 3, -8, 4, 3, 5, 1, 1, 1, 3, 4, 3, 3, 3, -8, 4, 3, 5, 2, 2, 8, 2, -12, 3, 0, 3, 1, 3, 1, 5, -2,
        6, 0, 2, 9, 3, -15, 4, 1, 2, 1, 3, 1, 6, 0, 1, 2, 4, 0, 2, 1, 3, 1, 5, 1, 2, 8, 3, -13, 4, 1, 2, 3, 2, -6, 3, 0, 2, 1, 3, -4, 4, 0, 2, 5, 2, -7, 3, 0,
        2, 7, 3, -11, 4, 1, 2, 1, 1, -3, 3, 0, 2, 6, 3, -9, 4, 1, 2, 2, 2, -2, 3, 0, 2, 5, 3, -7, 4, 2, 2, 4, 3, -5, 4, 2, 2, 1, 2, -3, 3, 0, 2, 3, 3, -3, 4, 0,
        2, 4, 2, -5, 3, 1, 2, 2, 3, -5, 5, 0, 1, 1, 2, 1, 2, 2, 3, -4, 5, 1, 3, 2, 3, -4, 5, 2, 6, 0, 2, 6, 3, -8, 4, 1, 2, 2, 3, -3, 5, 1, 2, 6, 2, -8, 3, 0,
        2, 5, 3, -6, 4, 0, 2, 2, 3, -5, 6, 1, 2, 2, 3, -2, 5, 1, 3, 2, 3, -4, 5, 5, 6, 1, 2, 4, 3, -4, 4, 0, 2, 3, 2, -3, 3, 0, 2, 2, 3, -3, 6, 0, 2, 2, 3, -1,
        5, 1, 2, 2, 3, -2, 6, 0, 2, 3, 3, -2, 4, 0, 2, 2, 3, -1, 6, 0, 1, 2, 3, 4, 2, 5, 2, -6, 3, 1, 2, 2, 2, -1, 3, 1, 2, 6, 3, -7, 4, 0, 2, 5, 3, -5, 4, 0,
        2, 4, 2, -4, 3, 0, 2, 3, 3, -4, 5, 0, 2, 3, 3, -3, 5, 0, 2, 6, 2, -7, 3, 0, 2, 3, 3, -2, 5, 1, 2, 3, 2, -2, 3, 0, 1, 3, 3, 2, 2, 5, 2, -5, 3, 0, 2, 1,
        1, -1, 3, 0, 2, 7, 2, -8, 3, 0, 2, 4, 3, -4, 5, 0, 2, 4, 3, -3, 5, 0, 2, 6, 2, -6, 3, 0, 1, 4, 3, 1, 2, 7, 2, -7, 3, 1, 2, 8, 2, -8, 3, 0, 2, 9, 2, -9,
        3, 0, -1,
    ]

    private static func arcsecondsInCircle(_ value: Double) -> Double {
        value - 1.296e6 * (value / 1.296e6).rounded(.down)
    }

    // The sines and cosines of the first multiples of an angle, from one sine and one cosine with the angle addition formulas.
    private static func fillMultiples<let size: Int>(of angle: Double, count: Int, from first: Int, _ sines: inout InlineArray<size, Double>, _ cosines: inout InlineArray<size, Double>) {
        let sine = sin(angle), cosine = cos(angle)
        sines[first] = sine
        cosines[first] = cosine
        var multipleSine = 2.0 * sine * cosine
        var multipleCosine = cosine * cosine - sine * sine
        sines[first + 1] = multipleSine
        cosines[first + 1] = multipleCosine
        for multiple in stride(from: 2, to: count, by: 1) {
            let nextSine = sine * multipleCosine + cosine * multipleSine
            multipleCosine = cosine * multipleCosine - sine * multipleSine
            multipleSine = nextSine
            sines[first + multiple] = multipleSine
            cosines[first + multiple] = multipleCosine
        }
    }

    // The longitude of the Earth-Moon barycenter in arcseconds, referred to the equinox of J2000.
    private static func barycenterLongitude(julianDayTT: Double) -> Double {
        let millennia = (julianDayTT - julianDayJ2000) / 3652500.0
        var sines = InlineArray<153, Double>(repeating: 0)
        var cosines = InlineArray<153, Double>(repeating: 0)
        for planet in 0..<9 where maximumHarmonics[planet] > 0 {
            let angle = (arcsecondsInCircle(planetFrequencies[planet] * millennia) + planetPhases[planet]) * radiansPerArcsecond
            fillMultiples(of: angle, count: maximumHarmonics[planet], from: planet * harmonicStride, &sines, &cosines)
        }

        var argumentIndex = 0
        var termIndex = 0
        var longitude = 0.0
        while true {
            let planetCount = Int(earthArguments[argumentIndex])
            argumentIndex += 1
            if planetCount < 0 { break }
            if planetCount == 0 {
                let degree = Int(earthArguments[argumentIndex])
                argumentIndex += 1
                var polynomial = earthTerms[termIndex]
                termIndex += 1
                for _ in 0..<degree {
                    polynomial = polynomial * millennia + earthTerms[termIndex]
                    termIndex += 1
                }
                longitude += arcsecondsInCircle(polynomial)
                continue
            }
            var argumentCosine = 1.0, argumentSine = 0.0
            for _ in 0..<planetCount {
                let harmonic = Int(earthArguments[argumentIndex])
                let planet = Int(earthArguments[argumentIndex + 1]) - 1
                argumentIndex += 2
                let index = planet * harmonicStride + abs(harmonic) - 1
                let sine = harmonic < 0 ? -sines[index] : sines[index]
                let cosine = cosines[index]
                let nextSine = sine * argumentCosine + cosine * argumentSine
                argumentCosine = cosine * argumentCosine - sine * argumentSine
                argumentSine = nextSine
            }
            let degree = Int(earthArguments[argumentIndex])
            argumentIndex += 1
            var cosineAmplitude = earthTerms[termIndex]
            var sineAmplitude = earthTerms[termIndex + 1]
            termIndex += 2
            for _ in 0..<degree {
                cosineAmplitude = cosineAmplitude * millennia + earthTerms[termIndex]
                sineAmplitude = sineAmplitude * millennia + earthTerms[termIndex + 1]
                termIndex += 2
            }
            longitude += cosineAmplitude * argumentCosine + sineAmplitude * argumentSine
        }
        return longitude
    }

    // The correction in radians from the longitude of the Earth-Moon barycenter to the longitude of the Earth, from a short lunar theory.
    private static func earthCorrection(julianDayTT: Double, barycenterLongitude: Double) -> Double {
        let centuries = (julianDayTT - 2415020.0) / 36525.0
        let moonAnomaly = normalizedDegrees(((1.44e-5 * centuries + 0.009192) * centuries + 477198.8491) * centuries + 296.104608) * radiansPerDegree
        let sineAnomaly = sin(moonAnomaly), cosineAnomaly = cos(moonAnomaly)
        let sineDoubleAnomaly = 2.0 * sineAnomaly * cosineAnomaly
        let doubleElongation = 2.0 * radiansPerDegree * normalizedDegrees(((1.9e-6 * centuries - 0.001436) * centuries + 445267.1142) * centuries + 350.737486)
        let sineDoubleElongation = sin(doubleElongation), cosineDoubleElongation = cos(doubleElongation)
        let latitudeArgument = normalizedDegrees(((-3.0e-7 * centuries - 0.003211) * centuries + 483202.0251) * centuries + 11.250889) * radiansPerDegree
        let sineArgument = sin(latitudeArgument), cosineArgument = cos(latitudeArgument)
        let evection = sineDoubleElongation * cosineAnomaly - cosineDoubleElongation * sineAnomaly
        let sunAnomaly = normalizedDegrees(((-3.3e-6 * centuries - 1.50e-4) * centuries + 35999.0498) * centuries + 358.475833)

        var moonLongitude = ((1.9e-6 * centuries - 0.001133) * centuries + 481267.8831) * centuries + 270.434164
        moonLongitude += 6.288750 * sineAnomaly
            + 1.274018 * evection
            + 0.658309 * sineDoubleElongation
            + 0.213616 * sineDoubleAnomaly
            - 0.185596 * sin(radiansPerDegree * sunAnomaly)
            - 0.114336 * (2.0 * sineArgument * cosineArgument)

        let sumTerm = sineAnomaly * cosineArgument
        let differenceTerm = cosineAnomaly * sineArgument
        var moonLatitude = 5.128189 * sineArgument
            + 0.280606 * (sumTerm + differenceTerm)
            + 0.277693 * (sumTerm - differenceTerm)
            + 0.173238 * (sineDoubleElongation * cosineArgument - cosineDoubleElongation * sineArgument)
        moonLatitude *= radiansPerDegree

        let cosineCombination = cosineDoubleElongation * cosineAnomaly + sineDoubleElongation * sineAnomaly
        var parallax = 0.950724
            + 0.051818 * cosineAnomaly
            + 0.009531 * cosineCombination
            + 0.007843 * cosineDoubleElongation
            + 0.002824 * (cosineAnomaly * cosineAnomaly - sineAnomaly * sineAnomaly)
        parallax *= radiansPerDegree
        let moonDistance = 4.263523e-5 / sin(parallax)
        let moonLongitudeRadians = normalizedDegrees(moonLongitude) * radiansPerDegree
        return -moonDistance * cos(moonLatitude) * sin(moonLongitudeRadians - barycenterLongitude) / (1.0 / 0.0123000383 + 1.0)
    }

    private static let nutationArguments: [(elongation: Double, sunAnomaly: Double, moonAnomaly: Double, latitudeArgument: Double, node: Double)] = [
        (0, 0, 0, 0, 1), (-2, 0, 0, 2, 2), (0, 0, 0, 2, 2), (0, 0, 0, 0, 2), (0, 1, 0, 0, 0), (0, 0, 1, 0, 0), (-2, 1, 0, 2, 2),
        (0, 0, 0, 2, 1), (0, 0, 1, 2, 2), (-2, -1, 0, 2, 2), (-2, 0, 1, 0, 0), (-2, 0, 0, 2, 1), (0, 0, -1, 2, 2),
    ]
    private static let nutationLongitudeTerms: [(constant: Double, perCentury: Double)] = [
        (-171996, -174.2), (-13187, -1.6), (-2274, -0.2), (2062, 0.2), (1426, -3.4), (712, 0.1), (-517, 1.2), (-386, -0.4), (-301, 0.0), (217, -0.5), (-158, 0.0), (129, 0.1), (123, 0.0),
    ]
    private static let nutationObliquityTerms: [(constant: Double, perCentury: Double)] = [
        (92025, 8.9), (5736, -3.1), (977, -0.5), (-895, 0.5), (54, -0.1), (-7, 0.0), (224, -0.6), (200, 0.0), (129, -0.1), (-95, 0.3), (0, 0.0), (-70, 0.0), (-53, 0.0),
    ]

    // The nutation in longitude and in obliquity, in degrees, from the 13 largest terms of the IAU 1980 series.
    private static func nutation(julianDayTT: Double) -> (longitude: Double, obliquity: Double) {
        let centuries = (julianDayTT - julianDayJ2000) / 36525.0
        let centuriesSquared = centuries * centuries
        let centuriesCubed = centuriesSquared * centuries
        let elongation = (297.85036 + 445267.111480 * centuries - 0.0019142 * centuriesSquared + centuriesCubed / 189474.0) * radiansPerDegree
        let sunAnomaly = (357.52772 + 35999.050340 * centuries - 0.0001603 * centuriesSquared - centuriesCubed / 300000.0) * radiansPerDegree
        let moonAnomaly = (134.96298 + 477198.867398 * centuries + 0.0086972 * centuriesSquared + centuriesCubed / 56250.0) * radiansPerDegree
        let latitudeArgument = (93.27191 + 483202.017538 * centuries - 0.0036825 * centuriesSquared + centuriesCubed / 327270.0) * radiansPerDegree
        let node = (125.04452 - 1934.136261 * centuries + 0.0020708 * centuriesSquared + centuriesCubed / 450000.0) * radiansPerDegree
        var longitude = 0.0, obliquity = 0.0
        for index in 0..<13 {
            let multiples = nutationArguments[index]
            let angle = multiples.elongation * elongation + multiples.sunAnomaly * sunAnomaly + multiples.moonAnomaly * moonAnomaly + multiples.latitudeArgument * latitudeArgument + multiples.node * node
            longitude += (nutationLongitudeTerms[index].constant + nutationLongitudeTerms[index].perCentury * centuries) * sin(angle)
            obliquity += (nutationObliquityTerms[index].constant + nutationObliquityTerms[index].perCentury * centuries) * cos(angle)
        }
        return (longitude * 0.0001 / 3600.0, obliquity * 0.0001 / 3600.0)
    }

    // The mean obliquity of the ecliptic in degrees, after Laskar.
    static func meanObliquity(julianDayTT: Double) -> Double {
        let units = (julianDayTT - julianDayJ2000) / 36525.0 / 100.0
        return 23.0 + 26.0 / 60.0 + 21.448 / 3600.0
            + (-4680.93 * units - 1.55 * units * units + 1999.25 * units * units * units - 51.38 * units * units * units * units - 249.67 * units * units * units * units * units
            - 39.05 * units * units * units * units * units * units + 7.12 * units * units * units * units * units * units * units + 27.87 * units * units * units * units * units * units * units * units
            + 5.79 * units * units * units * units * units * units * units * units * units + 2.45 * units * units * units * units * units * units * units * units * units * units) / 3600.0
    }

    struct SolarPosition {
        // Apparent tropical longitude in degrees, from 0 up to 360.
        var longitude: Double
        var declination: Double
        var rightAscension: Double
        var nutationInLongitude: Double
        var meanObliquity: Double
    }

    // The apparent geocentric position of the sun at a Julian day in Universal Time.
    static func solarPosition(julianDay: Double) -> SolarPosition {
        let julianDayTT = julianDay + _CalendarAstronomy.ephemerisCorrection(julianDay - 1721424.5)
        let centuries = (julianDayTT - julianDayJ2000) / 36525.0
        let barycenterAtJ2000 = barycenterLongitude(julianDayTT: julianDayTT) * radiansPerArcsecond
        let precession = (5029.0966 + 1.11113 * centuries - 0.000006 * centuries * centuries) * centuries
        let barycenterOfDate = barycenterAtJ2000 + precession * radiansPerArcsecond
        let earthLongitude = barycenterOfDate + earthCorrection(julianDayTT: julianDayTT, barycenterLongitude: barycenterOfDate)
        let nutation = nutation(julianDayTT: julianDayTT)
        // The sun is opposite the Earth. The last term is the annual aberration.
        let apparentRadians = earthLongitude + Double.pi + nutation.longitude * radiansPerDegree - 20.496 * radiansPerArcsecond
        let longitude = normalizedDegrees(apparentRadians * degreesPerRadian)
        let meanObliquity = meanObliquity(julianDayTT: julianDayTT)
        let obliquity = (meanObliquity + nutation.obliquity) * radiansPerDegree
        let longitudeRadians = longitude * radiansPerDegree
        let declination = asin(sin(obliquity) * sin(longitudeRadians)) * degreesPerRadian
        let rightAscension = normalizedDegrees(atan2(cos(obliquity) * sin(longitudeRadians), cos(longitudeRadians)) * degreesPerRadian)
        return SolarPosition(longitude: longitude, declination: declination, rightAscension: rightAscension, nutationInLongitude: nutation.longitude, meanObliquity: meanObliquity)
    }

    // MARK: Ayanamsa

    // The Lahiri ayanamsa: the angle from the March equinox to the start of the sidereal zodiac, 23.245524743 degrees at the epoch of 1956 September 22.
    private static let lahiriEpoch = 2435553.5
    private static let lahiriAtEpoch = 23.245524743

    // Moves an equatorial vector between the equinox of J2000 and the equinox of a Julian day, with the IAU 1976 precession. Forward goes from J2000 to the day.
    private static func precessed(_ vector: (Double, Double, Double), julianDay: Double, forward: Bool) -> (Double, Double, Double) {
        let centuries = (julianDay - julianDayJ2000) / 36525.0
        let zeta = ((0.017998 * centuries + 0.30188) * centuries + 2306.2181) * centuries * radiansPerDegree / 3600.0
        let zed = ((0.018203 * centuries + 1.09468) * centuries + 2306.2181) * centuries * radiansPerDegree / 3600.0
        let theta = ((-0.041833 * centuries - 0.42665) * centuries + 2004.3109) * centuries * radiansPerDegree / 3600.0
        let cosineTheta = cos(theta), sineTheta = sin(theta)
        let cosineZeta = cos(zeta), sineZeta = sin(zeta)
        let cosineZed = cos(zed), sineZed = sin(zed)
        let cosineProduct = cosineZeta * cosineTheta
        let sineProduct = sineZeta * cosineTheta
        let (vectorX, vectorY, vectorZ) = vector
        if forward {
            return ((cosineProduct * cosineZed - sineZeta * sineZed) * vectorX + (cosineProduct * sineZed + sineZeta * cosineZed) * vectorY + cosineZeta * sineTheta * vectorZ,
                    -(sineProduct * cosineZed + cosineZeta * sineZed) * vectorX - (sineProduct * sineZed - cosineZeta * cosineZed) * vectorY - sineZeta * sineTheta * vectorZ,
                    -sineTheta * cosineZed * vectorX - sineTheta * sineZed * vectorY + cosineTheta * vectorZ)
        }
        return ((cosineProduct * cosineZed - sineZeta * sineZed) * vectorX - (sineProduct * cosineZed + cosineZeta * sineZed) * vectorY - sineTheta * cosineZed * vectorZ,
                (cosineProduct * sineZed + sineZeta * cosineZed) * vectorX - (sineProduct * sineZed - cosineZeta * cosineZed) * vectorY - sineTheta * sineZed * vectorZ,
                cosineZeta * sineTheta * vectorX - sineZeta * sineTheta * vectorY + cosineTheta * vectorZ)
    }

    // The mean Lahiri ayanamsa in degrees.
    static func ayanamsa(julianDay: Double) -> Double {
        let julianDayTT = julianDay + _CalendarAstronomy.ephemerisCorrection(julianDay - 1721424.5)
        let atJ2000 = precessed((1.0, 0.0, 0.0), julianDay: julianDayTT, forward: true)
        let (vectorX, vectorY, vectorZ) = precessed(atJ2000, julianDay: lahiriEpoch, forward: false)
        let obliquity = meanObliquity(julianDayTT: lahiriEpoch) * radiansPerDegree
        let eclipticY = cos(obliquity) * vectorY + sin(obliquity) * vectorZ
        let longitude = atan2(eclipticY, vectorX) * degreesPerRadian
        return normalizedDegrees(-longitude + lahiriAtEpoch)
    }

    // The sidereal longitude of the sun in degrees, from 0 up to 360: the apparent tropical longitude minus the Lahiri ayanamsa.
    static func siderealSolarLongitude(julianDay: Double) -> Double {
        meanAngle(julianDay, degreesPerDay: 360.0 / siderealYear, series: siderealSolarLongitude) ?? normalizedDegrees(solarPosition(julianDay: julianDay).longitude - ayanamsa(julianDay: julianDay))
    }

    // MARK: The moon

    // A term of the moon's longitude: four multiples and the amplitude. The multiples are of the mean elongation, the mean anomaly of the sun, the mean anomaly of the moon and the argument of latitude.
    private typealias MoonTerm = (elongation: Int8, sunAnomaly: Int8, moonAnomaly: Int8, latitudeArgument: Int8, amplitude: Int32)

    // The periodic terms of the longitude, in units of 0.0001 arcseconds.
    private static let moonTerms: InlineArray<118, MoonTerm> = [
        (0, 0, 1, 0, 226395858), (2, 0, -1, 0, 45864383), (2, 0, 0, 0, 23699139), (0, 0, 2, 0, 7690257), (0, 1, 0, 0, -6664171), (0, 0, 0, 2, -4115957), (2, 0, -2, 0, 2116556), (2, -1, -1, 0, 2054358), (2, 0, 1, 0, 1919562), (2, -1, 0, 0, 1647285),
        (0, 1, -1, 0, -1473213), (1, 0, 0, 0, -1249881), (0, 1, 1, 0, -1093803), (2, 0, 0, -2, 551771), (0, 0, 1, 2, -450996), (0, 0, 1, -2, 395333), (4, 0, -1, 0, 384298), (0, 0, 3, 0, 361238), (4, 0, -2, 0, 307726), (2, 1, -1, 0, -283971),
        (2, 1, 0, 0, -243582), (1, 0, -1, 0, -185847), (1, 1, 0, 0, 179545), (2, -1, 1, 0, 145303), (2, 0, 2, 0, 143797), (4, 0, 0, 0, 138991), (2, 0, -3, 0, 131941), (0, 1, -2, 0, -96791), (2, 0, -1, 2, -93659), (2, -1, -2, 0, 86055),
        (1, 0, 1, 0, -84531), (2, -2, 0, 0, 80502), (0, 1, 2, 0, -76302), (0, 2, 0, 0, -74475), (2, -2, -1, 0, 73712), (2, 0, 1, -2, -63832), (2, 0, 0, 2, -57416), (4, -1, -1, 0, 43740), (0, 0, 2, 2, -39976), (3, 0, -1, 0, -32097),
        (2, 1, 1, 0, -29145), (4, -1, -2, 0, 27319), (0, 2, -1, 0, -25679), (2, 2, -1, 0, -25212), (2, 1, -2, 0, 24889), (2, -1, 0, -2, 21461), (4, 0, 1, 0, 19777), (0, 0, 4, 0, 19337), (4, -1, 0, 0, 18708), (1, 0, -2, 0, -17530),
        (2, 1, 0, -2, -14372), (0, 0, 2, -2, -13726), (1, 1, 1, 0, 12618), (3, 0, -2, 0, -12241), (4, 0, -3, 0, 11868), (2, -1, 2, 0, 11770), (0, 2, 1, 0, -11617), (1, 1, -1, 0, 10777), (2, 0, 3, 0, 10595), (2, 0, 1, 2, -9902),
        (2, 0, -4, 0, 9483), (2, -2, 1, 0, 7517), (0, 1, -3, 0, -6694), (4, 1, -1, 0, -6352), (1, 0, 2, 0, -5840), (1, 0, 0, -2, -5833), (6, 0, -2, 0, 5716), (2, 0, -2, -2, -5606), (1, -1, 0, 0, -5569), (0, 1, 3, 0, -5459),
        (2, 0, -2, 2, -5357), (2, 0, -1, -2, 1790), (3, 0, 0, 0, 4042), (2, -1, -3, 0, 4784), (2, -1, 3, 0, 932), (2, 0, 2, -2, -4538), (2, -1, -1, 2, -4262), (0, 0, 0, 4, 4203), (0, 1, 0, 2, 4134), (6, 0, -1, 0, 3945),
        (2, -1, 0, 2, -3821), (2, -1, 1, -2, -3745), (4, 1, -2, 0, -3576), (1, 1, -2, 0, 3497), (2, -3, 0, 0, 3398), (0, 0, 3, 2, -3286), (4, -2, -1, 0, -3087), (0, 1, -1, -2, 3015), (4, 0, -1, -2, 3009), (2, -2, -2, 0, 2942),
        (6, 0, -3, 0, 2925), (2, 1, 2, 0, -2902), (4, 1, 0, 0, -2891), (4, -1, 1, 0, 2825), (3, 1, -1, 0, 2737), (0, 1, 1, 2, 2634), (1, 0, 0, 2, 2543), (3, 0, 0, -2, -2530), (2, 2, -2, 0, -2499), (2, -3, -1, 0, 2469),
        (3, -1, -1, 0, -2314), (4, 0, 2, 0, 2185), (4, 0, -1, 2, -2013), (0, 2, -2, 0, -1931), (2, 2, 0, 0, -1858), (2, 1, -3, 0, 1762), (4, 0, -2, 2, -1698), (4, -2, -2, 0, 1578), (4, -2, 0, 0, 1522), (3, 1, 0, 0, 1499),
        (1, -1, -1, 0, -1364), (1, -3, 0, 0, -1281), (6, 0, 0, 0, 1261), (2, 0, 2, 2, -1239), (1, -1, 1, 0, -1207), (0, 0, 5, 0, 1110), (0, 3, 0, 0, -1013), (4, -1, -3, 0, 998),
    ]

    // The terms that grow in proportion to time, in units of 0.00001 arcseconds for each century.
    private static let moonLinearTerms: InlineArray<38, MoonTerm> = [
        (0, 1, 0, 0, 167680), (2, -1, -1, 0, -51642), (2, -1, 0, 0, -41383), (0, 1, -1, 0, 37115), (0, 1, 1, 0, 27560), (2, 1, -1, 0, 7118), (2, 1, 0, 0, 6128), (1, 1, 0, 0, -4516), (2, -2, 0, 0, -4048), (0, 2, 0, 0, 3747),
        (2, -2, -1, 0, -3707), (2, -1, 1, 0, -3649), (0, 1, -2, 0, 2438), (2, -1, -2, 0, -2165), (0, 1, 2, 0, 1923), (0, 2, -1, 0, 1292), (2, 2, -1, 0, 1271), (4, -1, -1, 0, -1098), (2, 0, 0, 0, 1073), (2, 0, -1, 0, 839),
        (2, 1, 1, 0, 734), (4, -1, -2, 0, -688), (2, 1, -2, 0, -630), (0, 2, 1, 0, 587), (2, -1, 0, -2, -540), (4, -1, 0, 0, -468), (2, -2, 1, 0, -378), (2, 1, 0, -2, 364), (1, 1, 1, 0, -317), (2, -1, 2, 0, -295),
        (1, 1, -1, 0, -270), (2, -3, 0, 0, -256), (2, -3, -1, 0, -187), (0, 1, -3, 0, 169), (4, 1, -1, 0, 158), (4, -2, -1, 0, -155), (0, 0, 1, 0, 155), (2, -2, -2, 0, -148),
    ]

    // The terms that grow with the square of time, in units of 0.00001 arcseconds for each century squared.
    private static let moonQuadraticTerms: InlineArray<25, MoonTerm> = [
        (0, 1, 0, 0, 487), (2, -1, -1, 0, -150), (2, -1, 0, 0, -120), (0, 1, -1, 0, 108), (0, 1, 1, 0, 80), (2, 1, -1, 0, 21), (2, 1, 0, 0, 20), (1, 1, 0, 0, -13), (2, -2, 0, 0, -12), (2, -1, 1, 0, -11),
        (2, -2, -1, 0, -11), (0, 2, 0, 0, 11), (2, -1, -2, 0, -6), (0, 1, -2, 0, 7), (0, 1, 2, 0, 6), (2, 2, -1, 0, 5), (0, 2, -1, 0, 5), (4, -1, -1, 0, -3), (2, 0, 0, 0, 3), (4, -1, -2, 0, -2),
        (2, 1, -2, 0, -2), (2, -1, 0, -2, -2), (2, 1, 1, 0, 2), (2, 0, -1, 0, 2), (0, 2, 1, 0, 2),
    ]

    // Moshier's corrections from his fit to the DE404 ephemeris, in arcseconds. Three polynomial coefficients for each of four mean elements come first, then the amplitudes of planetary terms.
    private static let moonFit: InlineArray<25, Double> = [
        -1.312045233711e+01, -1.138215912580e-03, -9.646018347184e-06,
        3.146734198839e+01, 4.768357585780e-02, -3.421689790404e-04,
        -6.847070905410e+00, -5.834100476561e-03, -2.905334122698e-04,
        -5.663161722088e+00, 5.722859298199e-03, -8.466472828815e-05,
        -8.429817796435e+01, -2.072552484689e+02, 7.876842214863e+00, 1.836463749022e+00,
        -1.557471855361e+01, -2.006969124724e+01, 2.152670284757e+01, -6.179946916139e+00,
        -9.070028191196e-01, -1.270848233038e+01, -2.145589319058e+00, 1.381936399935e+01,
        -1.999840061168e+00,
    ]

    // The mean elements of the moon and the mean longitudes of the planets, in arcseconds.
    private struct MoonElements {
        var elongation = 0.0, sunAnomaly = 0.0, moonAnomaly = 0.0, latitudeArgument = 0.0, meanLongitude = 0.0
        var venus = 0.0, earth = 0.0, mars = 0.0, jupiter = 0.0, saturn = 0.0

        init(centuries: Double) {
            let squared = centuries * centuries
            let fraction = centuries.truncatingRemainder(dividingBy: 1.0)
            sunAnomaly = arcsecondsInCircle(129600000.0 * fraction - 3418.961646 * centuries + 1287104.76154)
            sunAnomaly += ((((((((1.62e-20 * centuries - 1.0390e-17) * centuries - 3.83508e-15) * centuries + 4.237343e-13) * centuries + 8.8555011e-11) * centuries - 4.77258489e-8) * centuries - 1.1297037031e-5) * centuries + 1.4732069041e-4) * centuries - 0.552891801772) * squared
            latitudeArgument = arcsecondsInCircle(1739232000.0 * fraction + 295263.0983 * centuries - 2.079419901760e-01 * centuries + 335779.55755)
            moonAnomaly = arcsecondsInCircle(1717200000.0 * fraction + 715923.4728 * centuries - 2.035946368532e-01 * centuries + 485868.28096)
            elongation = arcsecondsInCircle(1601856000.0 * fraction + 1105601.4603 * centuries + 3.962893294503e-01 * centuries + 1072260.73512)
            meanLongitude = arcsecondsInCircle(1731456000.0 * fraction + 1108372.83264 * centuries - 6.784914260953e-01 * centuries + 785939.95571)
            latitudeArgument += ((moonFit[2] * centuries + moonFit[1]) * centuries + moonFit[0]) * squared
            moonAnomaly += ((moonFit[5] * centuries + moonFit[4]) * centuries + moonFit[3]) * squared
            elongation += ((moonFit[8] * centuries + moonFit[7]) * centuries + moonFit[6]) * squared
            meanLongitude += ((moonFit[11] * centuries + moonFit[10]) * centuries + moonFit[9]) * squared

            venus = arcsecondsInCircle(210664136.4335482 * centuries + 655127.283046)
            venus += ((((((((-9.36e-023 * centuries - 1.95e-20) * centuries + 6.097e-18) * centuries + 4.43201e-15) * centuries + 2.509418e-13) * centuries - 3.0622898e-10) * centuries - 2.26602516e-9) * centuries - 1.4244812531e-5) * centuries + 0.005871373088) * squared
            earth = arcsecondsInCircle(129597742.26669231 * centuries + 361679.214649)
            earth += ((((((((-1.16e-22 * centuries + 2.976e-19) * centuries + 2.8460e-17) * centuries - 1.08402e-14) * centuries - 1.226182e-12) * centuries + 1.7228268e-10) * centuries + 1.515912254e-7) * centuries + 8.863982531e-6) * centuries - 2.0199859001e-2) * squared
            mars = arcsecondsInCircle(68905077.59284 * centuries + 1279559.78866)
            mars += (-1.043e-5 * centuries + 9.38012e-3) * squared
            jupiter = arcsecondsInCircle(10925660.428608 * centuries + 123665.342120)
            jupiter += (1.543273e-5 * centuries - 3.06037836351e-1) * squared
            saturn = arcsecondsInCircle(4399609.65932 * centuries + 180278.89694)
            saturn += ((4.475946e-8 * centuries - 6.874806E-5) * centuries + 7.56161437443E-1) * squared
        }
    }

    // The sines and cosines of the first multiples of the four mean elements, from one sine and one cosine each with the angle addition formulas.
    private struct MoonHarmonics {
        var sines = InlineArray<24, Double>(repeating: 0.0)
        var cosines = InlineArray<24, Double>(repeating: 0.0)

        init(_ elements: MoonElements) {
            fillMultiples(of: radiansPerArcsecond * elements.elongation, count: 6, from: 0, &sines, &cosines)
            fillMultiples(of: radiansPerArcsecond * elements.sunAnomaly, count: 4, from: 6, &sines, &cosines)
            fillMultiples(of: radiansPerArcsecond * elements.moonAnomaly, count: 4, from: 12, &sines, &cosines)
            fillMultiples(of: radiansPerArcsecond * elements.latitudeArgument, count: 4, from: 18, &sines, &cosines)
        }

        // The sum of the amplitudes times the sine of each term's angle.
        func sum<let count: Int>(_ terms: InlineArray<count, MoonTerm>) -> Double {
            var sum = 0.0
            for index in terms.indices {
                let term = terms[index]
                var sine = 0.0, cosine = 1.0
                func combine(_ element: Int, _ multiple: Int8) {
                    guard multiple != 0 else { return }
                    let slot = element * 6 + Int(multiple.magnitude) - 1
                    let elementSine = multiple < 0 ? -sines[slot] : sines[slot], elementCosine = cosines[slot]
                    let nextSine = elementSine * cosine + elementCosine * sine
                    cosine = elementCosine * cosine - elementSine * sine
                    sine = nextSine
                }
                combine(0, term.elongation)
                combine(1, term.sunAnomaly)
                combine(2, term.moonAnomaly)
                combine(3, term.latitudeArgument)
                sum += Double(term.amplitude) * sine
            }
            return sum
        }
    }

    // The longitude of the moon in arcseconds, referred to the mean equinox of the date. It is the mean longitude plus the periodic terms and the planetary terms.
    private static func moonLongitude(_ elements: MoonElements, centuries: Double) -> Double {
        let harmonics = MoonHarmonics(elements)
        let quadraticSum = harmonics.sum(moonQuadraticTerms)
        let venusAndEarth = 18.0 * elements.venus - 16.0 * elements.earth
        let marsAndJupiter = 4.0 * elements.earth - 8.0 * elements.mars + 3.0 * elements.jupiter
        var constant = 0.0, linear = 0.0, quadratic = 0.0
        // Adds a planetary term. The cosine and sine amplitudes are for the constant part, the part that grows with time, and the part that grows with its square.
        func add(_ arcseconds: Double, _ constantTerms: (Double, Double), _ linearTerms: (Double, Double) = (0.0, 0.0), _ quadraticTerms: (Double, Double) = (0.0, 0.0)) {
            let cosine = cos(radiansPerArcsecond * arcseconds), sine = sin(radiansPerArcsecond * arcseconds)
            constant += constantTerms.0 * cosine + constantTerms.1 * sine
            linear += linearTerms.0 * cosine + linearTerms.1 * sine
            quadratic += quadraticTerms.0 * cosine + quadraticTerms.1 * sine
        }
        // Adds a term with one sine and a phase.
        func addSine(_ amplitude: Double, _ arcseconds: Double) {
            constant += amplitude * sin(radiansPerArcsecond * arcseconds)
        }
        add(venusAndEarth - elements.moonAnomaly, (6.367278, 12.747036), (23123.70, -10570.02), (moonFit[12], moonFit[13]))
        add(10.0 * elements.venus - 3.0 * elements.earth - elements.moonAnomaly, (-0.253102, 0.503359), (1258.46, 707.29), (moonFit[14], moonFit[15]))
        add(8.0 * elements.venus - 13.0 * elements.earth, (-0.187231, -0.127481), (-319.87, -18.34), (moonFit[16], moonFit[17]))
        add(marsAndJupiter, (-0.866287, 0.248192), (41.87, 1053.97), (moonFit[18], moonFit[19]))
        add(marsAndJupiter - elements.moonAnomaly, (-0.165009, 0.044176), (4.67, 201.55))
        add(venusAndEarth, (0.330401, 0.661362), (1202.67, -555.59), (moonFit[20], moonFit[21]))
        add(venusAndEarth - 2.0 * elements.moonAnomaly, (0.352185, 0.705041), (1283.59, -586.43))
        add(2.0 * elements.jupiter - 5.0 * elements.saturn, (-0.034700, 0.160041), (0.0, 0.0), (moonFit[22], moonFit[23]))
        add(elements.meanLongitude - elements.latitudeArgument, (0.000116, 7.063040), (0.0, 298.8))
        quadratic += quadraticSum
        let linearSum = harmonics.sum(moonLinearTerms)
        add(2.0 * elements.venus - 3.0 * elements.earth, (-0.343550, -0.000276), (105.90, 336.53))
        add(venusAndEarth - 2.0 * elements.elongation, (0.074668, 0.149501), (271.77, -124.20))
        add(venusAndEarth - 2.0 * elements.elongation - elements.moonAnomaly, (0.073444, 0.147094), (265.24, -121.16))
        add(venusAndEarth + 2.0 * elements.elongation - elements.moonAnomaly, (0.072844, 0.145829), (265.18, -121.29))
        add(venusAndEarth + 2.0 * (elements.elongation - elements.moonAnomaly), (0.070201, 0.140542), (255.36, -116.79))
        add(elements.earth + elements.elongation - elements.latitudeArgument, (0.288209, -0.025901), (-63.51, -240.14))
        add(2.0 * elements.earth - 3.0 * elements.jupiter + 2.0 * elements.elongation - elements.moonAnomaly, (0.077865, 0.438460), (210.57, 124.84))
        add(elements.earth - 2.0 * elements.mars, (-0.216579, 0.241702), (197.67, 125.23))
        add(marsAndJupiter + elements.moonAnomaly, (-0.165009, 0.044176), (4.67, 201.55))
        add(marsAndJupiter + 2.0 * elements.elongation - elements.moonAnomaly, (-0.133533, 0.041116), (6.95, 187.07))
        add(marsAndJupiter - 2.0 * elements.elongation + elements.moonAnomaly, (-0.133430, 0.041079), (6.28, 169.08))
        add(3.0 * elements.venus - 4.0 * elements.earth, (-0.175074, 0.003035), (49.17, 150.57))
        linear += 158.4 * sin(radiansPerArcsecond * (2.0 * (elements.earth + elements.elongation - elements.moonAnomaly) - 3.0 * elements.jupiter + 213534.0))
        linear += linearSum
        addSine(1.14307, 2.0 * (elements.earth - elements.jupiter + elements.elongation) - elements.moonAnomaly + 648431.172)
        addSine(0.82155, elements.venus - elements.earth + 648035.568)
        addSine(0.64371, 3.0 * (elements.venus - elements.earth) + 2.0 * elements.elongation - elements.moonAnomaly + 647933.184)
        addSine(0.63880, elements.earth - elements.jupiter + 4424.04)
        addSine(0.49331, elements.meanLongitude + elements.moonAnomaly - elements.latitudeArgument + 4.68)
        addSine(0.4914, elements.meanLongitude - elements.moonAnomaly - elements.latitudeArgument + 4.68)
        addSine(0.36061, elements.meanLongitude + elements.latitudeArgument + 2.52)
        addSine(0.30154, 2.0 * elements.venus - 2.0 * elements.earth + 736.2)
        addSine(0.28282, 2.0 * elements.earth - 3.0 * elements.jupiter + 2.0 * elements.elongation - 2.0 * elements.moonAnomaly + 36138.2)
        addSine(0.24516, 2.0 * elements.earth - 2.0 * elements.jupiter + 2.0 * elements.elongation - 2.0 * elements.moonAnomaly + 311.0)
        addSine(0.21117, elements.earth - elements.jupiter - 2.0 * elements.elongation + elements.moonAnomaly + 6275.88)
        addSine(0.19444, 2.0 * (elements.earth - elements.mars) - 846.36)
        addSine(-0.18457, 2.0 * (elements.earth - elements.jupiter) + 1569.96)
        addSine(0.18256, 2.0 * (elements.earth - elements.jupiter) - elements.moonAnomaly - 55.8)
        addSine(0.16499, elements.earth - elements.jupiter - 2.0 * elements.elongation + 6490.08)
        addSine(0.16427, elements.earth - 2.0 * elements.jupiter - 212378.4)
        addSine(0.16088, 2.0 * (elements.venus - elements.earth - elements.elongation) + elements.moonAnomaly + 1122.48)
        addSine(-0.15350, elements.venus - elements.earth - elements.moonAnomaly + 32.04)
        addSine(0.14346, elements.earth - elements.jupiter - elements.moonAnomaly + 4488.88)
        addSine(0.13594, 2.0 * (elements.venus - elements.earth + elements.elongation) - elements.moonAnomaly - 8.64)
        addSine(0.13432, 2.0 * (elements.venus - elements.earth - elements.elongation) + 1319.76)
        addSine(-0.13122, elements.venus - elements.earth - 2.0 * elements.elongation + elements.moonAnomaly - 56.16)
        addSine(-0.12722, elements.venus - elements.earth + elements.moonAnomaly + 54.36)
        addSine(0.12539, 3.0 * (elements.venus - elements.earth) - elements.moonAnomaly + 433.8)
        addSine(0.10994, elements.earth - elements.jupiter + elements.moonAnomaly + 4002.12)
        addSine(0.10652, 20.0 * elements.venus - 21.0 * elements.earth - 2.0 * elements.elongation + elements.moonAnomaly - 317511.72)
        addSine(0.10490, 26.0 * elements.venus - 29.0 * elements.earth - elements.moonAnomaly + 270002.52)
        addSine(0.10386, 3.0 * elements.venus - 4.0 * elements.earth + elements.elongation - elements.moonAnomaly - 322765.56)
        let periodicSum = harmonics.sum(moonTerms)
        let cubic = moonFit[24] * sin(radiansPerArcsecond * elements.sunAnomaly)
        constant += ((cubic * centuries + quadratic) * centuries + linear) * centuries * 1.0e-5
        return arcsecondsInCircle(elements.meanLongitude + constant + 1.0e-4 * periodicSum)
    }

    // The apparent tropical longitude of the moon in degrees, from 0 up to 360, at a Julian day in Universal Time. Moshier's fit of the moon to the DE404 ephemeris.
    static func lunarLongitude(julianDay: Double) -> Double {
        let julianDayTT = julianDay + _CalendarAstronomy.ephemerisCorrection(julianDay - 1721424.5)
        let centuries = (julianDayTT - julianDayJ2000) / 36525.0
        let elements = MoonElements(centuries: centuries)
        var longitude = radiansPerArcsecond * moonLongitude(elements, centuries: centuries) * degreesPerRadian
        // The light time: the moon is seen where it was when the light left it, so the correction depends on its distance.
        let distanceChange = -20905.355 * cos(radiansPerArcsecond * elements.moonAnomaly) - 3699.111 * cos(radiansPerArcsecond * (2.0 * elements.elongation - elements.moonAnomaly)) - 2955.968 * cos(radiansPerArcsecond * (2.0 * elements.elongation)) - 569.925 * cos(radiansPerArcsecond * (2.0 * elements.moonAnomaly)) + 48.888 * cos(radiansPerArcsecond * elements.sunAnomaly)
        longitude -= 0.000196 * (385000.529 / (385000.529 + distanceChange))
        longitude += nutation(julianDayTT: julianDayTT).longitude
        return normalizedDegrees(longitude)
    }

    // How far the moon is ahead of the sun along the ecliptic, in degrees from 0 up to 360. It is 0 at the new moon and 180 at the full moon.
    static func lunarPhase(julianDay: Double) -> Double {
        meanAngle(julianDay, degreesPerDay: 360.0 / meanLunation, series: lunarPhase) ?? normalizedDegrees(lunarLongitude(julianDay: julianDay) - solarPosition(julianDay: julianDay).longitude)
    }

    // The moment near a guess when the phase reaches a target: 360 at a new moon, 180 at a full moon. A curve through the phases at 9 or 5 points, half a day apart, gives the moment.
    static func lunarPhaseMoment(_ target: Double, near guess: Double, points: Int = 9) -> Double {
        var offsets = InlineArray<9, Double>(repeating: 0.0)
        var phases = InlineArray<9, Double>(repeating: 0.0)
        for index in 0..<points {
            offsets[index] = Double(index) * 0.5 - Double(points - 1) * 0.25
            phases[index] = lunarPhase(julianDay: guess + offsets[index])
            if index > 0 && phases[index] < phases[index - 1] { phases[index] += 360.0 }
        }
        var offset = 0.0
        for index in 0..<points {
            var numerator = 1.0, denominator = 1.0
            for other in 0..<points where other != index {
                numerator *= target - phases[other]
                denominator *= phases[index] - phases[other]
            }
            offset += numerator * offsets[index] / denominator
        }
        return guess + offset
    }

    // MARK: The Surya Siddhanta sun

    // The mean motion model of the Surya Siddhanta (Reingold and Dershowitz, Calendrical Calculations, chapters 9 and 10): mean positions and an epicycle correction. Moments are Rata Die days.
    static let suryaSiderealYear = 365.0 + 279457.0 / 1080000.0
    private static let suryaAnomalisticYear = 1577917828000.0 / (4320000000.0 - 387.0)
    private static let suryaCreation = -1132959.0 - 1955880000.0 * suryaSiderealYear

    private static func suryaModulo(_ value: Double, _ divisor: Double) -> Double {
        (value.truncatingRemainder(dividingBy: divisor) + divisor).truncatingRemainder(dividingBy: divisor)
    }

    // An entry of the sine table: 3438 times the sine of a multiple of 3.75 degrees, rounded as in the Surya Siddhanta, divided by 3438.
    private static func suryaSineTable(_ entry: Int) -> Double {
        let exact = 3438.0 * sin(Double(entry) * 3.75 * Double.pi / 180.0)
        let error = 0.215 * Double(signOf: exact, magnitudeOf: 1.0) * Double(signOf: abs(exact) - 1716.0, magnitudeOf: 1.0)
        return (exact + error).rounded() / 3438.0
    }

    private static func suryaSine(_ degrees: Double) -> Double {
        let entry = degrees / 3.75
        let fraction = suryaModulo(entry, 1.0)
        return fraction * suryaSineTable(Int(entry.rounded(.up))) + (1.0 - fraction) * suryaSineTable(Int(entry.rounded(.down)))
    }

    // The arcsine in degrees from the sine table. The amplitudes of the equation of the center stay below 14/360, under the first entry. There the table is a straight line from 0 to 3.75 degrees.
    private static func suryaArcsine(_ amplitude: Double) -> Double {
        3.75 * (amplitude / suryaSineTable(1))
    }

    private static func suryaMeanPosition(_ moment: Double, period: Double) -> Double {
        360.0 * suryaModulo((moment - suryaCreation) / period, 1.0)
    }

    // The sidereal longitude of the sun in the Surya Siddhanta, in degrees from 0 up to 360, at a Julian day in Universal Time.
    static func suryaSiderealSolarLongitude(julianDay: Double) -> Double {
        let moment = julianDay - 1721424.5
        let meanLongitude = suryaMeanPosition(moment, period: suryaSiderealYear)
        let offset = suryaSine(suryaMeanPosition(moment, period: suryaAnomalisticYear))
        let contraction = abs(offset) * (1.0 / 42.0) * (14.0 / 360.0)
        let equation = suryaArcsine(offset * (14.0 / 360.0 - contraction))
        return suryaModulo(meanLongitude - equation, 360.0)
    }

    // MARK: Sankranti

    // The moment when the sun reaches a sidereal longitude. The search halves the time span to 1 ms. It starts within 20 days of a guess, or from 50 days before it when the sun is past the target.
    static func sankranti(near guess: Double, longitude target: Double, surya: Bool) -> Double {
        func difference(_ julianDay: Double) -> Double {
            var difference = (surya ? suryaSiderealSolarLongitude(julianDay: julianDay) : siderealSolarLongitude(julianDay: julianDay)) - target
            if difference > 180.0 { difference -= 360.0 }
            if difference < -180.0 { difference += 360.0 }
            return difference
        }
        var low = guess - 20.0
        var high = guess + 20.0
        if difference(low) >= 0 { low -= 30.0 }
        for _ in 0..<50 {
            let middle = (low + high) / 2.0
            if difference(middle) >= 0 {
                high = middle
            } else {
                low = middle
            }
            if high - low < 1.0e-3 / 86400.0 { break }
        }
        return (low + high) / 2.0
    }

    // MARK: Sunrise and sunset

    // The altitude of the sun's upper limb at sunrise and sunset, in degrees. It comes from Sinclair's refraction at the horizon for 1013.25 hPa and 0 °C and a semidiameter of 16 arcminutes.
    private static let horizonAltitude: Double = {
        let refraction = ((1013.25 - 80.0) / 930.0 / (1.0 + 0.00008 * (34.46 + 39.0) * (0.0 - 10.0)) * 34.46) / 60.0
        return -refraction - 16.0 / 60.0
    }()

    private static func siderealTimeAtMidnight(_ julianDay: Double) -> Double {
        let centuries = (julianDay - julianDayJ2000) / 36525.0
        let centuriesSquared = centuries * centuries
        return normalizedDegrees(100.46061837 + 36000.770053608 * centuries + 0.000387933 * centuriesSquared - centuriesSquared * centuries / 38710000.0)
    }

    // The first estimate of sunrise or sunset on the UT date that starts at a Julian day ending in .5, from the sun at noon. It is nil when the sun does not rise or set.
    private static func riseOrSetEstimate(midnight: Double, longitude: Double, latitude: Double, rising: Bool) -> (fraction: Double, siderealTime: Double, cosineHourAngle: Double)? {
        let latitudeRadians = latitude * radiansPerDegree
        let noon = solarPosition(julianDay: midnight + 0.5)
        let siderealTime = siderealTimeAtMidnight(midnight) + noon.nutationInLongitude * cos(noon.meanObliquity * radiansPerDegree)
        let declinationRadians = noon.declination * radiansPerDegree
        let cosineHourAngle = (sin(horizonAltitude * radiansPerDegree) - sin(latitudeRadians) * sin(declinationRadians)) / (cos(latitudeRadians) * cos(declinationRadians))
        if cosineHourAngle < -1.0 || cosineHourAngle > 1.0 { return nil }
        let hourAngle = acos(cosineHourAngle) * degreesPerRadian
        var transit = (noon.rightAscension - longitude - siderealTime) / 360.0
        transit -= transit.rounded(.down)
        var fraction = rising ? transit - hourAngle / 360.0 : transit + hourAngle / 360.0
        fraction -= fraction.rounded(.down)
        return (fraction, siderealTime, cosineHourAngle)
    }

    // Sunrise or sunset on the UT date that starts at a Julian day ending in .5, refined from its first estimate.
    private static func riseOrSet(midnight: Double, from estimate: (fraction: Double, siderealTime: Double, cosineHourAngle: Double), longitude: Double, latitude: Double, rising: Bool) -> Double {
        let latitudeRadians = latitude * radiansPerDegree
        var fraction = estimate.fraction
        for _ in 0..<10 {
            let position = solarPosition(julianDay: midnight + fraction)
            var localHourAngle = normalizedDegrees(estimate.siderealTime + 360.985647 * fraction + longitude - position.rightAscension)
            if localHourAngle > 180.0 { localHourAngle -= 360.0 }
            let declination = position.declination * radiansPerDegree
            let altitude = asin(sin(latitudeRadians) * sin(declination) + cos(latitudeRadians) * cos(declination) * cos(localHourAngle * radiansPerDegree)) * degreesPerRadian
            let slope = 360.0 * cos(declination) * cos(latitudeRadians) * sin(localHourAngle * radiansPerDegree)
            if abs(slope) < 1e-12 { break }
            let step = (altitude - horizonAltitude) / slope
            fraction += step
            if abs(step) < 0.0000001 { break }
        }
        if rising && fraction > 0.75 { fraction -= 1.0 }
        if !rising && fraction < 0.25 { fraction += 1.0 }
        return midnight + fraction
    }

    // Sunrise or sunset on the UT date that starts at a Julian day ending in .5. It is 0 when the sun does not rise or set.
    private static func riseOrSet(midnight: Double, longitude: Double, latitude: Double, rising: Bool) -> Double {
        guard let estimate = riseOrSetEstimate(midnight: midnight, longitude: longitude, latitude: latitude, rising: rising) else { return 0.0 }
        return riseOrSet(midnight: midnight, from: estimate, longitude: longitude, latitude: latitude, rising: rising)
    }

    // Whether the event of the UT date that starts at midnight surely comes over 0.1 day before a moment. The estimate may be of the next date, as the event comes at about the same time each day.
    private static func surelyBefore(_ estimate: (fraction: Double, siderealTime: Double, cosineHourAngle: Double), midnight: Double, julianDay: Double, rising: Bool) -> Bool {
        var fraction = estimate.fraction
        if rising && fraction > 0.75 { fraction -= 1.0 }
        if !rising && fraction < 0.25 { fraction += 1.0 }
        return midnight + fraction < julianDay - 0.1 && abs(estimate.cosineHourAngle) < 0.9 && abs(estimate.fraction - (rising ? 0.75 : 0.25)) > 0.05
    }

    // The first sunrise or sunset at or after a Julian day in Universal Time (within 9 seconds before it). It is 0 when the sun does not rise or set. Longitude is positive to the east.
    static func riseOrSet(after julianDay: Double, longitude: Double, latitude: Double, rising: Bool) -> Double {
        // Outside the range of the series the sun rises at 6:00 and sets at 18:00 local mean time.
        if !seriesRange.contains(julianDay) {
            let wait = (rising ? 0.75 : 0.25) - longitude / 360.0 - julianDay
            return julianDay + wait - wait.rounded(.down)
        }
        let midnight = (julianDay - 0.5).rounded(.down) + 0.5
        // East of Greenwich a moment late in its UT date usually comes hours after the event of that date. Then the estimate of the next date shows this, and that date is refined at once.
        let nextEstimate = julianDay - midnight > 0.5 ? riseOrSetEstimate(midnight: midnight + 1.0, longitude: longitude, latitude: latitude, rising: rising) : nil
        if let nextEstimate, surelyBefore(nextEstimate, midnight: midnight, julianDay: julianDay, rising: rising) {
            return riseOrSet(midnight: midnight + 1.0, from: nextEstimate, longitude: longitude, latitude: latitude, rising: rising)
        }
        var sameDay = 0.0
        if let estimate = riseOrSetEstimate(midnight: midnight, longitude: longitude, latitude: latitude, rising: rising), !surelyBefore(estimate, midnight: midnight, julianDay: julianDay, rising: rising) {
            sameDay = riseOrSet(midnight: midnight, from: estimate, longitude: longitude, latitude: latitude, rising: rising)
            if sameDay > 0 && sameDay >= julianDay - 0.0001 { return sameDay }
        }
        let next = nextEstimate.map { riseOrSet(midnight: midnight + 1.0, from: $0, longitude: longitude, latitude: latitude, rising: rising) } ?? riseOrSet(midnight: midnight + 1.0, longitude: longitude, latitude: latitude, rising: rising)
        // Near the date line the event of a UT date can count for the day before or the day after it. Then the next date gives an event over a day away, and the event between is one day from a value above.
        if next - julianDay > 1.0 { return rising && sameDay > 0 ? sameDay + 1.0 : next - 1.0 }
        return next
    }
}

// MARK: - Location

// The observer's location for calendars that depend on sunrise, sunset or the local day, in degrees, east positive. The offset is the standard offset of the time zone in hours, without summer time.
internal struct _CalendarLocation: Hashable, Sendable {
    var latitude: Double
    var longitude: Double
    var standardOffset: Double
}

extension _CalendarLocation {
    // The place for a time zone and a locale:
    // 1. The point of the time zone, when the table has one.
    // 2. A zone that the table holds without a point (a link such as Asia/Kuwait): the point of its country.
    // 3. Another zone with a continent before "/" in its name: the point of that continent.
    // 4. Any other zone (GMT+05:30, US/Eastern): the first zone of the locale's country with its offset, else the country's point.
    // 5. Else the fallback of the calendar.
    init(timeZone: TimeZone, locale: Locale?, at date: Date, fallback: _CalendarLocation) {
        let identifier = timeZone.identifier
        let standardSeconds = timeZone.secondsFromGMT(for: date) - Int(timeZone.daylightSavingTimeOffset(for: date))
        let standardOffset = Double(standardSeconds) / 3600
        let hash = Self.hash(identifier.utf8)
        let regionCode = Self.countryCode(locale?.region?.identifier)

        var reader = BitReader()
        var countryPoint: (latitude: Int, longitude: Int)?
        var countryZone: (latitude: Int, longitude: Int)?
        var zoneCountry: (latitude: Int, longitude: Int)?
        for _ in 0..<Self.countryCount {
            let code = reader.read(10)
            let latitude = reader.read(21) - 900_000
            let longitude = reader.read(22) - 1_800_000
            let zoneCount = reader.read(6)
            for _ in 0..<zoneCount {
                let zoneHash = reader.read(24)
                let zoneLatitude = reader.read(14)
                let zoneLongitude = reader.read(16) - 18_000
                let quarters = reader.read(7) - 48
                let hasPoint = zoneLatitude != Self.noPoint
                if zoneHash == hash {
                    if hasPoint {
                        self.init(latitude: Double(zoneLatitude - 5_450) / 100, longitude: Double(zoneLongitude) / 100, standardOffset: standardOffset)
                        return
                    }
                    zoneCountry = (latitude, longitude)
                }
                if code == regionCode && hasPoint && countryZone == nil && quarters * 900 == standardSeconds {
                    countryZone = (zoneLatitude - 5_450, zoneLongitude)
                }
            }
            if code == regionCode {
                countryPoint = (latitude, longitude)
            }
        }

        let prefix = identifier.utf8.split(separator: UInt8(ascii: "/"), maxSplits: 1, omittingEmptySubsequences: false)
        var continent: (latitude: Int, longitude: Int)?
        if prefix.count == 2 {
            let prefixHash = Self.hash(prefix[0])
            for _ in 0..<reader.read(4) {
                let continentHash = reader.read(24)
                let latitude = reader.read(14) - 5_450
                let longitude = reader.read(16) - 18_000
                if continentHash == prefixHash { continent = (latitude, longitude) }
            }
        }

        if let zoneCountry {
            self.init(latitude: Double(zoneCountry.latitude) / 10_000, longitude: Double(zoneCountry.longitude) / 10_000, standardOffset: standardOffset)
        } else if let continent {
            self.init(latitude: Double(continent.latitude) / 100, longitude: Double(continent.longitude) / 100, standardOffset: standardOffset)
        } else if let countryZone {
            self.init(latitude: Double(countryZone.latitude) / 100, longitude: Double(countryZone.longitude) / 100, standardOffset: standardOffset)
        } else if let countryPoint {
            self.init(latitude: Double(countryPoint.latitude) / 10_000, longitude: Double(countryPoint.longitude) / 10_000, standardOffset: standardOffset)
        } else {
            self = fallback
        }
    }

    // A 24 bit hash of a time zone name: FNV-1a over the UTF-8 bytes, folded from 32 bits.
    private static func hash<Bytes: Sequence<UInt8>>(_ bytes: Bytes) -> Int {
        var value: UInt32 = 0x811C9DC5
        for byte in bytes {
            value = (value ^ UInt32(byte)) &* 0x01000193
        }
        return Int((value >> 24) ^ (value & 0xFFFFFF))
    }

    // A two letter region as a number from 0 to 675, or -1.
    private static func countryCode(_ region: String?) -> Int {
        guard let region, region.utf8.count == 2 else { return -1 }
        let letters = Array(region.utf8)
        guard (65...90).contains(letters[0]), (65...90).contains(letters[1]) else { return -1 }
        return Int(letters[0] - 65) * 26 + Int(letters[1] - 65)
    }

    private struct BitReader {
        var offset = 0

        mutating func read(_ width: Int) -> Int {
            let word = offset >> 6, shift = offset & 63
            var value = _CalendarLocation.bits[word] >> UInt64(shift)
            if shift + width > 64 { value |= _CalendarLocation.bits[word + 1] << UInt64(64 - shift) }
            offset += width
            return Int(value & ((1 << UInt64(width)) - 1))
        }
    }

    private static let countryCount = 35
    private static let noPoint = (1 << 14) - 1

    // The places of the countries where the Hindu calendars are used, and of their large communities abroad, packed with the low bits first. Other calendars can add their countries.
    // Each of the 35 countries: its code (10 bits, code 1023 holds aliases of other countries). Then latitude and longitude × 10,000 plus 900,000 and 1,800,000 (21 and 22 bits), the zone count (6 bits).
    // Then each zone by population: name hash (24 bits), latitude × 100 plus 5,450 (14 bits, all ones without a point). Then longitude × 100 plus 18,000 (16 bits), offset in quarter hours plus 48 (7 bits).
    // At the end the number of continents (4 bits). For each one the hash of its name, latitude and longitude as for a zone (24, 14 and 16 bits).
    private static let bits: [UInt64] = [
        0x3031E16145DD2004, 0x1480B7D4F9617B05, 0x3BB9991C48A16574, 0xEA4FB508E847BE23,
        0xDA03562119C00018, 0x490A96C3FEE0914F, 0xEAD3C6D87EF11A13, 0xFD4EF74B102C4407,
        0x1FA01D6959F6448C, 0x57D0190B6C410B95, 0x3D3385F7CD880843, 0xD06BF252B9ACF8E4,
        0x8919E33087359E5A, 0xA7239949EB9E839C, 0x50B2A2B3A00ED378, 0x69A27A386052642A,
        0x0D344F471FFBB248, 0x031979446EEA8219, 0xD780001FFF876995, 0x740549271C7B2142,
        0x4B590D2AB002959F, 0xB06921A556005F27, 0xCE80450FEA4CA54D, 0xFBDC9888C6E27DF2,
        0xA62B175016BC4D76, 0x66235A1202EE59D5, 0x1F53C65C405A053A, 0xCAFAB526C80BADAA,
        0xB8BF9079C8E13A74, 0xB4633B54AD1C2B91, 0x17278C285473040B, 0x2C5BA9122C506085,
        0xD6FA3EABEC59CC11, 0x386347753347A981, 0x067F6A35EA803930, 0xA0EA3E0930D2C546,
        0x941214BFF5B41E88, 0x2282EB3589D3CE31, 0x5C50598AC42D5A15, 0x018A08C7DA0425A8,
        0xE1B940FDAB94678F, 0x7052282C71444D37, 0xC73B504EC18CD6FD, 0x405CE56897134E62,
        0x7B7C116D12E269CC, 0x3592C268076B19F5, 0x0A97FB127823008E, 0x6861FA7FE205BD30,
        0x257ACBD693AD11CE, 0x90E969AD987415B7, 0x321D2D3F91ECAC11, 0x4643A5A600FFC182,
        0x08C874B4FD48BCB0, 0xC1190E9696E56BD6, 0xA052978F762B6968, 0xBA80BE5D7F2EE834,
        0x06B0A706E38A1F61, 0x565B19A355E17BFA, 0x2338E3346ABC2E9E, 0xC5AE2E0BABD97420,
        0x897F421A25984B51, 0x941412DE0C22ACED, 0xF236E1469E2A5929, 0x7FFEDA2B640C592C,
        0xC9CECA674A1E0000, 0xC0AFFE70D8380CF4, 0x444A30BEEA512332, 0x35F0B7B0BE0B7215,
        0xA6BE16F61A7683A5, 0x8190F5355501AA64, 0x8405CC635A66CB43, 0x2442ABED85C6CA8A,
        0x36CD0716957956DC, 0xF15DA00001FFF8D1, 0xFBCB582E1B20D6E5, 0xD6E561680001FFF8,
        0xF037B6E0543E0B47, 0x1EF871728ECF4900, 0xC3B76F2D71D9E920, 0x46E31E0A49076226,
        0x8028AB05AF1822A5, 0x003FFFC4BA020646, 0x69D2297015B21000, 0x18205F01C98F9806,
        0x06353ED8CB75B411, 0xCF169C5F2ADB445C, 0xC7063ED48545F4B7, 0xBA9000003FFF88BE,
        0x6C8506297D88C00C, 0x00BB4F16241EE9FC, 0x5AB26806B4FE56F7, 0x50643CB41BB855CA,
        0x919BF6640530C4C7, 0x27AE2340290C30D7, 0x3FFF187527052144, 0xB536654340E80000,
        0x003FFFA558EE060E, 0x06FFE6E3FDC1CF00, 0x00003FFF083FE006, 0x84FB6049D57BC34F,
        0x470A59E53196405B, 0xA4E14B3CA62A1B07, 0xC58808A67675B219, 0x79A283A9D2681B79,
        0xB8D24060822972DA, 0x8C8D0E12EFCBA615, 0x76CB41C24D090EFE, 0x5B138C384A571D68,
        0xCE7CD367092A24D3, 0x4DB2DF88E120FC8C, 0x24468B1E9C247C95, 0x453730CBC38492D2,
        0xC8DB34E8027090E2, 0x3968D4D8F88E128A, 0xD920EE6927E98241, 0x1EA56C7A492D3048,
        0x20BCDD3272DEE609, 0x1EBE9ECA4B0B0CC1, 0x03D673CB2D66F798, 0x607A3A7C0FA75DE3,
        0x8A0EA749A0D6C268, 0x61418EC994F91367, 0x4D28351312D8BDF8, 0x6CE406082297387C,
        0x1748605E15A69116, 0xBD328C11CEB0411A, 0xDA2361822ED5D037, 0x91EFC6304BAAAD31,
        0x0F43A84607DDD91A, 0x71BFC430C05B3B9F, 0x9DB2E47010029D4C, 0x844733514202299D,
        0x0B09957E6005E46E, 0x7406DDD07FEE1450, 0xE5241F2DE8D009B7, 0xE73466F009D34E13,
        0xE7A5F79B76CCA2A3, 0x7892E1B267E050E4, 0x0C4E647981DF71BE, 0xBA61830EA62102BB,
        0x8D2DCC43B7AA82E1, 0xB4458A4365D130B2, 0x222E116261ADA45F,
    ]
}

#endif
