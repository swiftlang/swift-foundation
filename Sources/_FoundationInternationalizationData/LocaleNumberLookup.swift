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

extension _LocaleNumberData : LocaleDataTable {}

/// Everything related to numbers in a locale
package struct LocaleNumbers : Sendable {
    private enum NumberingSystem : Sendable {
        case entry(DataString<_LocaleNumberData>)
        case keyword(String)

        func withUTF8<R>(_ body: (Span<UInt8>) -> R) -> R {
            switch self {
            case .entry(let entry): entry.withUTF8(body)
            case .keyword(let keyword): body(keyword.utf8Span.span)
            }
        }
    }

    private let row: Int
    private let symbolsStart: Int
    package let digits: Digits

    package var minusSign: DataString<_LocaleNumberData> { symbol(.minusSign) }
    package var primaryGroupingSize: Int {
        symbol(.primaryGroupingSize).digitValue ?? 0
    }
    package var secondaryGroupingSize: Int {
        symbol(.secondaryGroupingSize).digitValue ?? 0
    }

    package enum Symbol {
        case decimalSeparator
        case groupingSeparator
        case minusSign
        case plusSign
        case percentSign
        case perMille
        case exponential
        case infinity
        case nan

        var slot: _LocaleNumberData.SymbolSlot {
            switch self {
            case .decimalSeparator: .decimal
            case .groupingSeparator: .group
            case .minusSign: .minusSign
            case .plusSign: .plusSign
            case .percentSign: .percentSign
            case .perMille: .perMille
            case .exponential: .exponential
            case .infinity: .infinity
            case .nan: .nan
            }
        }
    }

    package enum Subpattern {
        case positive
        /// If the pattern has no negative subpattern, the implicit one: the minus sign before the positive subpattern.
        case negative
        case explicitPlus

        var prefixSlot: _LocaleNumberData.SymbolSlot {
            switch self {
            case .positive: .positivePrefix
            case .negative: .negativePrefix
            case .explicitPlus: .explicitPlusPrefix
            }
        }

        var suffixSlot: _LocaleNumberData.SymbolSlot {
            switch self {
            case .positive: .positiveSuffix
            case .negative: .negativeSuffix
            case .explicitPlus: .explicitPlusSuffix
            }
        }
    }

    package func utf8Count(of symbol: Symbol) -> Int {
        self.symbol(symbol.slot).utf8Count
    }

    /// The output needs `utf8Count(of:)` bytes of free capacity.
    package func append(_ symbol: Symbol, to output: inout OutputSpan<UInt8>) {
        self.symbol(symbol.slot).append(to: &output)
    }

    package func prefixAndSuffixUTF8Count(of subpattern: Subpattern) -> Int {
        prefixOrSuffixUTF8Count(of: symbol(subpattern.prefixSlot)) + prefixOrSuffixUTF8Count(of: symbol(subpattern.suffixSlot))
    }

    private func prefixOrSuffixUTF8Count(of text: DataString<_LocaleNumberData>) -> Int {
        text.withUTF8 { utf8 in
            var count = 0
            for i in utf8.indices {
                switch _LocaleNumberData.LocalizedReplacementPlaceholder(rawValue: utf8[i]) {
                case .minusSign: count += utf8Count(of: .minusSign)
                case .plusSign: count += utf8Count(of: .plusSign)
                case .percentSign: count += utf8Count(of: .percentSign)
                case .perMille: count += utf8Count(of: .perMille)
                case nil: count += 1
                }
            }
            return count
        }
    }

    /// Appends the prefix of `subpattern`. Calls `body` with each symbol in the prefix and the symbol's range in `output`, without bidi marks.
    package func appendPrefix(of subpattern: Subpattern, to output: inout OutputSpan<UInt8>, symbolRanges body: (Symbol, Range<Int>) -> Void) {
        appendPrefixOrSuffix(symbol(subpattern.prefixSlot), to: &output, symbolRanges: body)
    }

    /// Appends the suffix of `subpattern`. Calls `body` with each symbol in the suffix and the symbol's range in `output`, without bidi marks.
    package func appendSuffix(of subpattern: Subpattern, to output: inout OutputSpan<UInt8>, symbolRanges body: (Symbol, Range<Int>) -> Void) {
        appendPrefixOrSuffix(symbol(subpattern.suffixSlot), to: &output, symbolRanges: body)
    }

    private func appendPrefixOrSuffix(_ text: DataString<_LocaleNumberData>, to output: inout OutputSpan<UInt8>, symbolRanges body: (Symbol, Range<Int>) -> Void) {
        let bidiMarkLengths = symbol(.bidiMarkLengths)
        text.withUTF8 { utf8 in
            for i in utf8.indices {
                guard let placeholder = _LocaleNumberData.LocalizedReplacementPlaceholder(rawValue: utf8[i]) else {
                    output.append(utf8[i])
                    continue
                }
                let symbol: Symbol = switch placeholder {
                case .minusSign: .minusSign
                case .plusSign: .plusSign
                case .percentSign: .percentSign
                case .perMille: .perMille
                }
                let start = output.count
                self.symbol(symbol.slot).append(to: &output)

                // Leave out bidi marks
                let (leading, trailing) = bidiMarkLengths.isEmpty ? (0, 0) : bidiMarkLengths.withUTF8 { lengths in
                    let index = 2 * Int(placeholder.rawValue - 1)
                    return (Int(lengths[index] &- UInt8(ascii: "0")), Int(lengths[index + 1] &- UInt8(ascii: "0")))
                }
                if start + leading < output.count - trailing {
                    body(symbol, start + leading ..< output.count - trailing)
                }
            }
        }
    }

    package var minimumGroupingDigits: Int {
        Self.string(row: row, position: _LocaleNumberData.systemsStart, slot: _LocaleNumberData.SystemSlot.minimumGroupingDigits.rawValue).digitValue ?? 1
    }

    private func symbol(_ slot: _LocaleNumberData.SymbolSlot) -> DataString<_LocaleNumberData> {
        DataString(entry: _LocaleNumberData.values[symbolsStart + slot.rawValue])
    }

    /// Resolves a locale identifier to the nearest locale in the tables.
    ///
    /// Uses the table's fallback locale if it has one if there is no associated data, else root.
    package init(_ identifier: DataLocaleIdentifier) {
        self.init(identifier, localeIndex: _LocaleIDData.localeIndex(forBaseName: identifier.baseName))
    }

    /// Creates the number data for a locale whose row is already resolved.
    ///
    /// - Parameters:
    ///   - identifier: The locale identifier. Its `numbers` and `rg` keywords choose the numbering system.
    ///   - localeIndex: The index that `_LocaleIDData.localeIndex(forBaseName:)` returns for the identifier's base name.
    package init(_ identifier: DataLocaleIdentifier, localeIndex: Int) {
        let row = Self.row(localeIndex: localeIndex)
        self.row = row
        let system = Self.numberingSystem(identifier, row: row)
        // A row includes an override for each numbering system whose symbols for the locale differ from its Latin (`latn`) symbols. Other numbering systems use the Latin symbols.
        symbolsStart = system.withUTF8 { system in
            let first = Int(_LocaleNumberData.rows[row + _LocaleNumberData.firstOverride])
            for override in first ..< first + Int(_LocaleNumberData.rows[row + _LocaleNumberData.overrideCount]) {
                let overrideSystem = DataString<_LocaleNumberData>(entry: _LocaleNumberData.symbolSystems[Int(_LocaleNumberData.overrides[2 * override])])
                if overrideSystem.compare(system) == 0 {
                    return Int(_LocaleNumberData.overrides[2 * override + 1])
                }
            }
            return Int(_LocaleNumberData.rows[row + _LocaleNumberData.latinSymbolsStart])
        }
        let systemIndex = system.withUTF8 { _LocaleNumberData.search($0, count: _LocaleNumberData.numberingSystemIDs.count, { _LocaleNumberData.numberingSystemIDs[$0] }) }
        if let systemIndex {
            digits = Digits(zero: _LocaleNumberData.numberingSystemZeros[systemIndex])
        } else {
            // Use Latin digits for algorithmic numbering systems, such as roman numerals, and for unknown ones. The table has no digits for them.
            digits = Digits(zero: 0x30)
        }
    }

    /// Returns the start of the locale's row in `rows`.
    private static func row(localeIndex: Int) -> Int {
        Int(_LocaleNumberData.localeRows[localeIndex]) * _LocaleNumberData.rowWidth
    }

    private static func string(row: Int, position: Int, slot: Int) -> DataString<_LocaleNumberData> {
        DataString(entry: _LocaleNumberData.values[Int(_LocaleNumberData.rows[row + position]) + slot])
    }

    private static func numberingSystem(_ identifier: DataLocaleIdentifier, row: Int) -> NumberingSystem {
        let keywords = Keywords(identifier)
        let slot: _LocaleNumberData.SystemSlot
        switch keywords.numbers {
        // `numbers=hanidays` applies only to the date formatter's day field, so other numbers get the default digits.
        case nil, "default", "hanidays": slot = .defaultNumberingSystem
        case "native": slot = .native
        case "traditional": slot = .traditional
        case "finance": slot = .finance
        case let keyword?: return .keyword(keyword)
        }
        // Take the numbering system from the language, script, and region (from `rg`, else the identifier), without other subtags.
        // The symbols come from the full locale.
        let systemRow = keywords.regionalBaseName(identifier.baseName).map { Self.row(localeIndex: _LocaleIDData.localeIndex(forBaseName: $0)) } ?? row
        return .entry(string(row: systemRow, position: _LocaleNumberData.systemsStart, slot: slot.rawValue))
    }
}

extension LocaleNumbers {
    /// A numbering system's digits, which numbers and numeric date fields use.
    package struct Digits : Sendable {
        /// The UTF-8 bytes of the system's digit zero, with the first byte in the lowest 8 bits. For example, Arabic-Indic zero is U+0660, which is `D9 A0` in UTF-8, so `zero` is `0xA0D9`.
        ///
        /// If `digitLength` is 0, the system's digits are text in `irregularDigits`, and `zero` holds the system's index there instead.
        let zero: UInt32
        /// The number of UTF-8 bytes in each digit, such as 1 for `latn` and 2 for `arab`. A value of 0 means that the digits are text in `irregularDigits`.
        let digitLength: Int
        package let maximumUTF8Count: Int

        init(zero: UInt32) {
            if zero & 0x8000_0000 != 0 {
                self.zero = zero & 0x7FFF_FFFF
                digitLength = 0
                var maximum = 0
                for digit in 0 ..< 10 {
                    maximum = max(maximum, DataString<_LocaleNumberData>(entry: _LocaleNumberData.irregularDigits[Int(zero & 0x7FFF_FFFF) * 10 + digit]).utf8Count)
                }
                maximumUTF8Count = maximum
            } else {
                var utf8: UInt32 = 0
                var length = 0
                UTF8.encode(Unicode.Scalar(zero)!) {
                    utf8 |= UInt32($0) << (8 * length)
                    length += 1
                }
                self.zero = utf8
                digitLength = length
                maximumUTF8Count = length
            }
        }

        package func utf8Count(ofDigit digit: Int) -> Int {
            digitLength != 0 ? digitLength : irregularDigit(digit).utf8Count
        }

        private func irregularDigit(_ digit: Int) -> DataString<_LocaleNumberData> {
            DataString(entry: _LocaleNumberData.irregularDigits[Int(zero) * 10 + digit])
        }

        /// Precondition: The output needs `utf8Count(ofDigit:)` bytes of free capacity.
        package func appendDigit(_ digit: Int, to output: inout OutputRawSpan) {
            guard digitLength != 0 else {
                irregularDigit(digit).append(to: &output)
                return
            }
            // Unroll the loop and use wrapping arithmetic, because a loop with overflow checks is slower.
            let utf8 = zero &+ UInt32(truncatingIfNeeded: digit) &<< (UInt32(truncatingIfNeeded: digitLength &- 1) &* 8)
            output.append(UInt8(truncatingIfNeeded: utf8))
            if digitLength > 1 { output.append(UInt8(truncatingIfNeeded: utf8 &>> 8)) }
            if digitLength > 2 { output.append(UInt8(truncatingIfNeeded: utf8 &>> 16)) }
            if digitLength > 3 { output.append(UInt8(truncatingIfNeeded: utf8 &>> 24)) }
        }

        /// Precondition: The output needs `utf8Count(ofDigit:)` bytes of free capacity.
        package func appendDigit(_ digit: Int, to output: inout OutputSpan<UInt8>) {
            guard digitLength != 0 else {
                irregularDigit(digit).append(to: &output)
                return
            }
            let utf8 = zero &+ UInt32(truncatingIfNeeded: digit) &<< (UInt32(truncatingIfNeeded: digitLength &- 1) &* 8)
            output.append(UInt8(truncatingIfNeeded: utf8))
            if digitLength > 1 { output.append(UInt8(truncatingIfNeeded: utf8 &>> 8)) }
            if digitLength > 2 { output.append(UInt8(truncatingIfNeeded: utf8 &>> 16)) }
            if digitLength > 3 { output.append(UInt8(truncatingIfNeeded: utf8 &>> 24)) }
        }

        package var hasASCIIDigits: Bool {
            digitLength == 1 && zero == 0x30
        }
    }
}

/// The `numbers` and `rg` keywords of a locale identifier.
struct Keywords {
    var numbers: String?
    var region: String?

    init(_ identifier: DataLocaleIdentifier) {
        numbers = identifier.numbers
        // Only the first two letters of a subdivision such as "sazzzz" or "usca" matter
        guard let value = identifier.regionOverride?.utf8, value.count >= 3 else { return }
        let first = value[value.startIndex] & ~0x20
        let second = value[value.index(after: value.startIndex)] & ~0x20
        let letters = UInt8(ascii: "A") ... UInt8(ascii: "Z")
        guard letters.contains(first) && letters.contains(second) else { return }
        let bit = Int(first - UInt8(ascii: "A")) * 26 + Int(second - UInt8(ascii: "A"))
        if _LocaleNumberData.validRegions[bit / 32] & (1 << (bit % 32)) != 0 {
            region = String(decoding: [first, second], as: UTF8.self)
        }
    }

    /// Returns the language and script of `baseName`, with the `rg` region if there is one, else the identifier's own region.
    /// Returns nil when the result equals `baseName`.
    func regionalBaseName(_ baseName: String) -> String? {
        let utf8 = baseName.utf8
        var end = utf8.firstIndex(of: UInt8(ascii: "_")) ?? utf8.endIndex
        if end < utf8.endIndex {
            let start = utf8.index(after: end)
            let subtagEnd = utf8[start...].firstIndex(of: UInt8(ascii: "_")) ?? utf8.endIndex
            if utf8.distance(from: start, to: subtagEnd) == 4 {
                end = subtagEnd
            }
            if end < utf8.endIndex {
                let start = utf8.index(after: end)
                let subtagEnd = utf8[start...].firstIndex(of: UInt8(ascii: "_")) ?? utf8.endIndex
                let count = utf8.distance(from: start, to: subtagEnd)
                if region == nil, count == 2 || count == 3, utf8[start ..< subtagEnd].allSatisfy({ ($0 >= UInt8(ascii: "A") && $0 <= UInt8(ascii: "Z")) || ($0 >= UInt8(ascii: "0") && $0 <= UInt8(ascii: "9")) }) {
                    end = subtagEnd
                }
            }
        }
        if let region {
            var result = String(baseName[..<end])
            result += "_"
            result += region
            return result == baseName ? nil : result
        }
        return end == utf8.endIndex ? nil : String(baseName[..<end])
    }
}
