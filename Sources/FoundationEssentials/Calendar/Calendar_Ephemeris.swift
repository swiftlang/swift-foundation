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

// The apparent position of the sun, the Lahiri ayanamsa, and sunrise and sunset, for the Hindu calendars. Times are Julian days in Universal Time.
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

    // Dynamical time minus universal time, in seconds. Between the table years the value is interpolated, outside them it follows the parabola of Morrison and Stephenson.
    static func deltaTSeconds(julianDay: Double) -> Double {
        let date = gregorianYearAndMonth(julianDay: julianDay)
        let year = Double(date.year) + (Double(date.month) - 0.5) / 12.0
        if year >= 1900 && year < 2051 {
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
        let (x, y, z) = vector
        if forward {
            return ((cosineProduct * cosineZed - sineZeta * sineZed) * x + (cosineProduct * sineZed + sineZeta * cosineZed) * y + cosineZeta * sineTheta * z,
                    -(sineProduct * cosineZed + cosineZeta * sineZed) * x - (sineProduct * sineZed - cosineZeta * cosineZed) * y - sineZeta * sineTheta * z,
                    -sineTheta * cosineZed * x - sineTheta * sineZed * y + cosineTheta * z)
        }
        return ((cosineProduct * cosineZed - sineZeta * sineZed) * x - (sineProduct * cosineZed + cosineZeta * sineZed) * y - sineTheta * cosineZed * z,
                (cosineProduct * sineZed + sineZeta * cosineZed) * x - (sineProduct * sineZed - cosineZeta * cosineZed) * y - sineTheta * sineZed * z,
                cosineZeta * sineTheta * x - sineZeta * sineTheta * y + cosineTheta * z)
    }

    // The mean Lahiri ayanamsa in degrees. Nutation is left out, because it cancels in sidereal longitudes.
    static func ayanamsa(julianDay: Double) -> Double {
        let julianDayTT = julianDay + deltaTSeconds(julianDay: julianDay) / 86400.0
        let atJ2000 = precessed((1.0, 0.0, 0.0), julianDay: julianDayTT, forward: true)
        let (x, y, z) = precessed(atJ2000, julianDay: lahiriEpoch, forward: false)
        let obliquity = meanObliquity(julianDayTT: lahiriEpoch) * radiansPerDegree
        let eclipticY = cos(obliquity) * y + sin(obliquity) * z
        let longitude = atan2(eclipticY, x) * degreesPerRadian
        return degreesInCircle(-longitude + lahiriAtEpoch)
    }

    // The sidereal longitude of the sun in degrees, from 0 up to 360: the apparent tropical longitude minus the Lahiri ayanamsa.
    static func siderealSolarLongitude(julianDay: Double) -> Double {
        var sidereal = solarPosition(julianDay: julianDay).longitude - ayanamsa(julianDay: julianDay)
        if sidereal < 0 { sidereal += 360.0 }
        return sidereal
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

    // Sunrise or sunset on the UT date that starts at a Julian day ending in .5, or 0 when the sun does not rise or set.
    private static func riseOrSet(midnight: Double, longitude: Double, latitude: Double, rising: Bool) -> Double {
        let latitudeRadians = latitude * radiansPerDegree
        let noon = solarPosition(julianDay: midnight + 0.5)
        let siderealTime = siderealTimeAtMidnight(midnight) + noon.nutationInLongitude * cos(noon.meanObliquity * radiansPerDegree)
        let declinationRadians = noon.declination * radiansPerDegree
        let cosineHourAngle = (sin(horizonAltitude * radiansPerDegree) - sin(latitudeRadians) * sin(declinationRadians)) / (cos(latitudeRadians) * cos(declinationRadians))
        if cosineHourAngle < -1.0 || cosineHourAngle > 1.0 { return 0.0 }
        let hourAngle = acos(cosineHourAngle) * degreesPerRadian
        var transit = (noon.rightAscension - longitude - siderealTime) / 360.0
        transit -= transit.rounded(.down)
        var fraction = rising ? transit - hourAngle / 360.0 : transit + hourAngle / 360.0
        fraction -= fraction.rounded(.down)
        for _ in 0..<10 {
            let position = solarPosition(julianDay: midnight + fraction)
            var localHourAngle = normalizedDegrees(siderealTime + 360.985647 * fraction + longitude - position.rightAscension)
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

    // The first sunrise or sunset at or after a Julian day in Universal Time (within 9 seconds before it), or 0 when the sun does not rise or set. Longitude is positive to the east.
    static func riseOrSet(after julianDay: Double, longitude: Double, latitude: Double, rising: Bool) -> Double {
        let midnight = (julianDay - 0.5).rounded(.down) + 0.5
        let sameDay = riseOrSet(midnight: midnight, longitude: longitude, latitude: latitude, rising: rising)
        if sameDay > 0 && sameDay >= julianDay - 0.0001 { return sameDay }
        return riseOrSet(midnight: midnight + 1.0, longitude: longitude, latitude: latitude, rising: rising)
    }
}

#endif
