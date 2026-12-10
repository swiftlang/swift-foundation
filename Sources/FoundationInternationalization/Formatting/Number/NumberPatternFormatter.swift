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

#if ICU

#if canImport(FoundationEssentials)
import FoundationEssentials
#endif

#if canImport(_FoundationInternationalizationData)
internal import _FoundationInternationalizationData
#endif

internal import Synchronization

internal func foundation_number_format_feature_enabled() -> Bool {
    #if FOUNDATION_FRAMEWORK
    // FIXME: Return `_foundation_number_format_feature_enabled()` from `_ForSwiftFoundation` once Foundation adds the `SwiftNumberFormat` feature flag
    return false
    #else
    return false
    #endif
}

/// Formats numbers with the locale's CLDR symbols and decimal pattern.
// TODO: Currently only standard and scientific notation. For compact notation, the whole output is `compactName_NOTATION_IS_UNSUPPORTED`.
final class NumberPatternFormatter : Sendable {
    typealias Configuration = NumberFormatStyleConfiguration

    let localeNumbers: LocaleNumbers

    let primaryGroupingSize: Int
    let secondaryGroupingSize: Int
    let minimumGroupingDigits: Int

    // Resolved as `ICUNumberFormatter` does. A nil maximum means no limit.
    let integerLength: (minimum: Int, maximum: Int?)
    let minimumFractionDigits: Int
    let minimumSignificantDigits: Int?

    enum Rounding {
        case increment(Decimal)
        case significantDigits(maximum: Int)
        case fractionDigits(maximum: Int)
        case none
    }
    let rounding: Rounding
    let roundingRule: FloatingPointRoundingRule

    let scale: Decimal
    let signDisplay: Configuration.SignDisplayStrategy
    let alwaysShowsDecimalSeparator: Bool
    let notation: Configuration.Notation.Option

    init(collection: Configuration.Collection, localeIdentifier: String) {
        localeNumbers = LocaleNumbers(DataLocaleIdentifier(localeIdentifier))
        if collection.group?.option == .hidden {
            primaryGroupingSize = 0
            secondaryGroupingSize = 0
        } else {
            primaryGroupingSize = localeNumbers.primaryGroupingSize
            secondaryGroupingSize = localeNumbers.secondaryGroupingSize
        }
        minimumGroupingDigits = localeNumbers.minimumGroupingDigits

        var integerLength: (minimum: Int, maximum: Int?) = (1, nil)
        var fractionLength: (minimum: Int, maximum: Int?) = (0, 6)
        var significantDigits: (minimum: Int, maximum: Int?)?
        var minimumFraction: Int?
        switch collection.precision?.option {
        case nil:
            break
        case .significantDigits(let minimum, let maximum):
            significantDigits = (minimum, maximum)
        case .integerAndFractionalLength(let minInt, let maxInt, let minFraction, let maxFraction):
            if minInt != nil || maxInt != nil {
                let minimum = minInt ?? 0
                if maxInt == 0 && minimum == 0 {
                    integerLength = (0, nil)
                } else if let maxInt, maxInt < minimum {
                } else {
                    integerLength = (minimum, maxInt)
                }
            }
            if minFraction != nil || maxFraction != nil {
                if let maxFraction, maxFraction < (minFraction ?? 0) {
                } else {
                    fractionLength = (maxFraction == 0 ? 0 : minFraction ?? 0, maxFraction)
                }
            }
            minimumFraction = minFraction
        }

        let increment: Decimal?
        switch collection.roundingIncrement {
        // Ignore increments of 0 or less, as the ICU skeleton does.
        case .integer(let value)?:
            increment = value > 0 ? Decimal(value) : nil
        case .floatingPoint(let value)?:
            increment = value > 0 ? Decimal(value) : nil
        case nil:
            increment = nil
        }
        if let increment {
            // A rounding increment replaces the significant digits and the maximum fraction length.
            let incrementFractionDigits = max(0, -FormatterNumber(increment).exponent)
            significantDigits = nil
            fractionLength = (max(minimumFraction ?? 0, incrementFractionDigits), nil)
        }
        self.integerLength = integerLength
        minimumFractionDigits = fractionLength.minimum
        minimumSignificantDigits = significantDigits?.minimum
        if let increment {
            rounding = .increment(increment)
        } else if let significantDigits {
            if let maximum = significantDigits.maximum {
                rounding = .significantDigits(maximum: maximum)
            } else {
                rounding = .none
            }
        } else if let maximum = fractionLength.maximum {
            rounding = .fractionDigits(maximum: maximum)
        } else {
            rounding = .none
        }
        roundingRule = collection.rounding ?? .toNearestOrEven

        scale = collection.scale.map { Decimal($0) } ?? 1
        signDisplay = collection.signDisplayStrategy ?? .automatic
        alwaysShowsDecimalSeparator = collection.decimalSeparatorStrategy?.option == .always
        notation = collection.notation?.option ?? .automatic
        
    }

    fileprivate struct Key : Hashable {
        let collection: Configuration.Collection
        let localeIdentifier: String
    }

    // TODO: Revisit whether the formatter needs this cache. Creating a formatter now only reads the locale's data and resolves the style's settings.
    fileprivate static let cache = Mutex<[Key: NumberPatternFormatter]>([:])

    static func cachedFormatter(for collection: Configuration.Collection, localeIdentifier: String) -> NumberPatternFormatter {
        let key = Key(collection: collection, localeIdentifier: localeIdentifier)
        if let existing = cache.withLock({ $0[key] }) {
            return existing
        }
        let formatter = NumberPatternFormatter(collection: collection, localeIdentifier: localeIdentifier)
        return cache.withLock {
            if let existing = $0[key] {
                return existing
            }
            if $0.count > 100 {
                $0.removeAll()
            }
            $0[key] = formatter
            return formatter
        }
    }

    struct AttributedRuns {
        var runs: [(count: Int, attributes: AttributeContainer)] = []
        var end = 0

        init() {
            runs.reserveCapacity(24)
        }

        mutating func record(_ range: Range<Int>, part: AttributeScopes.FoundationAttributes.NumberFormatAttributes.NumberPartAttribute.NumberPart? = nil, symbol: AttributeScopes.FoundationAttributes.NumberFormatAttributes.SymbolAttribute.Symbol? = nil) {
            guard !range.isEmpty else { return }
            var attributes = AttributeContainer()
            attributes.numberPart = part
            attributes.numberSymbol = symbol
            runs.append((range.lowerBound - end, AttributeContainer()))
            runs.append((range.count, attributes))
            end = range.upperBound
        }

        mutating func finish(at byteCount: Int) {
            runs.append((byteCount - end, AttributeContainer()))
            end = byteCount
        }
    }

    // MARK: - Formatting each type

    func format(_ value: Double, recordsAttributes: Bool) -> (string: String, attributedString: AttributedString?) {
        if value.isNaN {
            return formatNaNOrInfinity(.nan, sign: value.sign, recordsAttributes: recordsAttributes)
        }
        if value.isInfinite {
            return formatNaNOrInfinity(.infinity, sign: value.sign, recordsAttributes: recordsAttributes)
        }
        return formatFinite(FormatterNumber(value), recordsAttributes: recordsAttributes)
    }

    func format(_ value: Decimal, recordsAttributes: Bool) -> (string: String, attributedString: AttributedString?) {
        if value.isNaN {
            return formatNaNOrInfinity(.nan, sign: .plus, recordsAttributes: recordsAttributes)
        }
        return formatFinite(FormatterNumber(value), recordsAttributes: recordsAttributes)
    }

    func format<Integer: BinaryInteger>(_ value: Integer, recordsAttributes: Bool) -> (string: String, attributedString: AttributedString?) {
        guard let number = FormatterNumber(value) else {
            return formatNaNOrInfinity(.nan, sign: .plus, recordsAttributes: recordsAttributes)
        }
        return formatFinite(number, recordsAttributes: recordsAttributes)
    }

    // MARK: - Formatting the value

    func formatNaNOrInfinity(_ symbol: LocaleNumbers.Symbol, sign: FloatingPointSign, recordsAttributes: Bool) -> (string: String, attributedString: AttributedString?) {
        guard symbol == .nan || symbol == .infinity else {
            preconditionFailure("Programmer error: invalid input")
        }

        if notation == .compactName {
            return compactPlaceholder(recordsAttributes: recordsAttributes)
        }
        var runs: AttributedRuns? = recordsAttributes ? AttributedRuns() : nil
        // NaN counts as zero with the sign of the NaN, as in ICU. So -NaN shows the minus sign only if -0 shows it.
        let subpattern = subpattern(sign: sign, isZero: symbol == .nan)
        let capacity = localeNumbers.prefixAndSuffixUTF8Count(of: subpattern) + localeNumbers.utf8Count(of: symbol)
        let string = String(unsafeUninitializedCapacity: capacity) { buffer in
            var output = OutputSpan(buffer: buffer, initializedCount: 0)
            writePrefix(of: subpattern, into: &output, runs: &runs)

            let start = output.count
            localeNumbers.append(symbol, to: &output)

            runs?.record(start ..< output.count, part: .integer)
            writeSuffix(of: subpattern, into: &output, runs: &runs)
            runs?.finish(at: output.count)

            return output.finalize(for: buffer)
        }
        return (string, runs.map { AttributedString(string, utf8Runs: $0.runs) })
    }

    func formatFinite(_ number: FormatterNumber, recordsAttributes: Bool) -> (string: String, attributedString: AttributedString?) {

        var runs: AttributedRuns? = recordsAttributes ? AttributedRuns() : nil
        var number = number

        // Scale
        number.multiply(by: scale)

        // Rounding
        let exponent: Int?
        var digits = Bytes()
        switch notation {
        case .scientific, .printfScientific:
            var significandExponent = number.scientificExponent
            number.shift(by: -significandExponent)
            round(&number)

            // Round again if rounding carries into a new digit
            if number.scientificExponent > 0 {
                significandExponent += 1
                number.shift(by: -1)
                round(&number)
            }

            exponent = significandExponent
            if !number.isZero {
                number.appendDigits(to: &digits)
            }
        case .compactName:
            return compactPlaceholder(recordsAttributes: recordsAttributes)
        case .automatic, .compactName:
            round(&number)
            exponent = nil
            if !number.isZero {
                number.appendDigits(to: &digits)
                // There is a maximum digits set, but the number has more integer digits than the maximum.
                if let maximum = integerLength.maximum, number.scientificExponent >= maximum {
                    // drop the integer digits above the maximum
                    digits.removeSubrange(0 ..< min(number.scientificExponent - maximum + 1, digits.count))

                    // drop the leading zeros
                    var leadingZeros = 0
                    while leadingZeros < digits.count && digits.span[leadingZeros] == 0 {
                        leadingZeros += 1
                    }
                    digits.removeSubrange(0 ..< leadingZeros)
                }
            }
        }

        // Decide how many digits to show

        let minimumFraction: Int
        if let minimumSignificantDigits {
            // Show zeros after the last digit until there are the minimum significant digits.
            minimumFraction = max(0, minimumSignificantDigits - number.scientificExponent - 1)
        } else {
            minimumFraction = minimumFractionDigits
        }

        let fractionCount: Int
        let integerCount: Int
        if digits.isEmpty {
            fractionCount = minimumFraction
            // Show a 0 rather than nothing.
            integerCount = integerLength.minimum == 0 && minimumFraction == 0 ? 1 : integerLength.minimum
        } else {
            fractionCount = max(minimumFraction, -number.exponent)
            integerCount = max(integerLength.minimum, number.exponent + digits.count)
        }

        let subpattern = subpattern(sign: number.sign, isZero: number.isZero)
        let digitSize = localeNumbers.digits.maximumUTF8Count
        var capacity = localeNumbers.prefixAndSuffixUTF8Count(of: subpattern) + integerCount * (digitSize + localeNumbers.utf8Count(of: .groupingSeparator)) + localeNumbers.utf8Count(of: .decimalSeparator) + fractionCount * digitSize
        if let exponent {
            capacity += localeNumbers.utf8Count(of: .exponential) + max(localeNumbers.utf8Count(of: .minusSign), localeNumbers.utf8Count(of: .plusSign)) + max(exponentFormat.minimumDigits, Self.decimalDigitCount(exponent.magnitude)) * digitSize
        }

        // Write
        let string = String(unsafeUninitializedCapacity: capacity) { buffer in
            var output = OutputSpan(buffer: buffer, initializedCount: 0)
            writePrefix(of: subpattern, into: &output, runs: &runs)

            var digitIndex = number.exponent + digits.count - integerCount
            func nextDigit() -> Int {
                // negative index is for the padding
                defer { digitIndex += 1 }
                return digitIndex >= 0 && digitIndex < digits.count ? Int(digits.span[digitIndex]) : 0
            }

            // First append the ingeter part
            var runStart = output.count
            for power in stride(from: integerCount - 1, through: 0, by: -1) {
                localeNumbers.digits.appendDigit(nextDigit(), to: &output)

                // append grouping separator if it's allowed
                if primaryGroupingSize > 0 && secondaryGroupingSize > 0 && power >= primaryGroupingSize && integerCount - primaryGroupingSize >= minimumGroupingDigits && (power - primaryGroupingSize) % secondaryGroupingSize == 0 {
                    runs?.record(runStart ..< output.count, part: .integer)

                    let separatorStart = output.count
                    localeNumbers.append(.groupingSeparator, to: &output)
                    runs?.record(separatorStart ..< output.count, part: .integer, symbol: .groupingSeparator)

                    runStart = output.count
                }
            }
            runs?.record(runStart ..< output.count, part: .integer)

            // Then decimal separator
            if fractionCount > 0 || alwaysShowsDecimalSeparator {
                let separatorStart = output.count
                localeNumbers.append(.decimalSeparator, to: &output)
                runs?.record(separatorStart ..< output.count, symbol: .decimalSeparator)
            }

            // Then fractional
            let fractionStart = output.count
            for _ in 0 ..< fractionCount {
                localeNumbers.digits.appendDigit(nextDigit(), to: &output)
            }
            runs?.record(fractionStart ..< output.count, part: .fraction)

            // Then scientific
            if let exponent {
                localeNumbers.append(.exponential, to: &output)
                if exponent < 0 {
                    localeNumbers.append(.minusSign, to: &output)
                } else if exponentFormat.showsPlusSign {
                    localeNumbers.append(.plusSign, to: &output)
                }
                let magnitude = exponent.magnitude
                let digitCount = Self.decimalDigitCount(magnitude)
                for _ in digitCount ..< max(exponentFormat.minimumDigits, digitCount) {
                    localeNumbers.digits.appendDigit(0, to: &output)
                }
                var divisor: UInt = 1
                for _ in 1 ..< digitCount {
                    divisor &*= 10
                }
                while divisor > 0 {
                    localeNumbers.digits.appendDigit(Int(magnitude / divisor % 10), to: &output)
                    divisor /= 10
                }
            }

            writeSuffix(of: subpattern, into: &output, runs: &runs)
            runs?.finish(at: output.count)
            return output.finalize(for: buffer)
        }

        return (string, runs.map { AttributedString(string, utf8Runs: $0.runs) })
    }

    // FIXME: Support compact notation before the Swift path becomes the default.
    private func compactPlaceholder(recordsAttributes: Bool) -> (string: String, attributedString: AttributedString?) {
        let placeholder = "compactName_NOTATION_IS_UNSUPPORTED"
        return (placeholder, recordsAttributes ? AttributedString(placeholder) : nil)
    }

    private func writePrefix(of subpattern: LocaleNumbers.Subpattern, into output: inout OutputSpan<UInt8>, runs: inout AttributedRuns?) {
        localeNumbers.appendPrefix(of: subpattern, to: &output) { symbol, range in
            if symbol == .minusSign || symbol == .plusSign {
                runs?.record(range, symbol: .sign)
            }
        }
    }

    private func writeSuffix(of subpattern: LocaleNumbers.Subpattern, into output: inout OutputSpan<UInt8>, runs: inout AttributedRuns?) {
        localeNumbers.appendSuffix(of: subpattern, to: &output) { symbol, range in
            if symbol == .minusSign || symbol == .plusSign {
                runs?.record(range, symbol: .sign)
            }
        }
    }

    func round(_ number: inout FormatterNumber) {
        switch rounding {
        case .increment(let increment):
            number.round(toIncrement: increment, rule: roundingRule)
        case .significantDigits(let maximum):
            number.round(toPowerOfTen: number.scientificExponent - maximum + 1, rule: roundingRule)
        case .fractionDigits(let maximum):
            number.round(toPowerOfTen: -maximum, rule: roundingRule)
        case .none:
            break
        }
    }

    func subpattern(sign: FloatingPointSign, isZero: Bool) -> LocaleNumbers.Subpattern {
        if signDisplay == .always() {
            return sign == .minus ? .negative : .explicitPlus
        } else if signDisplay == .always(includingZero: false) {
            return isZero ? .positive : sign == .minus ? .negative : .explicitPlus
        } else if signDisplay == .automatic {
            return sign == .minus ? .negative : .positive
        } else {
            // signDisplay == `.never`
            return .positive
        }
    }

    // MARK: - Writing

    var exponentFormat: (minimumDigits: Int, showsPlusSign: Bool) {
        notation == .printfScientific ? (2, true) : (1, false)
    }

    static func decimalDigitCount(_ value: UInt) -> Int {
        var count = 1
        var remaining = value
        while remaining >= 10 {
            remaining /= 10
            count += 1
        }
        return count
    }

    // Represent a value of is (−1)^sign × coefficient × 10^exponent.
    struct FormatterNumber {

        // We use a separate `sign` in additional to `coefficient` to account for negative zero, which isn't supported by Decimal
        private(set) var sign: FloatingPointSign

        private var coefficient: Decimal // always a whole number

        // We need a separate exponent for the range that representable by `Double` but not by `Decimal`
        // For a nonzero value v, the largest integer L such that v is a whole-number multiple of 10^L
        // i.e. L = max { L ∈ ℤ : v / 10^L ∈ ℤ }
        // example: 1.5 = 15 * 10^-1; L = -1
        private(set) var exponent: Int

        init(_ value: Double) {
            // Read the shortest digits that convert back to `value` from `description`, because ICU formats a double from those digits. For example, 0.1 is "1" times 10 to the power -1, not 0.1000000000000000055511151231257827. `Decimal(Double)` doesn't give the shortest digits, and no public API gives them without creating a string.
            // There are at most 17 digits, so they fit in `UInt64`.
            var digits: UInt64 = 0
            var exponent = 0
            var seenPoint = false
            var utf8 = value.magnitude.description.utf8[...]
            while let byte = utf8.popFirst() {
                if byte == UInt8(ascii: ".") {
                    seenPoint = true
                } else if byte == UInt8(ascii: "e") {
                    exponent += Int(String(Substring(utf8)))!
                    break
                } else {
                    digits = digits * 10 + UInt64(byte - UInt8(ascii: "0"))
                    if seenPoint {
                        exponent -= 1
                    }
                }
            }
            self.init(sign: value.sign, value: Decimal(digits), exponent: exponent)
        }

        init(_ value: Decimal) {
            self.init(sign: value < 0 ? .minus : .plus, value: value, exponent: 0)
        }

        /// Returns nil if `Decimal` can't hold `value`.
        init?<Integer: BinaryInteger>(_ value: Integer) {
            // FIXME: `Decimal` can't hold integers of 2^128 or more exactly, so those lose digits.
            guard let decimal = Decimal(exactly: value) ?? Decimal(string: value.numericStringRepresentation) else {
                return nil
            }
            self.init(sign: value < 0 ? .minus : .plus, value: decimal, exponent: 0)
        }

        init(sign: FloatingPointSign, value: Decimal, exponent: Int) {
            var digits = value.significand
            // Compacting removes trailing zeros from a Decimal's significand and raises the exponent to match it
            // We need this behavior for formatting so we can calculate the number of fractional digits to show
            digits.compact()

            self.sign = sign
            coefficient = digits.significand
            self.exponent = exponent + value.exponent + digits.exponent
        }

        var isZero: Bool {
            coefficient == 0
        }

        var scientificExponent: Int {
            isZero ? 0 : digitCount - 1 + exponent
        }

        var digitCount: Int {
            coefficient._withSignificandASCIIDigits { $0.count }
        }

        mutating func multiply(by scale: Decimal) {
            let product = coefficient * scale
            if product < 0 {
                sign = sign == .minus ? .plus : .minus
            }
            self = FormatterNumber(sign: sign, value: product, exponent: exponent)
        }

        mutating func shift(by places: Int) {
            exponent += places
        }

        mutating func round(toPowerOfTen power: Int, rule: FloatingPointRoundingRule) {
            guard !isZero else {
                return
            }

            let places = power - exponent
            guard places > 0 else {
                return
            }

            let mode: Decimal.RoundingMode = switch rule {
            case .toNearestOrEven: .bankers
            case .toNearestOrAwayFromZero: .plain
            case .up: sign == .minus ? .down : .up
            case .down: sign == .minus ? .up : .down
            case .towardZero: .down
            case .awayFromZero: .up
            @unknown default: .bankers
            }

            if places > digitCount {
                // A non-negative n where n < 10^(power - 1) rounds to 0, or to 10^power when rounding away from zero.
                // Knowing that we can add a shortcut here, also bypassing the overflowing risk in `coefficient._round`
                self = FormatterNumber(sign: sign, value: mode == .up ? 1 : 0, exponent: power)
            } else {
                self = FormatterNumber(sign: sign, value: (try? coefficient._round(scale: -places, roundingMode: mode)) ?? coefficient, exponent: exponent)
            }
        }

        mutating func round(toIncrement increment: Decimal, rule: FloatingPointRoundingRule) {
            var steps = FormatterNumber(sign: sign, value: coefficient / increment, exponent: exponent)
            steps.round(toPowerOfTen: 0, rule: rule)
            self = FormatterNumber(sign: sign, value: steps.coefficient * increment, exponent: steps.exponent)
        }

        func appendDigits(to output: inout Bytes) {
            coefficient._withSignificandASCIIDigits { digits in
                for i in 0 ..< digits.count {
                    output.append(digits[i] - UInt8(ascii: "0"))
                }
            }
        }
    }
}

#endif // ICU
