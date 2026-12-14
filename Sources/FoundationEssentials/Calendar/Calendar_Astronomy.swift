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

    // Delta-T (dynamical minus universal time) as a fraction of a day. Espenak & Meeus polynomial expressions, published by NASA Goddard.
    static func ephemerisCorrection(_ moment: Double) -> Double {
        let year = moment / 365.2425
        let yearInt = Int(year > 0 ? year + 1 : year)
        let fixedMidYear = gregorianRataDie(yearInt, 7, 1)
        let c = (Double(fixedMidYear) - 693596.0) / 36525.0
        let y2000 = Double(yearInt - 2000)
        let y1700 = Double(yearInt - 1700)
        let y1600 = Double(yearInt - 1600)
        let y1000 = Double(yearInt - 1000) / 100.0
        let y0 = Double(yearInt) / 100.0
        let y1820 = Double(yearInt - 1820) / 100.0

        switch yearInt {
        case 2051...2150:
            return (-20.0 + 32.0 * Double((yearInt - 1820) * (yearInt - 1820)) / 10000.0
                    + 0.5628 * Double(2150 - yearInt)) / 86400.0
        case 2006...2050:
            return (62.92 + 0.32217 * y2000 + 0.005589 * y2000 * y2000) / 86400.0
        case 1987...2005:
            return polynomial(y2000, [63.86, 0.3345, -0.060374, 0.0017275,
                                0.000651814, 0.00002373599]) / 86400.0
        case 1900...1986:
            return polynomial(c, [-0.00002, 0.000297, 0.025184, -0.181133,
                            0.553040, -0.861938, 0.677066, -0.212591])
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

// The apparent position of the sun, the Lahiri ayanamsa, and sunrise and sunset, for the Hindu calendars. Times are Julian days in Universal Time.
// `Docs/Hindu_Calendar_Math.md` explains how this works: the two time scales, the sun, the ayanamsa, the Surya Siddhanta sun, sunrise and sunset, and the place.
// The sun is Moshier's truncation of the VSOP87 series of Bretagnon and Francou, with the IAU 1980 nutation and the annual aberration. Sunrise and sunset follow Meeus, chapter 15.
internal enum _CalendarEphemeris {
    static let radiansPerDegree = Double.pi / 180.0
    static let degreesPerRadian = 180.0 / Double.pi
    static let radiansPerArcsecond = 4.8481368110953599359e-6
    static let julianDayJ2000 = 2451545.0

    static func normalizedDegrees(_ angle: Double) -> Double {
        var result = angle.truncatingRemainder(dividingBy: 360.0)
        if result < 0 { result += 360.0 }
        return result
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

    // MARK: Delta T

    // Yearly values of dynamical time minus universal time for 1900 to 2050, in milliseconds, stored as changes from the year before.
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

    // Dynamical time minus universal time, in seconds: the table from 1900 to 2050, `_CalendarAstronomy.ephemerisCorrection` before 1900, and the parabola of Morrison and Stephenson after 2050.
    static func deltaTSeconds(julianDay: Double) -> Double {
        let date = gregorianYearAndMonth(julianDay: julianDay)
        let year = Double(date.year) + (Double(date.month) - 0.5) / 12.0
        if year < 1900 {
            return _CalendarAstronomy.ephemerisCorrection(julianDay - 1721424.5) * 86400.0
        }
        if year < 2051 {
            let offset = year - 1900
            var index = Int(offset)
            if index >= deltaTTable.count - 1 { index = deltaTTable.count - 2 }
            let fraction = offset - Double(index)
            return deltaTTable[index] + fraction * (deltaTTable[index + 1] - deltaTTable[index])
        }
        let centuries = (year - 1820.0) / 100.0
        if year >= 2051 && year < 2150 {
            return -20 + 32 * centuries * centuries - 0.5628 * (2150 - year)
        }
        return -20 + 32 * centuries * centuries
    }

    // MARK: The sun

    private static let planetFrequencies: [Double] = [53810162868.8982, 21066413643.3548, 12959774228.3429, 6890507749.3988, 1092566037.7991, 439960985.5372, 154248119.3933, 78655032.0744, 52272245.1795]
    private static let planetPhases: [Double] = [252.25090552 * 3600.0, 181.97980085 * 3600.0, 100.46645683 * 3600.0, 355.43299958 * 3600.0, 34.35151874 * 3600.0, 50.07744430 * 3600.0, 314.05500511 * 3600.0, 304.34866548 * 3600.0, 860492.1546]
    private static let maximumHarmonics: [Int] = [1, 9, 14, 17, 5, 5, 2, 1, 0]
    private static let harmonicStride = 17

    // The amplitudes of the series for the longitude of the Earth-Moon barycenter, in arcseconds.
    private static let earthTerms: [Double] = [
        -65.54655, -232.74963, 12959774227.57587, 361678.59587, 2.52679, -4.93511, 2.46852, -8.88928,
        6.66257, -1.94502, 0.66887, -0.06141, 0.08893, 0.18971, 0.00068, -0.00307,
        0.03092, 0.03214, -0.14321, 0.22548, 0.00314, -0.00221, 8.98017, 7.25747,
        -1.06655, 1.19671, -2.42276, 0.29621, 1.55635, 0.99167, -0.00026, 0.00187,
        0.00189, 0.02742, 0.00158, 0.01475, 0.00353, -0.02048, -0.01775, -0.01023,
        0.01927, -0.03122, -1.55440, -4.97423, 2.14765, -2.77045, 1.02707, 0.55507,
        -0.08066, 0.18479, 0.00750, 0.00583, -0.16977, 0.35555, 0.32036, 0.01309,
        0.54625, 0.08167, 0.10681, 0.17231, -0.02287, 0.01631, -0.00866, -0.00190,
        0.00016, -0.01514, -0.00073, 0.04205, -0.00072, 0.01490, -0.38831, 0.41043,
        -1.11857, -0.84329, 1.15123, -1.34167, 0.01026, -0.00432, -0.02833, -0.00705,
        -0.00285, 0.01645, -0.01234, 0.05609, -0.01893, -0.00171, -0.30527, 0.45390,
        0.56713, 0.70030, 1.27125, -0.76481, 0.34857, -2.60318, -0.00160, 0.00643,
        0.28492, -0.37998, 0.23347, 0.00540, 0.00342, 0.04406, 0.00037, -0.02449,
        0.01469, 1.59358, 0.24956, 0.71066, 0.25477, -0.98371, -0.69412, 0.19687,
        -0.44423, -0.83331, 0.49647, -0.31021, 0.05696, -0.00802, -0.14423, -0.04719,
        0.16762, -0.01234, 0.02481, 0.03465, 0.01091, 0.02123, 0.08212, -0.07375,
        0.01524, -0.07388, 0.06673, -0.22486, 0.10026, -0.00559, 0.14711, -0.11680,
        0.05460, 0.02749, -1.04467, 0.34273, -0.67582, -2.15117, 2.47372, -0.04332,
        0.05016, -0.03991, 0.01908, 0.00943, 0.07321, -0.23637, 0.10564, -0.00446,
        -0.09523, -0.30710, 0.17400, -0.10681, 0.05104, -0.14078, 0.01390, 0.07288,
        -0.26308, -0.20717, 0.20773, -0.37096, -0.00205, -0.27274, -0.00792, -0.00183,
        0.02985, 0.04895, 0.03785, -0.14731, 0.02976, -0.02495, -0.02644, -0.04085,
        -0.00843, 0.00027, 0.00090, 0.00611, 0.00040, 4.83425, 0.01692, -0.01335,
        0.04482, -0.03602, 0.01672, 0.00838, 0.03682, -0.11206, 0.05163, -0.00219,
        -0.08381, -0.20911, 0.16400, -0.13325, -0.05945, 0.02114, -0.00710, -0.04695,
        -0.01657, -0.00513, -0.06999, -0.23054, 0.13128, -0.07975, 0.00054, -0.00699,
        -0.01253, -0.04007, 0.00658, -0.00607, -0.48696, 0.31859, -0.84292, -0.87950,
        1.30507, -0.94042, -0.00234, 0.00339, -0.30647, -0.24605, 0.24948, -0.43369,
        -0.64033, 0.20754, -0.43829, -1.31801, 1.55412, -0.02893, -0.02323, 0.02181,
        -0.00398, -0.01548, -0.08005, -0.01537, -0.00362, -0.02033, 0.00028, -0.03732,
        -0.14083, -7.21175, -0.07430, 0.01886, -0.00223, 0.01915, -0.02270, -0.03702,
        0.10167, -0.02917, 0.00879, -2.04198, -0.00433, -0.41764, 0.00671, -0.00030,
        0.00070, -0.01066, 0.01144, -0.03190, -0.29653, 0.38638, -0.16611, -0.07661,
        0.22071, 0.14665, 0.02487, 0.13524, -275.60942, -335.52251, -413.89009, 359.65390,
        1396.49813, 1118.56095, 2559.41622, -3393.39088, -6717.66079, -1543.17403, -1.90405, -0.22958,
        -0.57989, -0.36584, -0.04547, -0.14164, 0.00749, -0.03973, 0.00033, 0.01842,
        -0.08301, -0.03523, -0.00408, -0.02008, 0.00008, 0.00778, -0.00046, 0.02760,
        -0.03135, 0.07710, 0.06130, 0.04003, -0.04703, 0.00671, -0.00754, -0.01000,
        -0.01902, -0.00125, -0.00264, -0.00903, -0.02672, 0.12765, -0.03872, 0.03532,
        -0.01534, -0.00710, -0.01087, 0.01124, -0.01664, 0.06304, -0.02779, 0.00214,
        -0.01279, -5.51814, 0.05847, -0.02093, 0.03950, 0.06696, -0.04064, 0.02687,
        0.01478, -0.02169, 0.05821, 0.03301, -0.03861, 0.07535, 0.00290, -0.00644,
        0.00631, 0.12905, 0.02400, 0.13194, -0.14339, 0.00529, 0.00343, 0.00819,
        0.02692, -0.03332, -0.07284, -0.02064, 0.07038, 0.03999, 0.02759, 0.07599,
        0.00033, 0.00641, 0.00128, 0.02032, -0.00852, 0.00680, 0.23019, 0.17100,
        0.09861, 0.55013, -0.00192, 0.00953, -0.00943, 0.01783, 0.05975, 0.01486,
        0.00160, 0.01558, -0.01629, -0.02035, 0.01533, 2.73176, 0.05858, -0.01327,
        0.00209, -0.01506, 0.00755, 0.03300, -0.00796, -0.65270, 0.02305, 0.00165,
        -0.02512, 0.06560, 0.16108, -0.02087, 0.00016, 0.10729, 0.04175, 0.00559,
        0.01176, 0.00110, 15.15730, -0.52460, -37.16535, -25.85564, -60.94577, 4.29961,
        57.11617, 67.96463, 31.41414, -64.75731, 0.00848, 0.02971, -0.03690, -0.00010,
        -0.03568, 0.06325, 0.11311, 0.02431, -0.00383, 0.00421, -0.00140, 0.00680,
        0.00069, -0.21036, 0.00386, 0.04210, -0.01324, 0.16454, -0.01398, -0.00109,
        0.02548, -0.03842, -0.06504, -0.02204, 0.01359, 0.00232, 0.07634, -1.64648,
        -1.73103, 0.89176, 0.81398, 0.65209, 0.00021, -0.08441, -0.00012, 0.01262,
        -0.00666, -0.00050, -0.00130, 0.01596, -0.00485, -0.00213, 0.00009, -0.03941,
        -0.02266, -0.04421, -0.01341, 0.01083, -0.00011, 0.00004, 0.00003, -0.02017,
        0.00003, -0.01096, 0.00002, -0.00623,
    ]

    // For each term: the number of planets, then pairs of harmonic and planet, then the polynomial degree. A term with no planets is a polynomial. The list ends with -1.
    private static let earthArguments: [Int8] = [
        0, 3, 3, 4, 3, -8, 4, 3, 5, 2, 2, 2, 5, -5, 6, 1, 3, 2, 2, 1, 3, -8, 4, 0,
        3, 3, 2, -7, 3, 4, 4, 1, 3, 7, 3, -13, 4, -1, 5, 0, 2, 8, 2, -13, 3, 3, 3, 1,
        2, -8, 3, 12, 4, 0, 1, 1, 8, 0, 1, 1, 7, 0, 2, 1, 5, -2, 6, 0, 3, 3, 3, -6,
        4, 2, 5, 1, 2, 8, 3, -15, 4, 3, 2, 2, 5, -4, 6, 0, 1, 1, 6, 1, 2, 9, 3, -17,
        4, 2, 3, 3, 2, -5, 3, 1, 5, 0, 3, 2, 3, -4, 4, 2, 5, 0, 3, 3, 2, -5, 3, 2,
        5, 0, 2, 1, 5, -1, 6, 0, 2, 1, 3, -2, 4, 2, 2, 2, 5, -3, 6, 0, 1, 2, 6, 1,
        2, 3, 5, -5, 6, 1, 1, 1, 5, 3, 2, 1, 5, -5, 6, 0, 2, 7, 3, -13, 4, 2, 2, 2,
        5, -2, 6, 0, 2, 3, 2, -5, 3, 2, 2, 2, 3, -4, 4, 2, 2, 5, 2, -8, 3, 1, 2, 6,
        3, -11, 4, 1, 2, 1, 1, -4, 3, 0, 1, 2, 5, 1, 2, 3, 3, -6, 4, 1, 2, 5, 3, -9,
        4, 1, 2, 2, 2, -3, 3, 2, 2, 4, 3, -8, 4, 1, 2, 4, 3, -7, 4, 1, 2, 3, 3, -5,
        4, 1, 2, 1, 2, -2, 3, 1, 2, 2, 3, -3, 4, 1, 2, 1, 3, -1, 4, 0, 2, 4, 2, -7,
        3, 0, 2, 4, 2, -6, 3, 1, 1, 1, 4, 1, 2, 1, 3, -3, 4, 0, 2, 7, 3, -12, 4, 0,
        2, 1, 2, -1, 3, 0, 2, 1, 3, -4, 5, 0, 2, 6, 3, -10, 4, 1, 2, 5, 3, -8, 4, 1,
        2, 1, 3, -3, 5, 1, 2, 2, 2, -4, 3, 1, 2, 6, 2, -9, 3, 0, 2, 4, 3, -6, 4, 1,
        3, 1, 3, -3, 5, 2, 6, 0, 2, 1, 3, -5, 6, 1, 2, 1, 3, -2, 5, 2, 3, 1, 3, -4,
        5, 5, 6, 0, 2, 3, 3, -4, 4, 1, 2, 3, 2, -4, 3, 2, 2, 1, 3, -3, 6, 1, 3, 1,
        3, 1, 5, -5, 6, 1, 2, 1, 3, -1, 5, 1, 3, 1, 3, -3, 5, 5, 6, 1, 2, 1, 3, -2,
        6, 1, 2, 2, 3, -2, 4, 0, 2, 1, 3, -1, 6, 0, 2, 1, 3, -2, 7, 0, 2, 1, 3, -1,
        7, 0, 2, 8, 2, -14, 3, 0, 3, 1, 3, 2, 5, -5, 6, 1, 3, 5, 3, -8, 4, 3, 5, 1,
        1, 1, 3, 4, 3, 3, 3, -8, 4, 3, 5, 2, 2, 8, 2, -12, 3, 0, 3, 1, 3, 1, 5, -2,
        6, 0, 2, 9, 3, -15, 4, 1, 2, 1, 3, 1, 6, 0, 1, 2, 4, 0, 2, 1, 3, 1, 5, 1,
        2, 8, 3, -13, 4, 1, 2, 3, 2, -6, 3, 0, 2, 1, 3, -4, 4, 0, 2, 5, 2, -7, 3, 0,
        2, 7, 3, -11, 4, 1, 2, 1, 1, -3, 3, 0, 2, 6, 3, -9, 4, 1, 2, 2, 2, -2, 3, 0,
        2, 5, 3, -7, 4, 2, 2, 4, 3, -5, 4, 2, 2, 1, 2, -3, 3, 0, 2, 3, 3, -3, 4, 0,
        2, 4, 2, -5, 3, 1, 2, 2, 3, -5, 5, 0, 1, 1, 2, 1, 2, 2, 3, -4, 5, 1, 3, 2,
        3, -4, 5, 2, 6, 0, 2, 6, 3, -8, 4, 1, 2, 2, 3, -3, 5, 1, 2, 6, 2, -8, 3, 0,
        2, 5, 3, -6, 4, 0, 2, 2, 3, -5, 6, 1, 2, 2, 3, -2, 5, 1, 3, 2, 3, -4, 5, 5,
        6, 1, 2, 4, 3, -4, 4, 0, 2, 3, 2, -3, 3, 0, 2, 2, 3, -3, 6, 0, 2, 2, 3, -1,
        5, 1, 2, 2, 3, -2, 6, 0, 2, 3, 3, -2, 4, 0, 2, 2, 3, -1, 6, 0, 1, 2, 3, 4,
        2, 5, 2, -6, 3, 1, 2, 2, 2, -1, 3, 1, 2, 6, 3, -7, 4, 0, 2, 5, 3, -5, 4, 0,
        2, 4, 2, -4, 3, 0, 2, 3, 3, -4, 5, 0, 2, 3, 3, -3, 5, 0, 2, 6, 2, -7, 3, 0,
        2, 3, 3, -2, 5, 1, 2, 3, 2, -2, 3, 0, 1, 3, 3, 2, 2, 5, 2, -5, 3, 0, 2, 1,
        1, -1, 3, 0, 2, 7, 2, -8, 3, 0, 2, 4, 3, -4, 5, 0, 2, 4, 3, -3, 5, 0, 2, 6,
        2, -6, 3, 0, 1, 4, 3, 1, 2, 7, 2, -7, 3, 1, 2, 8, 2, -8, 3, 0, 2, 9, 2, -9,
        3, 0, -1,
    ]

    private static func arcsecondsInCircle(_ value: Double) -> Double {
        value - 1.296e6 * (value / 1.296e6).rounded(.down)
    }

    // The longitude of the Earth-Moon barycenter in arcseconds, referred to the equinox of J2000.
    private static func barycenterLongitude(julianDayTT: Double) -> Double {
        let millennia = (julianDayTT - julianDayJ2000) / 3652500.0
        var sines = InlineArray<153, Double>(repeating: 0)
        var cosines = InlineArray<153, Double>(repeating: 0)
        for planet in 0..<9 where maximumHarmonics[planet] > 0 {
            let angle = (arcsecondsInCircle(planetFrequencies[planet] * millennia) + planetPhases[planet]) * radiansPerArcsecond
            let first = planet * harmonicStride
            let sine = sin(angle), cosine = cos(angle)
            sines[first] = sine
            cosines[first] = cosine
            var harmonicSine = 2.0 * sine * cosine
            var harmonicCosine = cosine * cosine - sine * sine
            sines[first + 1] = harmonicSine
            cosines[first + 1] = harmonicCosine
            for harmonic in stride(from: 2, to: maximumHarmonics[planet], by: 1) {
                let nextSine = sine * harmonicCosine + cosine * harmonicSine
                harmonicCosine = cosine * harmonicCosine - sine * harmonicSine
                harmonicSine = nextSine
                sines[first + harmonic] = harmonicSine
                cosines[first + harmonic] = harmonicCosine
            }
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
            var started = false
            var argumentCosine = 0.0, argumentSine = 0.0
            for _ in 0..<planetCount {
                let harmonic = Int(earthArguments[argumentIndex])
                let planet = Int(earthArguments[argumentIndex + 1]) - 1
                argumentIndex += 2
                guard harmonic != 0 else { continue }
                let index = planet * harmonicStride + abs(harmonic) - 1
                let sine = harmonic < 0 ? -sines[index] : sines[index]
                let cosine = cosines[index]
                if started {
                    let nextSine = sine * argumentCosine + cosine * argumentSine
                    argumentCosine = cosine * argumentCosine - sine * argumentSine
                    argumentSine = nextSine
                } else {
                    argumentSine = sine
                    argumentCosine = cosine
                    started = true
                }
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

    private static func degreesInCircle(_ value: Double) -> Double {
        var result = value.truncatingRemainder(dividingBy: 360.0)
        if result < 0 { result += 360.0 }
        return result
    }

    // The correction in radians from the longitude of the Earth-Moon barycenter to the longitude of the Earth, from a short lunar theory.
    private static func earthCorrection(julianDayTT: Double, barycenterLongitude: Double) -> Double {
        let centuries = (julianDayTT - 2415020.0) / 36525.0
        let moonAnomaly = degreesInCircle(((1.44e-5 * centuries + 0.009192) * centuries + 477198.8491) * centuries + 296.104608) * radiansPerDegree
        let sineAnomaly = sin(moonAnomaly), cosineAnomaly = cos(moonAnomaly)
        let sineDoubleAnomaly = 2.0 * sineAnomaly * cosineAnomaly
        let doubleElongation = 2.0 * radiansPerDegree * degreesInCircle(((1.9e-6 * centuries - 0.001436) * centuries + 445267.1142) * centuries + 350.737486)
        let sineDoubleElongation = sin(doubleElongation), cosineDoubleElongation = cos(doubleElongation)
        let latitudeArgument = degreesInCircle(((-3.0e-7 * centuries - 0.003211) * centuries + 483202.0251) * centuries + 11.250889) * radiansPerDegree
        let sineArgument = sin(latitudeArgument), cosineArgument = cos(latitudeArgument)
        let evection = sineDoubleElongation * cosineAnomaly - cosineDoubleElongation * sineAnomaly
        let sunAnomaly = degreesInCircle(((-3.3e-6 * centuries - 1.50e-4) * centuries + 35999.0498) * centuries + 358.475833)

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
        let moonLongitudeRadians = degreesInCircle(moonLongitude) * radiansPerDegree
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
        let julianDayTT = julianDay + deltaTSeconds(julianDay: julianDay) / 86400.0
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

    // The Lahiri ayanamsa: the angle from the vernal equinox to the start of the sidereal zodiac, 23.245524743 degrees at the epoch of 1956 September 22.
    private static let lahiriEpoch = 2435553.5
    private static let lahiriAtEpoch = 23.245524743

    // Moves an equatorial vector between the equinox of J2000 and the equinox of a Julian day, with the IAU 1976 precession. Forward goes from J2000 to the day.
    private static func precessed(_ vector: (Double, Double, Double), julianDay: Double, forward: Bool) -> (Double, Double, Double) {
        if julianDay == julianDayJ2000 { return vector }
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
        let julianDayTT = julianDay + deltaTSeconds(julianDay: julianDay) / 86400.0
        let atJ2000 = precessed((1.0, 0.0, 0.0), julianDay: julianDayTT, forward: true)
        let (vectorX, vectorY, vectorZ) = precessed(atJ2000, julianDay: lahiriEpoch, forward: false)
        let obliquity = meanObliquity(julianDayTT: lahiriEpoch) * radiansPerDegree
        let eclipticY = cos(obliquity) * vectorY + sin(obliquity) * vectorZ
        let longitude = atan2(eclipticY, vectorX) * degreesPerRadian
        return degreesInCircle(-longitude + lahiriAtEpoch)
    }

    // The sidereal longitude of the sun in degrees, from 0 up to 360: the apparent tropical longitude minus the Lahiri ayanamsa.
    static func siderealSolarLongitude(julianDay: Double) -> Double {
        var sidereal = solarPosition(julianDay: julianDay).longitude - ayanamsa(julianDay: julianDay)
        if sidereal < 0 { sidereal += 360.0 }
        return sidereal
    }

    // MARK: The Surya Siddhanta sun

    // The mean motion model of the Surya Siddhanta (Reingold and Dershowitz, Calendrical Calculations, chapters 9 and 10): mean positions and an epicycle correction. Moments are Rata Die days.
    private static let suryaSiderealYear = 365.0 + 279457.0 / 1080000.0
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

    // The arcsine in degrees from the sine table. The amplitudes of the equation of the center stay below 14/360, under the first entry, where the table is a straight line from 0 to 3.75 degrees.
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

    // The moment when the sidereal longitude of the sun reaches a multiple of 30 degrees, by bisection to 1 ms within 20 days of a guess, or 50 days before it when the sun is past the target.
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

    // The altitude of the sun's upper limb at sunrise and sunset in degrees: Sinclair's refraction at the horizon for 1013.25 hPa and 0 °C, and a semidiameter of 16 arcminutes.
    private static let horizonAltitude: Double = {
        let refraction = ((1013.25 - 80.0) / 930.0 / (1.0 + 0.00008 * (34.46 + 39.0) * (0.0 - 10.0)) * 34.46) / 60.0
        return -refraction - 16.0 / 60.0
    }()

    private static func siderealTimeAtMidnight(_ julianDay: Double) -> Double {
        let centuries = (julianDay - julianDayJ2000) / 36525.0
        let centuriesSquared = centuries * centuries
        return normalizedDegrees(100.46061837 + 36000.770053608 * centuries + 0.000387933 * centuriesSquared - centuriesSquared * centuries / 38710000.0)
    }

    // The first estimate of sunrise or sunset on the UT date that starts at a Julian day ending in .5, from the sun at noon, or nil when the sun does not rise or set.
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

    // Sunrise or sunset on the UT date that starts at a Julian day ending in .5, or 0 when the sun does not rise or set.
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

    // The first sunrise or sunset at or after a Julian day in Universal Time (within 9 seconds before it), or 0 when the sun does not rise or set. Longitude is positive to the east.
    static func riseOrSet(after julianDay: Double, longitude: Double, latitude: Double, rising: Bool) -> Double {
        let midnight = (julianDay - 0.5).rounded(.down) + 0.5
        // East of Greenwich a moment late in its UT date usually comes hours after the event of that date. Then the estimate of the next date shows this, and that date is refined at once.
        let nextEstimate = julianDay - midnight > 0.5 ? riseOrSetEstimate(midnight: midnight + 1.0, longitude: longitude, latitude: latitude, rising: rising) : nil
        if let nextEstimate, surelyBefore(nextEstimate, midnight: midnight, julianDay: julianDay, rising: rising) {
            return riseOrSet(midnight: midnight + 1.0, from: nextEstimate, longitude: longitude, latitude: latitude, rising: rising)
        }
        if let estimate = riseOrSetEstimate(midnight: midnight, longitude: longitude, latitude: latitude, rising: rising), !surelyBefore(estimate, midnight: midnight, julianDay: julianDay, rising: rising) {
            let sameDay = riseOrSet(midnight: midnight, from: estimate, longitude: longitude, latitude: latitude, rising: rising)
            if sameDay > 0 && sameDay >= julianDay - 0.0001 { return sameDay }
        }
        if let nextEstimate {
            return riseOrSet(midnight: midnight + 1.0, from: nextEstimate, longitude: longitude, latitude: latitude, rising: rising)
        }
        return riseOrSet(midnight: midnight + 1.0, longitude: longitude, latitude: latitude, rising: rising)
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
    // 2. A zone without a point (an offset such as GMT+05:30, an alias such as US/Eastern, a link such as Asia/Kuwait): the first zone of the locale's country with its offset, else the country's point.
    // 3. A zone of another country: the point of its continent, the part of the name before "/".
    // 4. Else the fallback of the calendar.
    init(timeZone: TimeZone, locale: Locale?, at date: Date, fallback: _CalendarLocation) {
        let identifier = timeZone.identifier
        let standardSeconds = timeZone.secondsFromGMT(for: date) - Int(timeZone.daylightSavingTimeOffset(for: date))
        let standardOffset = Double(standardSeconds) / 3600
        let hash = Self.hash(identifier.utf8)
        let regionCode = Self.countryCode(locale?.region?.identifier)

        var reader = BitReader()
        var countryPoint: (latitude: Int, longitude: Int)?
        var countryZone: (latitude: Int, longitude: Int)?
        var foundWithoutPoint = false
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
                    foundWithoutPoint = true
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

        if let continent, !foundWithoutPoint {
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
    // Each of the 35 countries: the code (10 bits, code 1023 holds aliases of other countries), latitude and longitude × 10,000 plus 900,000 and 1,800,000 (21 and 22 bits), the zone count (6 bits).
    // Then each zone by population: name hash (24 bits), latitude × 100 plus 5,450 (14 bits, all ones without a point), longitude × 100 plus 18,000 (16 bits), offset in quarter hours plus 48 (7 bits).
    // At the end the number of continents (4 bits) and for each one the hash of its name, latitude and longitude as for a zone (24, 14 and 16 bits).
    private static let bits: [UInt64] = [
        0x3031E16145DD2004, 0x1480B7D4F9617B05, 0x3BB9991C48A16574, 0xEA4FB508E847BE23,
        0xDA03562119C00018, 0x490A96C3FEE0914F, 0xEAD3C6D87EF11A13, 0xFD4EF74B102C4407,
        0x1FA01D6959F6448C, 0x57D0190B6C410B95, 0x3D3385F7CD880843, 0xD06BF252B9ACF8E4,
        0x8919E33087359E5A, 0xA7239949EB9E839C, 0x50B2A2B3A00ED378, 0x69A27A386052641A,
        0x18CBCA23775410C8, 0xBC0000FFFC3B4CA8, 0xA01A4938E3D90A16, 0x1A4869558014ACFB,
        0xA01143FA9329536C, 0xF7262231B89F7CB3, 0x8AC5D405AF135DBE, 0x88D68480BB967569,
        0xD4F1971016814E99, 0xBEAD49B202EB6A87, 0x2FE41E72384E9D32, 0x18CED52B470AE46E,
        0xC9E30A151CC102ED, 0x16EA448B14182145, 0xBE8FAAFB1673044B, 0x18D1DD4CD1EA6075,
        0x9FDA8D7AA00E4C0E, 0x3A8F824C34B15181, 0x04852FFD6D07A228, 0xA0BACD6274F38C65,
        0x141662B10B568548, 0x628231F681096A17, 0x6E503F6AE519E3C0, 0x148A0B1C51134DF8,
        0xCED413B06335BF5C, 0x17395A25C4D398B1, 0xDF045B44B89A7310, 0x64B09A01DAC67D5E,
        0xA5FEC49E08C0238D, 0x187E9FF8816F4C02, 0x5EB2F5A4EB44739A, 0x3A5A6B661D056DC9,
        0x874B4FE47B2B0464, 0x90E969803FF0608C, 0x321D2D3F522F2C11, 0x4643A5A5B95AF582,
        0x14A5E3DD8ADA5A30, 0xA02F975FCBBA0D28, 0xAC19C1B8E287D86E, 0x71C668D5785EFE81,
        0x5C5C1757B2E84046, 0xFE84344B3096A38B, 0x2825BC184559DB12, 0x6DC28D3C54B25328,
        0xFDB456C818B259E4, 0x9D94CE943C0000FF, 0x5FFCE1B07019E993, 0x94617DD4A2466581,
        0xE16F617C16E41A88, 0x0F5355501AA64A6B, 0x5CC635A66CB43819, 0x1ABED85C6CA8A840,
        0xD0716957956DC244, 0xAC170D906B72F8AE, 0xB0B40000FFFC7DE5, 0xDB701A1F05A3EB72,
        0xBCB5C767A480781B, 0x7829241D889B0EDD, 0xAC16BC608A951B8C, 0xFF12E808191A00A2,
        0xA5C056C8400000FF, 0x7C07263E6019A748, 0xFB632DD6D0446081, 0x717CAB6D117018D4,
        0xFB521517D2DF3C5A, 0x0000FFFE22FB1C18, 0x18A5F6230032EA40, 0x3C58907BA7F1B214,
        0xA01AD3F95BDC02ED, 0xF2D06EE157296AC9, 0xD99014C3131D4190, 0x8D00A430C35E466F,
        0x61D49C1485109EB8, 0x950D03A00000FFFC, 0xFE9563B8183AD4D9, 0x9B8FF7073C0000FF,
        0xFFFC20FF80181BFF, 0x812755EF0D3C0000, 0x6794C659016E13ED, 0x2CF298A86C1D1C29,
        0x2299D9D6C8669385, 0x0EA749A06DE71620, 0x018208A5CB69E68A, 0x384BBF2E9856E349,
        0x070934243BFA3234, 0x30E1295C75A1DB2D, 0x4D9C24A8934D6C4E, 0x7E238483F23339F3,
        0x2C7A7091F25536CB, 0xC32F0E124B48911A, 0xD3A009C2438914DC, 0x5363E2384A2B236C,
        0xB9A49FA60904E5A3, 0xB1E924B4C1236483, 0x74C9CB7B98247A95, 0x7B292C2C330482F3,
        0xCF2CB59BDE607AFA, 0xE9F03E9D778C0F59, 0x9D26835B09A181E8, 0x3B2653E44D9E283A,
        0xD44C4B62F7E18506, 0x18208A5CE1F134A0, 0x8178569A4459B390, 0x30473AC104685D21,
        0x8608BB5740DEF4CA, 0x18C12EAAB4C7688D, 0xA1181F77646A47BF, 0x10C3016CEE7C3D0E,
        0x91C0400A7531C6FF, 0xCD450808A67676CB, 0x55F9801791BA111C, 0x7741FFB851402C26,
        0x7CB7A34026DDD01B, 0x9BC0274D384F9490, 0xDE6DDB328A8F9CD1, 0x86C99F8143939E97,
        0x91E6077DC6F9E24B, 0x0C3A98840AEC3139, 0x310EDEAA0B86E986, 0x290D9744C2CA34B7,
        0x458986B6917ED116, 0x00000000000088B8,
    ]
}

#endif
