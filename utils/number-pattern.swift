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

// Parses CLDR number patterns for utils/update-locale-number-data-impl.swift

/// The parts of a UTS #35 number pattern that `LocaleNumberData.json` holds.
struct NumberPattern : Hashable {
    enum PrefixSuffixPart : Hashable {
        case literal([UInt8])
        case symbol(LocalizedReplacementPlaceholder)
        case currency

        /// Returns nil if `parts` has a currency sign.
        static func textWithPlaceholders(_ parts: [PrefixSuffixPart]) -> String? {
            var bytes: [UInt8] = []
            for part in parts {
                switch part {
                case .literal(let literal):
                    precondition(!literal.contains { LocalizedReplacementPlaceholder(rawValue: $0) != nil }, "prefix or suffix text contains a placeholder character")
                    bytes += literal
                case .symbol(let symbol):
                    bytes.append(symbol.rawValue)
                case .currency:
                    // TODO: Store the currency sign when we get to implement the currency formatting
                    return nil
                }
            }
            return String(decoding: bytes, as: UTF8.self)
        }
    }

    struct Subpattern : Hashable {
        var prefix: [PrefixSuffixPart] = []
        var suffix: [PrefixSuffixPart] = []

        var prefixAndSuffixWithPlaceholders: (prefix: String, suffix: String)? {
            guard let prefix = PrefixSuffixPart.textWithPlaceholders(prefix), let suffix = PrefixSuffixPart.textWithPlaceholders(suffix) else { return nil }
            return (prefix, suffix)
        }
    }

    var positive = Subpattern()
    var explicitNegative: Subpattern?

    var primaryGrouping = 0
    var secondaryGrouping = 0
    var hasPadding = false

    var negative: Subpattern {
        explicitNegative ?? Subpattern(prefix: [.symbol(.minusSign)] + positive.prefix, suffix: positive.suffix)
    }

    /// The explicit plus format, for a positive number written with its sign.
    var explicitPlus: Subpattern {
        if positive.prefix.contains(.symbol(.plusSign)) || positive.suffix.contains(.symbol(.plusSign)) {
            return positive
        }
        if let explicitNegative, explicitNegative.prefix.contains(.symbol(.minusSign)) || explicitNegative.suffix.contains(.symbol(.minusSign)) {
            return Subpattern(
                prefix: explicitNegative.prefix.map { $0 == .symbol(.minusSign) ? .symbol(.plusSign) : $0 },
                suffix: explicitNegative.suffix.map { $0 == .symbol(.minusSign) ? .symbol(.plusSign) : $0 }
            )
        }
        return Subpattern(prefix: [.symbol(.plusSign)] + positive.prefix, suffix: positive.suffix)
    }

    init() {}

    init?(_ pattern: String) {
        var parser = NumberPatternParser(pattern)
        guard parser.parse(into: &self) else { return nil }
    }
}

// MARK: - Parser

struct NumberPatternParser {
    let text: String
    var index: String.Index

    init(_ text: String) {
        self.text = text
        index = text.utf8.startIndex
    }

    var current: UInt8? { index < text.utf8.endIndex ? text.utf8[index] : nil }

    var next: UInt8? {
        guard index < text.utf8.endIndex else { return nil }
        let after = text.utf8.index(after: index)
        return after < text.utf8.endIndex ? text.utf8[after] : nil
    }

    mutating func advance() {
        text.utf8.formIndex(after: &index)
    }

    mutating func skip(_ expected: String) -> Bool {
        guard text.utf8[index...].starts(with: expected.utf8) else { return false }
        index = text.utf8.index(index, offsetBy: expected.utf8.count)
        return true
    }

    mutating func parse(into pattern: inout NumberPattern) -> Bool {
        guard parseSubpattern(into: &pattern, isPositive: true) else { return false }
        if current == UInt8(ascii: ";") {
            advance() // advance past the open parenthesis
            // UTS #35: trailing semicolons are ignored, so "0.00;" is "0.00".
            if current == nil { return true }
            guard parseSubpattern(into: &pattern, isPositive: false) else { return false }
        }
        return current == nil
    }

    mutating func parseSubpattern(into pattern: inout NumberPattern, isPositive: Bool) -> Bool {
        var hasPadding = false
        func readPadding() -> Bool {
            guard current == UInt8(ascii: "*") else { return true }
            // Only one pad specification, and only in the positive subpattern.
            guard isPositive, !hasPadding, next != nil else { return false }
            hasPadding = true
            advance()
            text.unicodeScalars.formIndex(after: &index)
            return true
        }

        guard readPadding() else { return false }
        guard let prefix = parsePrefixOrSuffix() else { return false }
        guard readPadding() else { return false }
        var number = NumberPattern()
        guard parseNumber(into: &number) else { return false }
        guard readPadding() else { return false }
        guard let suffix = parsePrefixOrSuffix() else { return false }
        guard readPadding() else { return false }

        let subpattern = NumberPattern.Subpattern(prefix: prefix, suffix: suffix)
        if isPositive {
            number.positive = subpattern
            number.hasPadding = hasPadding
            pattern = number
        } else {
            pattern.explicitNegative = subpattern
        }
        return true
    }

    /// Reads a prefix or suffix up to the number, a `*`, or a `;`.
    /// Returns nil if there is an unclosed quote.
    mutating func parsePrefixOrSuffix() -> [NumberPattern.PrefixSuffixPart]? {
        var parts: [NumberPattern.PrefixSuffixPart] = []
        var literal: [UInt8] = []
        func flush() {
            if !literal.isEmpty {
                parts.append(.literal(literal))
                literal = []
            }
        }
        while let byte = current {
            if byte == UInt8(ascii: "'") {
                // Two quotes are a literal quote, inside quoted text or not.
                if next == UInt8(ascii: "'") {
                    literal.append(UInt8(ascii: "'"))
                    advance()
                    advance()
                    continue
                }
                advance()
                while true {
                    guard let quoted = current else { return nil }
                    advance()
                    if quoted == UInt8(ascii: "'") {
                        guard current == UInt8(ascii: "'") else { break }
                        advance()
                    }
                    literal.append(quoted)
                }
                continue
            }
            if skip("\u{2030}") { // Skip special character ‰
                flush()
                parts.append(.symbol(.perMille))
                continue
            }
            if skip("\u{00A4}") { // Skip special character ¤
                flush()
                while skip("\u{00A4}") {}
                parts.append(.currency)
                continue
            }
            switch byte {
            case UInt8(ascii: "#"), UInt8(ascii: "@"), UInt8(ascii: ","), UInt8(ascii: "."), UInt8(ascii: ";"), UInt8(ascii: "*"), UInt8(ascii: "0") ... UInt8(ascii: "9"):
                flush()
                return parts
            case UInt8(ascii: "-"):
                flush()
                parts.append(.symbol(.minusSign))
                advance()
            case UInt8(ascii: "+"):
                flush()
                parts.append(.symbol(.plusSign))
                advance()
            case UInt8(ascii: "%"):
                flush()
                parts.append(.symbol(.percentSign))
                advance()
            default:
                literal.append(byte)
                advance()
            }
        }
        flush()
        return parts
    }

    mutating func parseNumber(into pattern: inout NumberPattern) -> Bool {
        var groups = [0]
        var sawSeparator = false
        var zeros = 0, hashes = 0, ats = 0, hashesAfterAt = 0
        integer: while let byte = current {
            switch byte {
            case UInt8(ascii: ","):
                guard groups[0] > 0 || !sawSeparator else { return false }
                groups.insert(0, at: 0)
                sawSeparator = true
            case UInt8(ascii: "#"):
                if ats > 0 {
                    hashesAfterAt += 1
                } else {
                    guard zeros == 0 else { return false }
                    hashes += 1
                }
                groups[0] += 1
            case UInt8(ascii: "@"):
                guard zeros == 0 && hashesAfterAt == 0 else { return false }
                ats += 1
                groups[0] += 1
            case UInt8(ascii: "0") ... UInt8(ascii: "9"):
                guard ats == 0 else { return false }
                zeros += 1
                groups[0] += 1
            default:
                break integer
            }
            advance()
        }
        guard zeros + hashes + ats > 0 || current == UInt8(ascii: ".") else { return false }
        guard !sawSeparator || groups[0] > 0 else { return false }
        if sawSeparator {
            pattern.primaryGrouping = groups[0]
            pattern.secondaryGrouping = groups.count > 2 && groups[1] > 0 ? groups[1] : groups[0]
        }

        if current == UInt8(ascii: ".") {
            // UTS #35 doesn't allow significant digits with a fraction.
            guard ats == 0 else { return false }
            advance()
            var fractionHashes = 0
            fraction: while let byte = current {
                switch byte {
                case UInt8(ascii: "0") ... UInt8(ascii: "9"):
                    guard fractionHashes == 0 else { return false }
                case UInt8(ascii: "#"):
                    fractionHashes += 1
                default:
                    break fraction
                }
                advance()
            }
        }

        if current == UInt8(ascii: "E") {
            advance()
            if current == UInt8(ascii: "+") {
                advance()
            }
            var digits = 0
            while current == UInt8(ascii: "0") {
                digits += 1
                advance()
            }
            guard digits > 0 else { return false }
        }
        return true
    }
}
