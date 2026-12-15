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

/// A language, a script and a region of a locale identifier to look up likely subtags for.
/// See more at `_LikelySubtagsData`.
package struct LocaleSubtags: Equatable, Sendable {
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
            guard let parsed = Script(script) else { return nil }
            if parsed != .unknown {
                self.script = parsed
            }
        }
        if let region {
            guard let parsed = Region(region) else { return nil }
            if parsed != .unknown {
                self.region = parsed
            }
        }
        if let language {
            if language.count == 4 {
                guard script == nil, let parsed = Script(language), parsed != .root else { return nil }
                self.script = parsed
            } else {
                guard let parsed = Language(language) else { return nil }
                self.language = parsed
            }
        }
    }
}

// MARK: - Subtags

/// Returns `byte` in lowercase, or `nil` if `byte` isn't an ASCII letter.
private func _lowercaseLetter(_ byte: UInt8) -> UInt8? {
    let lowercased = byte | 0x20
    return lowercased >= UInt8(ascii: "a") && lowercased <= UInt8(ascii: "z") ? lowercased : nil
}

extension LocaleSubtags {
    /// A language of 2 or 3 letters, in lowercase.
    package struct Language: Equatable, Sendable {
        fileprivate let first: UInt8
        fileprivate let second: UInt8
        /// A space for a language of 2 letters.
        fileprivate let third: UInt8

        fileprivate init(first: UInt8, second: UInt8, third: UInt8) {
            self.first = first
            self.second = second
            self.third = third
        }

        fileprivate static let undetermined = Language(first: UInt8(ascii: "u"), second: UInt8(ascii: "n"), third: UInt8(ascii: "d"))

        /// Returns `nil` if `subtag` isn't a language of 2 or 3 letters.
        fileprivate init?(_ subtag: Span<UInt8>) {
            guard subtag.count == 2 || subtag.count == 3,
                  let first = _lowercaseLetter(subtag[0]),
                  let second = _lowercaseLetter(subtag[1]) else {
                return nil
            }
            var third = UInt8(ascii: " ")
            if subtag.count == 3 {
                guard let letter = _lowercaseLetter(subtag[2]) else { return nil }
                third = letter
            }
            self.init(first: first, second: second, third: third)
        }

        /// The language at `index`.
        fileprivate init(at index: Int) {
            // The prefix is the last one whose languages start at or before `index`.
            var low = 0
            var high = 26 * 26 - 1
            while low < high {
                let middle = (low + high + 1) / 2
                if Int(_LikelySubtagsData.languagePrefixStartIndices[middle]) <= index {
                    low = middle
                } else {
                    high = middle - 1
                }
            }
            self.init(first: UInt8(ascii: "a") + UInt8(low / 26), second: UInt8(ascii: "a") + UInt8(low % 26), third: _LikelySubtagsData.languageThirdLetters.utf8Start[index])
        }

        /// The index of the language, or `nil` if it isn't in the data.
        fileprivate var index: Int? {
            // The languages with the same first two letters, then the language with the same third letter.
            let prefix = Int(first - UInt8(ascii: "a")) * 26 + Int(second - UInt8(ascii: "a"))
            let start = Int(_LikelySubtagsData.languagePrefixStartIndices[prefix])
            let end = Int(_LikelySubtagsData.languagePrefixStartIndices[prefix + 1])
            let letters = _LikelySubtagsData.languageThirdLetters.utf8Start
            return _search(start..<end) { _order(letters[$0], third) }
        }
    }

    /// A script of 4 letters, with an uppercase first letter.
    package struct Script: Equatable, Sendable {
        fileprivate let first: UInt8
        fileprivate let second: UInt8
        fileprivate let third: UInt8
        fileprivate let fourth: UInt8

        fileprivate init(first: UInt8, second: UInt8, third: UInt8, fourth: UInt8) {
            self.first = first
            self.second = second
            self.third = third
            self.fourth = fourth
        }

        fileprivate static let unknown = Script(first: UInt8(ascii: "Z"), second: UInt8(ascii: "z"), third: UInt8(ascii: "z"), fourth: UInt8(ascii: "z"))
        fileprivate static let root = Script(first: UInt8(ascii: "R"), second: UInt8(ascii: "o"), third: UInt8(ascii: "o"), fourth: UInt8(ascii: "t"))

        /// Returns `nil` if `subtag` isn't a script of 4 letters.
        fileprivate init?(_ subtag: Span<UInt8>) {
            guard subtag.count == 4,
                  let first = _lowercaseLetter(subtag[0]),
                  let second = _lowercaseLetter(subtag[1]),
                  let third = _lowercaseLetter(subtag[2]),
                  let fourth = _lowercaseLetter(subtag[3]) else {
                return nil
            }
            self.init(first: first & ~0x20, second: second, third: third, fourth: fourth)
        }

        /// The script at `index` in `scripts`.
        fileprivate init(at index: Int) {
            let field = _LikelySubtagsData.scripts.utf8Start + index * 4
            self.init(first: field[0], second: field[1], third: field[2], fourth: field[3])
        }

        /// The index of the script in `scripts`, or `nil` if it isn't in the data.
        fileprivate var index: Int? {
            let scripts = _LikelySubtagsData.scripts.utf8Start
            let script = (first, second, third, fourth)
            func field(_ i: Int) -> (UInt8, UInt8, UInt8, UInt8) { (scripts[i * 4], scripts[i * 4 + 1], scripts[i * 4 + 2], scripts[i * 4 + 3]) }
            return _search(0..<(_LikelySubtagsData.scripts.utf8CodeUnitCount / 4)) { _order(field($0), script) }
        }
    }

    /// A region of 2 uppercase letters or 3 digits.
    package struct Region: Equatable, Sendable {
        fileprivate let first: UInt8
        fileprivate let second: UInt8
        /// A space for a region of 2 letters.
        fileprivate let third: UInt8

        fileprivate init(first: UInt8, second: UInt8, third: UInt8) {
            self.first = first
            self.second = second
            self.third = third
        }

        fileprivate static let unknown = Region(first: UInt8(ascii: "Z"), second: UInt8(ascii: "Z"), third: UInt8(ascii: " "))

        /// Returns `nil` if `subtag` isn't a region of 2 letters or 3 digits.
        fileprivate init?(_ subtag: Span<UInt8>) {
            if subtag.count == 2, let first = _lowercaseLetter(subtag[0]), let second = _lowercaseLetter(subtag[1]) {
                self.init(first: first & ~0x20, second: second & ~0x20, third: UInt8(ascii: " "))
                return
            }
            guard subtag.count == 3 else {
                return nil
            }
            for i in 0..<3 {
                guard subtag[i] >= UInt8(ascii: "0") && subtag[i] <= UInt8(ascii: "9") else { return nil }
            }
            self.init(first: subtag[0], second: subtag[1], third: subtag[2])
        }

        /// The region at `index` in `regions`.
        fileprivate init(at index: Int) {
            let field = _LikelySubtagsData.regions.utf8Start + index * 3
            self.init(first: field[0], second: field[1], third: field[2])
        }

        /// The index of the region in `regions`, or `nil` if it isn't in the data.
        fileprivate var index: Int? {
            let regions = _LikelySubtagsData.regions.utf8Start
            let region = (first, second, third)
            func field(_ i: Int) -> (UInt8, UInt8, UInt8) { (regions[i * 3], regions[i * 3 + 1], regions[i * 3 + 2]) }
            return _search(0..<(_LikelySubtagsData.regions.utf8CodeUnitCount / 3)) { _order(field($0), region) }
        }
    }
}

extension OutputSpan<UInt8> {
    /// Appends the language, for example "en".
    package mutating func append(_ language: LocaleSubtags.Language) {
        append(language.first)
        append(language.second)
        if language.third != UInt8(ascii: " ") {
            append(language.third)
        }
    }

    /// Appends the script, for example "Latn".
    package mutating func append(_ script: LocaleSubtags.Script) {
        append(script.first)
        append(script.second)
        append(script.third)
        append(script.fourth)
    }

    /// Appends the region, for example "US" or "419".
    package mutating func append(_ region: LocaleSubtags.Region) {
        append(region.first)
        append(region.second)
        if region.third != UInt8(ascii: " ") {
            append(region.third)
        }
    }
}

// MARK: - Lookup

extension LocaleSubtags {
    /// The likely subtags of exactly these subtags in the data, or `nil` if there are none.
    package var likelySubtagsInData: LocaleSubtags? {
        guard let language = language.index else {
            return nil
        }
        // A language alone, other than "und", has the index of its likely script and region at its own index in `pairIndices`.
        if script == nil, region == nil {
            let pair = _LikelySubtagsData.pairIndices[language]
            if pair != _LikelySubtagsData.noPair {
                return LocaleSubtags(
                    language: self.language,
                    script: Script(at: Int(_LikelySubtagsData.pairScripts[Int(pair)])),
                    region: Region(at: Int(_LikelySubtagsData.pairRegions[Int(pair)]))
                )
            }
        }
        // Any other key is an element of `keyLanguages`, `keyScripts` and `keyRegions`: the indices of its language, its script and its region, or `noScript` and `noRegion` for none.
        var script = Int(_LikelySubtagsData.noScript)
        if let subtag = self.script {
            guard let index = subtag.index else { return nil }
            script = index
        }
        var region = Int(_LikelySubtagsData.noRegion)
        if let subtag = self.region {
            guard let index = subtag.index else { return nil }
            region = index
        }
        let key = (language, script, region)
        func keyAt(_ i: Int) -> (Int, Int, Int) {
            (Int(_LikelySubtagsData.keyLanguages[i]), Int(_LikelySubtagsData.keyScripts[i]), Int(_LikelySubtagsData.keyRegions[i]))
        }
        guard let i = _search(0..<_LikelySubtagsData.keyLanguages.count, { _order(keyAt($0), key) }) else {
            return nil
        }
        return LocaleSubtags(
            language: Language(at: Int(_LikelySubtagsData.valueLanguages[i])),
            script: Script(at: Int(_LikelySubtagsData.valueScripts[i])),
            region: Region(at: Int(_LikelySubtagsData.valueRegions[i]))
        )
    }
}

/// Returns the index in `indices` of the element that `order` finds, or `nil` if there is none. The elements must be sorted.
/// `order(i)` is -1, 0 or 1 if the element at `i` comes before, is, or comes after the element to find.
@inline(__always)
private func _search(_ indices: Range<Int>, _ order: (Int) -> Int) -> Int? {
    var low = indices.lowerBound
    var high = indices.upperBound - 1
    while low <= high {
        let middle = (low + high) / 2
        let result = order(middle)
        if result == 0 {
            return middle
        }
        if result < 0 {
            low = middle + 1
        } else {
            high = middle - 1
        }
    }
    return nil
}

/// Returns -1, 0 or 1 if `lhs` comes before, is the same as, or comes after `rhs`.
@inline(__always)
private func _order<T: Comparable>(_ lhs: T, _ rhs: T) -> Int {
    lhs == rhs ? 0 : lhs < rhs ? -1 : 1
}

@inline(__always)
private func _order(_ lhs: (UInt8, UInt8, UInt8), _ rhs: (UInt8, UInt8, UInt8)) -> Int {
    lhs == rhs ? 0 : lhs < rhs ? -1 : 1
}

@inline(__always)
private func _order(_ lhs: (UInt8, UInt8, UInt8, UInt8), _ rhs: (UInt8, UInt8, UInt8, UInt8)) -> Int {
    lhs == rhs ? 0 : lhs < rhs ? -1 : 1
}

@inline(__always)
private func _order(_ lhs: (Int, Int, Int), _ rhs: (Int, Int, Int)) -> Int {
    lhs == rhs ? 0 : lhs < rhs ? -1 : 1
}
