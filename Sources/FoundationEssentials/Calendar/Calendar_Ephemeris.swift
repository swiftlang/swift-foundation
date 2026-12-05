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

    // The mean Lahiri ayanamsa in degrees. Nutation is left out, because it cancels in sidereal longitudes.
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

    // The traditional mean motion model of the Surya Siddhanta, after Reingold and Dershowitz, Calendrical Calculations, chapters 9 and 10: the mean position from the traditional periods, plus an epicycle correction with the 24 entry sine table of radius 3438. Moments are Rata Die days.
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

    private static func suryaArcsine(_ amplitude: Double) -> Double {
        if amplitude < 0.0 { return -suryaArcsine(-amplitude) }
        var position = 0
        while position < 1000 && amplitude > suryaSineTable(position) { position += 1 }
        let below = suryaSineTable(position - 1)
        let step = suryaSineTable(position) - below
        if step == 0.0 { return 0.0 }
        return 3.75 * (Double(position - 1) + (amplitude - below) / step)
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

    // The moment when the sun's sidereal longitude reaches a multiple of 30 degrees, found by bisection to 1 millisecond within 20 days of a guess (50 days before it when the sun is already past the target). The Surya Siddhanta sun or the modern sun.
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

// The observer's location for calendars that depend on sunrise, sunset or the local day. Latitude and longitude are in degrees, longitude positive to the east. The offset is the standard offset of the time zone from UTC in hours, without daylight saving time.
internal struct _CalendarLocation: Hashable, Sendable {
    var latitude: Double
    var longitude: Double
    var standardOffset: Double
}

extension _CalendarLocation {
    // The place for a time zone and a locale:
    // 1. the point of the time zone, when the table has one;
    // 2. for a zone without a point (an offset such as GMT+05:30, an alias such as US/Eastern, or a link such as Asia/Kuwait): the first zone of the locale's country with the same standard offset, else the point of the country;
    // 3. for a zone of another country: the point of its continent, the part of the name before "/";
    // 4. else the fallback of the calendar.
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
    // For each of the 35 countries: the code (10 bits, the last country with code 1023 holds time zone aliases of other countries), latitude and longitude × 10,000 plus 900,000 and 1,800,000 (21 and 22 bits), the number of zones (6 bits).
    // Then for each zone, in order of population: the hash of its name (24 bits), latitude × 100 plus 5,450 (14 bits, all ones for a zone without a point), longitude × 100 plus 18,000 (16 bits), the standard offset in quarter hours plus 48 (7 bits).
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
