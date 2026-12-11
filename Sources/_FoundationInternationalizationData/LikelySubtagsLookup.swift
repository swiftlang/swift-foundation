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

/// A language, a script and a region of a locale identifier, as the numbers that the likely subtags tables use.
/// See more at `_LikelySubtagsData`.
package struct EncodedLocaleSubtags: Equatable, Sendable {
    package var language: Language
    package var script: Script?
    package var region: Region?

    package init(language: Language, script: Script?, region: Region?) {
        self.language = language
        self.script = script
        self.region = region
    }

    /// Creates the subtags to look up likely subtags for. Returns `nil` if there is nothing to look up, for example for "root", or if a subtag is not valid.
    package init?(language: Span<UInt8>?, script: Span<UInt8>?, region: Span<UInt8>?) {
        self.init(language: .undetermined, script: nil, region: nil)
        if let script {
            guard let encoded = Script(script) else { return nil }
            if encoded != .unknown {
                self.script = encoded
            }
        }
        if let region {
            guard let encoded = Region(region) else { return nil }
            if encoded != .unknown {
                self.region = encoded
            }
        }
        if let language {
            if language.count == 4 {
                guard script == nil, let encoded = Script(language), encoded != .root else { return nil }
                self.script = encoded
            } else {
                guard let encoded = Language(language) else { return nil }
                self.language = encoded
            }
        }
    }

    /// The base of an encoded script or region.
    fileprivate static let encodedScriptRegionBase = 26
    /// The base of an encoded language: the letters, with 0 for no letter.
    fileprivate static let encodedLanguageBase = encodedScriptRegionBase + 1
    /// The encoded region "000".
    fileprivate static let digitRegionOffset = 1 + encodedScriptRegionBase * encodedScriptRegionBase

    /// Returns the index of `byte` in the alphabet, from 0 for "a" or "A", or `nil` if `byte` is not an ASCII letter.
    private static func letterIndex(_ byte: UInt8) -> Int? {
        let lowercased = byte | 0x20
        return UInt8(ascii: "a") <= lowercased && lowercased <= UInt8(ascii: "z") ? Int(lowercased - UInt8(ascii: "a")) : nil
    }
}

// MARK: - Encoding

extension EncodedLocaleSubtags {
    /// A language of 2 or 3 letters.
    package struct Language: Equatable, Sendable {
        fileprivate let value: Int

        fileprivate init(value: Int) {
            self.value = value
        }

        /// "und"
        fileprivate static let undetermined = Language("und".utf8Span.span)!

        /// Returns `nil` if `subtag` isn't a language of 2 or 3 letters.
        fileprivate init?(_ subtag: Span<UInt8>) {
            guard subtag.count == 2 || subtag.count == 3 else {
                return nil
            }
            var value = 0
            for i in 0..<3 {
                value *= encodedLanguageBase
                if i < subtag.count {
                    guard let index = letterIndex(subtag[i]) else { return nil }
                    value += index + 1
                }
            }
            self.value = value
        }
    }

    /// A script of 4 letters.
    package struct Script: Equatable, Sendable {
        fileprivate let value: Int

        fileprivate init(value: Int) {
            self.value = value
        }

        /// "Zzzz"
        fileprivate static let unknown = Script("Zzzz".utf8Span.span)!
        /// "root" read as a script
        fileprivate static let root = Script("root".utf8Span.span)!

        /// Returns `nil` if `subtag` isn't a script of 4 letters.
        fileprivate init?(_ subtag: Span<UInt8>) {
            guard subtag.count == 4 else {
                return nil
            }
            var value = 0
            for i in 0..<4 {
                guard let index = letterIndex(subtag[i]) else { return nil }
                value = value * encodedScriptRegionBase + index
            }
            self.value = value + 1
        }
    }

    /// A region of 2 letters or 3 digits.
    package struct Region: Equatable, Sendable {
        fileprivate let value: Int

        fileprivate init(value: Int) {
            self.value = value
        }

        /// "ZZ"
        fileprivate static let unknown = Region("ZZ".utf8Span.span)!

        /// Returns `nil` if `subtag` isn't a region of 2 letters or 3 digits.
        fileprivate init?(_ subtag: Span<UInt8>) {
            if subtag.count == 2, let first = letterIndex(subtag[0]), let second = letterIndex(subtag[1]) {
                value = 1 + first * encodedScriptRegionBase + second
                return
            }
            guard subtag.count == 3 else {
                return nil
            }
            var number = 0
            for i in 0..<3 {
                guard UInt8(ascii: "0") <= subtag[i] && subtag[i] <= UInt8(ascii: "9") else { return nil }
                number = number * 10 + Int(subtag[i] - UInt8(ascii: "0"))
            }
            value = digitRegionOffset + number
        }
    }
}

extension OutputSpan<UInt8> {
    /// Appends the language in lowercase, for example "en".
    package mutating func append(_ language: EncodedLocaleSubtags.Language) {
        let base = EncodedLocaleSubtags.encodedLanguageBase
        var divisor = base * base
        for _ in 0..<3 {
            let index = (language.value / divisor) % base
            if index != 0 {
                append(UInt8(ascii: "a") + UInt8(index - 1))
            }
            divisor /= base
        }
    }

    /// Appends the script with an uppercase first letter, for example "Latn".
    package mutating func append(_ script: EncodedLocaleSubtags.Script) {
        let base = EncodedLocaleSubtags.encodedScriptRegionBase
        var divisor = base * base * base
        for i in 0..<4 {
            let index = UInt8(((script.value - 1) / divisor) % base)
            append((i == 0 ? UInt8(ascii: "A") : UInt8(ascii: "a")) + index)
            divisor /= base
        }
    }

    /// Appends the region in uppercase, for example "US" or "419".
    package mutating func append(_ region: EncodedLocaleSubtags.Region) {
        let base = EncodedLocaleSubtags.encodedScriptRegionBase
        if region.value < EncodedLocaleSubtags.digitRegionOffset {
            append(UInt8(ascii: "A") + UInt8((region.value - 1) / base))
            append(UInt8(ascii: "A") + UInt8((region.value - 1) % base))
        } else {
            let number = region.value - EncodedLocaleSubtags.digitRegionOffset
            append(UInt8(ascii: "0") + UInt8(number / 100))
            append(UInt8(ascii: "0") + UInt8((number / 10) % 10))
            append(UInt8(ascii: "0") + UInt8(number % 10))
        }
    }
}

// MARK: - Lookup

extension EncodedLocaleSubtags {
    /// The likely subtags of exactly these subtags in the data, or `nil` if there are none.
    package var likelySubtagsInData: EncodedLocaleSubtags? {
        if let scriptIndex = _poolIndex(of: UInt32(script?.value ?? 0), in: _LikelySubtagsData.scripts, width: _LikelySubtagsData.scriptWidth),
           let regionIndex = _poolIndex(of: UInt32(region?.value ?? 0), in: _LikelySubtagsData.regions, width: _LikelySubtagsData.regionWidth),
           let index = _search(_LikelySubtagsData.otherRows, width: _LikelySubtagsData.otherIdentifierWidth, rowWidth: _LikelySubtagsData.otherRowWidth, for: UInt32(language.value) << 16 | scriptIndex << 8 | regionIndex) {
            let to = _row(index, of: _LikelySubtagsData.otherRows, width: _LikelySubtagsData.otherIdentifierWidth, rowWidth: _LikelySubtagsData.otherRowWidth, offset: _LikelySubtagsData.otherIdentifierWidth)
            let likelyScript = Int((to >> 8) & 0xFF)
            let likelyRegion = Int(to & 0xFF)
            return EncodedLocaleSubtags(
                language: Language(value: Int(to >> 16)),
                script: likelyScript == 0 ? nil : Script(value: Int(_row(likelyScript - 1, of: _LikelySubtagsData.scripts, width: _LikelySubtagsData.scriptWidth))),
                region: likelyRegion == 0 ? nil : Region(value: Int(_row(likelyRegion - 1, of: _LikelySubtagsData.regions, width: _LikelySubtagsData.regionWidth)))
            )
        }
        // Find the rows of the first two letters in `languagePrefixRowStarts`, then the row of the third letter.
        let encodedLanguageBase = Self.encodedLanguageBase
        guard script == nil, region == nil, language.value < encodedLanguageBase * encodedLanguageBase * encodedLanguageBase else {
            return nil
        }
        let prefix = language.value / encodedLanguageBase
        let rows = Int(_row(prefix, of: _LikelySubtagsData.languagePrefixRowStarts, width: _LikelySubtagsData.languagePrefixRowStartWidth)) ..< Int(_row(prefix + 1, of: _LikelySubtagsData.languagePrefixRowStarts, width: _LikelySubtagsData.languagePrefixRowStartWidth))
        guard let index = _search(_LikelySubtagsData.languageRows, width: _LikelySubtagsData.languageRowWidth, for: UInt32(language.value % encodedLanguageBase), keyShift: 9, in: rows) else {
            return nil
        }
        let scriptRegion = _row(Int(_row(index, of: _LikelySubtagsData.languageRows, width: _LikelySubtagsData.languageRowWidth) & 0x1FF), of: _LikelySubtagsData.languageScriptRegions, width: _LikelySubtagsData.languageScriptRegionWidth)
        return EncodedLocaleSubtags(
            language: language,
            script: Script(value: Int(_row(Int(scriptRegion >> 8), of: _LikelySubtagsData.scripts, width: _LikelySubtagsData.scriptWidth))),
            region: Region(value: Int(_row(Int(scriptRegion & 0xFF), of: _LikelySubtagsData.regions, width: _LikelySubtagsData.regionWidth)))
        )
    }
}

/// Returns the value in bytes `offset ..< offset + width` of row `index` of `table`. Each byte stores 7 bits of the value, most significant first.
/// There are `rowWidth` bytes in each row of `table`, and the default `rowWidth` is `width`.
@inline(__always)
private func _row(_ index: Int, of table: StaticString, width: Int, rowWidth: Int? = nil, offset: Int = 0) -> UInt32 {
    let start = table.utf8Start + index * (rowWidth ?? width) + offset
    var value: UInt32 = 0
    for k in 0..<width {
        value = value << 7 | UInt32(start[k])
    }
    return value
}

/// Returns 0 if `code` is 0, else 1 + the index of `code` in `pool`.
/// Returns `nil` if there is no `code` in `pool`.
private func _poolIndex(of code: UInt32, in pool: StaticString, width: Int) -> UInt32? {
    code == 0 ? 0 : _search(pool, width: width, for: code).map { UInt32($0 + 1) }
}

/// Returns the index of the row in `rows` of the sorted `table` whose first `width` bytes, shifted right by `keyShift` bits, equal `key`.
/// Returns `nil` if there is no such row.
///
/// There are `rowWidth` bytes in each row of `table`. If `rowWidth` is `nil`, it is `width`. If `rows` is `nil`, the search covers all the rows of `table`.
private func _search(_ table: StaticString, width: Int, rowWidth: Int? = nil, for key: UInt32, keyShift: UInt32 = 0, in rows: Range<Int>? = nil) -> Int? {
    var low = rows?.lowerBound ?? 0
    var high = (rows?.upperBound ?? table.utf8CodeUnitCount / (rowWidth ?? width)) - 1
    while low <= high {
        let middle = (low + high) / 2
        let rowKey = _row(middle, of: table, width: width, rowWidth: rowWidth) >> keyShift
        if rowKey == key {
            return middle
        } else if rowKey < key {
            low = middle + 1
        } else {
            high = middle - 1
        }
    }
    return nil
}
