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

import Benchmark
import func Benchmark.blackHole

#if os(macOS) && USE_PACKAGE
import FoundationEssentials
import FoundationInternationalization
#else
import Foundation
#endif

func numberFormatBenchmarks() {
    let scaling = Benchmark.Configuration(scalingFactor: .kilo)

    let enUS = Locale(identifier: "en_US")
    let doubles: [Double] = [0, 1, -1, 0.5, 3.14159, -12.5, 1234.5678, -98765.4321, 1234567.891, 0.000123, -0.001, 1e15, 6.02214076e23, 5e-324]
    let integers: [Int] = [0, 7, -42, 1234, 99999, -1234567, 9876543210, .max, .min]
    let decimals: [Decimal] = ["0", "1", "-1", "0.5", "3.14159", "-12.5", "1234.5678", "-98765.4321", "1234567.891", "0.000123", "123456789012345678901234567890.12"].map { Decimal(string: $0)! }

    let doubleStyle = FloatingPointFormatStyle<Double>(locale: enUS)
    let fractionLengthStyle = doubleStyle.precision(.fractionLength(2))
    let significantDigitsStyle = doubleStyle.precision(.significantDigits(3))
    let scientificStyle = doubleStyle.notation(.scientific)
    let incrementStyle = doubleStyle.rounded(increment: 0.25)
    let integerStyle = IntegerFormatStyle<Int>(locale: enUS)
    let signAlwaysStyle = integerStyle.sign(strategy: .always())
    let decimalStyle = Decimal.FormatStyle(locale: enUS)
    let arabicStyle = FloatingPointFormatStyle<Double>(locale: Locale(identifier: "ar_EG"))
    let multiLocaleStyles = ["en", "de", "fr", "es", "hi", "ar", "fa", "he", "ja", "zh"].map {
        FloatingPointFormatStyle<Double>(locale: Locale(identifier: $0))
    }

    Benchmark("number-format-double-default", configuration: scaling) { benchmark in
        for _ in benchmark.scaledIterations {
            for value in doubles {
                blackHole(doubleStyle.format(value))
            }
        }
    }

    Benchmark("number-format-double-fraction-length", configuration: scaling) { benchmark in
        for _ in benchmark.scaledIterations {
            for value in doubles {
                blackHole(fractionLengthStyle.format(value))
            }
        }
    }

    Benchmark("number-format-double-significant-digits", configuration: scaling) { benchmark in
        for _ in benchmark.scaledIterations {
            for value in doubles {
                blackHole(significantDigitsStyle.format(value))
            }
        }
    }

    Benchmark("number-format-double-scientific", configuration: scaling) { benchmark in
        for _ in benchmark.scaledIterations {
            for value in doubles {
                blackHole(scientificStyle.format(value))
            }
        }
    }

    Benchmark("number-format-double-increment", configuration: scaling) { benchmark in
        for _ in benchmark.scaledIterations {
            for value in doubles {
                blackHole(incrementStyle.format(value))
            }
        }
    }

    Benchmark("number-format-int-default", configuration: scaling) { benchmark in
        for _ in benchmark.scaledIterations {
            for value in integers {
                blackHole(integerStyle.format(value))
            }
        }
    }

    Benchmark("number-format-int-sign-always", configuration: scaling) { benchmark in
        for _ in benchmark.scaledIterations {
            for value in integers {
                blackHole(signAlwaysStyle.format(value))
            }
        }
    }

    Benchmark("number-format-decimal-default", configuration: scaling) { benchmark in
        for _ in benchmark.scaledIterations {
            for value in decimals {
                blackHole(decimalStyle.format(value))
            }
        }
    }

    Benchmark("number-format-double-attributed", configuration: scaling) { benchmark in
        for _ in benchmark.scaledIterations {
            for value in doubles {
                blackHole(doubleStyle.attributed.format(value))
            }
        }
    }

    Benchmark("number-format-ar-EG", configuration: scaling) { benchmark in
        for _ in benchmark.scaledIterations {
            for value in doubles {
                blackHole(arabicStyle.format(value))
            }
        }
    }

    Benchmark("number-format-nan-and-infinity", configuration: scaling) { benchmark in
        for _ in benchmark.scaledIterations {
            blackHole(doubleStyle.format(.nan))
            blackHole(doubleStyle.format(.infinity))
            blackHole(doubleStyle.format(-.infinity))
        }
    }

    Benchmark("number-format-multi-locale", configuration: scaling) { benchmark in
        for _ in benchmark.scaledIterations {
            for style in multiLocaleStyles {
                for value in doubles {
                    blackHole(style.format(value))
                }
            }
        }
    }

    let locales = ["en_US", "de_DE", "ar_EG", "hi_IN", "ja_JP"].map { Locale(identifier: $0) }
    let decimal = Decimal(string: "1234567.891")!

    Benchmark("number-format-fresh-styles", configuration: scaling) { benchmark in
        for i in benchmark.scaledIterations {
            let locale = locales[i % locales.count]
            blackHole(FloatingPointFormatStyle<Double>(locale: locale).format(1234567.891))
            blackHole(FloatingPointFormatStyle<Double>(locale: locale).precision(.fractionLength(2)).format(1234567.891))
            blackHole(FloatingPointFormatStyle<Double>(locale: locale).notation(.scientific).format(1234567.891))
            blackHole(FloatingPointFormatStyle<Double>(locale: locale).rounded(rule: .up, increment: 0.25).format(1234567.891))
            blackHole(IntegerFormatStyle<Int>(locale: locale).format(1234567))
            blackHole(IntegerFormatStyle<Int>(locale: locale).sign(strategy: .always()).format(-1234567))
            blackHole(IntegerFormatStyle<Int>(locale: locale).grouping(.never).format(1234567))
            blackHole(Decimal.FormatStyle(locale: locale).precision(.significantDigits(3)).format(decimal))
            blackHole(Decimal.FormatStyle(locale: locale).scale(100).format(decimal))
        }
    }

    Benchmark("number-format-new-configurations", configuration: scaling) { benchmark in
        for i in benchmark.scaledIterations {
            let scale = Double(i % 1000 + 1)
            switch i % 3 {
            case 0: blackHole(FloatingPointFormatStyle<Double>(locale: enUS).scale(scale).format(1234567.891))
            case 1: blackHole(IntegerFormatStyle<Int>(locale: enUS).scale(scale).format(1234567))
            default: blackHole(Decimal.FormatStyle(locale: enUS).scale(scale).format(decimal))
            }
        }
    }
}
