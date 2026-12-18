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

#if canImport(FoundationEssentials)
import FoundationEssentials
#endif

extension Locale {

    /// Returns the canonical form of `string`, like the deprecated `canonicalIdentifier(from:)`. Returns "" for an empty, too long or non-ASCII identifier.
    package static func _canonicalLocaleIdentifier(from string: String) -> String {
        CanonicalizedIdentifier(canonicalizing: string).identifier
    }

    /// A canonical identifier and the byte ranges of its language, script, region, variant, keys and values.
    package struct CanonicalizedIdentifier: Sendable {
        /// The byte ranges of the language, script, region and variant.
        typealias ComponentRanges = (language: Range<Int>?, script: Range<Int>?, region: Range<Int>?, variant: Range<Int>?)
        /// The byte ranges of each key and its value.
        typealias KeywordRanges = [(key: Range<Int>, value: Range<Int>)]

        /// The canonical identifier, for example `en_US@calendar=chinese`.
        package let identifier: String
        /// The byte ranges of the language, script, region and variant in `identifier`.
        let componentRanges: ComponentRanges
        /// The byte ranges of the keys and values in `identifier`.
        let keywordRanges: KeywordRanges
        /// The range of the region in `identifier`. It is the region code of the "rg" keyword if there is one.
        let regionRange: Range<Int>?

        init(identifier: String, componentRanges: ComponentRanges, keywordRanges: KeywordRanges) {
            self.identifier = identifier
            self.componentRanges = componentRanges
            self.keywordRanges = keywordRanges

            // The "rg" value is a region code and a subdivision code, for example "gbzzzz". Use only the region code.
            // Ignore an "rg" value of 2 or fewer characters.
            var regionRange = componentRanges.region
            for (keyRange, valueRange) in keywordRanges where valueRange.count > 2 {
                if case "rg" = RawByteSpanComparator(identifier.utf8Span.span.extracting(keyRange)) {
                    regionRange = valueRange.lowerBound..<(valueRange.lowerBound + 2)
                    break
                }
            }
            self.regionRange = regionRange
        }

        /// Creates a canonical identifier from `baseIdentifier`, a canonical identifier without key-value strings, followed by the key-value pairs in `keywords`.
        /// `componentRanges` are the ranges of the language, script, region and variant in `baseIdentifier`.
        /// If a key appears more than once, this initializer writes only its first value. It sorts the pairs by key.
        init(baseIdentifier: Span<UInt8>, componentRanges: ComponentRanges, keywords: borrowing KeywordList) {
            var keywordRanges: KeywordRanges = []
            let identifier = String(_capacity: baseIdentifier.count + keywords.ranges.reduce(0) { $0 + $1.key.count + $1.value.count + 2 }) { output in
                output._append(copying: baseIdentifier)
                keywordRanges = keywords.write(into: &output)
            }
            self.init(identifier: identifier, componentRanges: componentRanges, keywordRanges: keywordRanges)
        }

        init(components: Locale.Components) {
            let languageCode = components.languageComponents.languageCode?._normalizedIdentifier ?? ""
            let script = components.languageComponents.script?._normalizedIdentifier ?? ""
            let region = components.languageComponents.region?._normalizedIdentifier ?? ""
            var base = Bytes(capacity: languageCode.utf8.count + script.utf8.count + region.utf8.count + 2)
            var componentRanges: ComponentRanges = (nil, nil, nil, nil)
            if !languageCode.isEmpty {
                base.append(copying: languageCode.utf8Span.span.bytes)
                componentRanges.language = 0..<base.count
            }
            if !script.isEmpty {
                base.append(._minus)
                let start = base.count
                base.append(copying: script.utf8Span.span.bytes)
                componentRanges.script = start..<base.count
            }
            if !region.isEmpty {
                base.append(._underscore)
                let start = base.count
                base.append(copying: region.utf8Span.span.bytes)
                componentRanges.region = start..<base.count
            }

            let keywords = KeywordList(components: components)
            self.init(baseIdentifier: base.span, componentRanges: componentRanges, keywords: keywords)
        }

        /// Creates the canonical form of `string`, with the byte ranges of its parts. The identifier is "" if `string` is empty, too long, or not ASCII.
        /// `forLocalizationMatching` gives the base name that localization matching compares: default codes implied by the language or region, such as `Latn` in `en_Latn_US` and `Hans` in `zh_Hans_CN`, are kept; old Apple identifiers and obsolete region codes are not replaced; and the only language codes replaced are the 3-letter codes in `iso639ThreeLetterCodeToTwoLetterCode`, so `iw` and `alb` stay as they are.
        package init(canonicalizing source: String, forLocalizationMatching: Bool = false) {
            guard Self.canCanonicalize(source) else {
                self = Self(identifier: "", componentRanges: (nil, nil, nil, nil), keywordRanges: [])
                return
            }
            // Split at the first "@", where the key-value section starts
            let span = source.utf8Span.span
            let atIndex = span.firstIndex(of: ._at) ?? span.count
            self.init(baseIdentifier: span.extracting(0..<atIndex), keywords: KeywordList(normalizing: span.extracting(atIndex...)), forLocalizationMatching: forLocalizationMatching)
        }

        /// Whether `source` can be canonicalized: it isn't empty or too long, and it is ASCII.
        private static func canCanonicalize(_ source: String) -> Bool {
            let utf8 = source.utf8
            return utf8.count > 0 && utf8.count < Self._maxIdentifierLength && (source.utf8Span.isKnownASCII || utf8.allSatisfy({ $0 < 0x80 }))
        }

        /// Creates the canonical form of `base`, followed by `keywords`, with the byte ranges of its parts.
        /// `base` should contain no key-value strings. `keywords` are the normalized key-value pairs.
        init(baseIdentifier base: Span<UInt8>, keywords: borrowing KeywordList, forLocalizationMatching: Bool = false) {
            self = Self.withCanonicalBase(of: base, forLocalizationMatching: forLocalizationMatching) { canonical, ranges in
                // Append any key-value strings, now canonical
                Self(baseIdentifier: canonical, componentRanges: ranges, keywords: keywords)
            }
        }

        /// Canonicalizes `base`, an identifier without key-value strings, and calls `body` with the canonical bytes and the ranges of their parts.
        private static func withCanonicalBase<R: ~Copyable>(of base: Span<UInt8>, forLocalizationMatching: Bool, _ body: (Span<UInt8>, ComponentRanges) throws -> R) rethrows -> R {
            // First check if input string matches an old-style Apple string that has a replacement (do this before case normalization)
            if !forLocalizationMatching, let canonical = Locale.oldAppleLocaleToCanonical(base) {
                // TODO: Make `oldAppleLocaleToCanonical` return bytes, so that `canonical` does not need a `String`.
                return try body(canonical.utf8.span, Self.componentRanges(of: canonical.utf8.span))
            }

            // No match with an old-style string, use input string but update codes, normalize case, etc.:

            // The replacement can be a different length than the prefix it replaces (e.g. "art-lojban" -> "jbo").
            if let prefixMatch = Self.canonicalizeLanguagePrefix(base, forLocalizationMatching: forLocalizationMatching) {
                let replacement = prefixMatch.result.utf8Span.span
                // This capacity is enough for an alias too: every key whose replacement has a "_" is a single language subtag, so `appendAlias` keeps only parts of `base` that come after the key.
                return try withTemporaryAllocation(of: UInt8.self, capacity: base.count - prefixMatch.keyLength + replacement.count) { source in
                    if replacement.firstIndex(of: ._underscore) != nil {
                        Self.appendAlias(replacement, combinedWith: base, into: &source)
                    } else {
                        source._append(copying: replacement)
                        source._append(copying: base.extracting(prefixMatch.keyLength...))
                    }
                    return try Self.withUpdatedCodes(in: source.span, forLocalizationMatching: forLocalizationMatching, body)
                }
            }
            return try Self.withUpdatedCodes(in: base, forLocalizationMatching: forLocalizationMatching, body)
        }

        /// Updates the codes in `source`, an identifier without key-value strings, with its language prefix already replaced, and calls `body` with the result and the ranges of its parts.
        private static func withUpdatedCodes<R: ~Copyable>(in source: Span<UInt8>, forLocalizationMatching: Bool, _ body: (Span<UInt8>, ComponentRanges) throws -> R) rethrows -> R {
            try withTemporaryAllocation(of: UInt8.self, capacity: source.count) { output in
                let underscoreRegionRange = Self.normalizeCodes(source, into: &output, forLocalizationMatching: forLocalizationMatching)

                // Localization matching keeps the default codes.
                if !forLocalizationMatching {
                    // Strip the default script of the region, for example "-Hans" from "zh-Hans_CN", assuming the region is at the end of the identifier.
                    if let underscoreRegionRange, underscoreRegionRange.upperBound == output.span.count, let script = Self.defaultScriptToRemove(forRegion: output.span.extracting(underscoreRegionRange)) {
                        Self.removeFirst(script, from: &output)
                    }

                    // Strip the default codes of the language, for example "-Latn" from "en-Latn_US" as implied by "en".
                    if let codes = Self.defaultCodesToRemove(forLanguageOf: output.span) {
                        Self.removeFirst(codes.first, from: &output)
                        if let second = codes.second {
                            Self.removeFirst(second, from: &output)
                        }
                    }
                }

                return try body(output.span, Self.componentRanges(of: output.span))
            }
        }

        /// Creates the canonical form of a BCP 47 language tag (which may have an extension or private use).
        /// For example, `en-US-u-ca-chinese` becomes `en_US@calendar=chinese`.
        /// Returns `nil` if there is nothing to convert or if it does not follow BCP 47 form.
        // TODO: Replace a legacy or redundant tag with its preferred tag.
        init?(languageTag string: String) {
            let source = string.utf8Span.span
            guard source.count < Self._maxIdentifierLength else {
                return nil
            }

            var hasOneCharacterSubtag = false
            var subtagLength = 0
            for i in 0..<source.count {
                if source[i] == ._at || source[i] >= 0x80 {
                    return nil
                }
                if source[i] == ._minus || source[i] == ._underscore {
                    if subtagLength == 1 {
                        hasOneCharacterSubtag = true
                    }
                    subtagLength = 0
                } else {
                    subtagLength += 1
                }
            }
            guard hasOneCharacterSubtag else {
                return nil
            }
            
            var lowercased = Bytes(capacity: source.count) // the language tag as bytes in lowercase using "-" as the separator
            for i in 0..<source.count {
                let isSeparator = source[i] == ._minus || source[i] == ._underscore
                lowercased.append(isSeparator ? ._minus : source[i]._lowercased)
            }

            // Parse the subtags of the base in order: language, extended language, script, region and variants.
            // Stop at the first subtag that is not one of these, such as the singleton of an extension.
            //
            // For "zh-cmn-hant-tw-u-ca-chinese":
            var languageRange: Range<Int>?         // "zh"
            var extendedLanguageRange: Range<Int>? // "cmn"
            var nonLanguageStart: Int?             // "h" for "hant", the start of the script, region and variants
            var hasVariant = false
            var baseEnd = 0                        // "w" for "tw"

            var nextPart = Part.language
            var subtagStart = 0
            while subtagStart <= lowercased.count {
                let (end, letterCount, digitCount) = Self.scanSegment(lowercased.span, fromIndex: subtagStart)
                let length = end - subtagStart
                let startsWithDigit = length > 0 && lowercased.span[subtagStart].isDigit

                if nextPart == .language {
                    // A language has 2 to 8 letters. Only a language of 2 or 3 letters can have extended languages.
                    guard length >= 2, length <= 8, letterCount == length else { break }
                    languageRange = subtagStart..<end
                    nextPart = length <= 3 ? .extendedLanguage : .script
                } else if nextPart == .extendedLanguage, length == 3, letterCount == 3 {
                    // An extended language has 3 letters, and replaces the language. For example, "zh-cmn" becomes "cmn".
                    extendedLanguageRange = subtagStart..<end
                    nextPart = .script
                } else if nextPart <= .script, length == 4, letterCount == 4 {
                    // A script has 4 letters
                    nextPart = .region
                } else if nextPart <= .region, (length == 2 && letterCount == 2) || (length == 3 && digitCount == 3) {
                    // A region has 2 letters or 3 digits.
                    nextPart = .variant
                } else if letterCount + digitCount == length, (length >= 5 && length <= 8) || (length == 4 && startsWithDigit) {
                    // A variant has 5 to 8 letters and digits, or 4 that start with a digit.
                    hasVariant = true
                    nextPart = .variant
                } else {
                    break
                }
                if nextPart >= .region, nonLanguageStart == nil {
                    nonLanguageStart = subtagStart
                }
                baseEnd = end
                subtagStart = end + 1
            }

            let startsWithPrivateUse = Self.isSingleton(lowercased.span, at: 0) && lowercased.span[0] == Self.privateUseSingleton
            guard languageRange != nil || startsWithPrivateUse else {
                // A valid tag either starts with a language ("en-US-u-ca-chinese") or "x" ("x-foo")
                return nil
            }

            // Now handle everything after the base identifier as keywords
            var keywords = KeywordList(languageTagExtensions: lowercased.span.extracting(subtagStart...))

            // Build the base identifier from the language or the last extended language, followed by the other parts.
            var result = Bytes(capacity: source.count)
            var hasLanguage = false
            if let languageRange = extendedLanguageRange ?? languageRange {
                let isUndetermined = lowercased.span.extracting(languageRange).elementsEqual("und".utf8Span.span)
                if !isUndetermined || (nonLanguageStart == nil && keywords.hasExtension) {
                    // For "und" language code, only include it if the whole base identifier is empty AND there are extensions.
                    // For example, "und-US" -> "_US", but "und-u-ca-gregory" -> "und@calendar=gregorian"
                    result.append(copying: lowercased.span.extracting(languageRange).bytes)
                    hasLanguage = true
                }
            }

            if let nonLanguageStart {
                result.append(hasLanguage ? ._minus : ._underscore)
                result.append(copying: lowercased.span.extracting(nonLanguageStart..<baseEnd).bytes)
            }

            // Convert "va-posix" to the variant "POSIX" if there is no other variant
            if !hasVariant, keywords.removePairs(key: "va".utf8Span.span, value: "posix".utf8Span.span) {
                result.append(copying: "_POSIX".utf8Span.span.bytes)
            }

            // If the result is empty, there is nothing to convert, so return `nil`.
            if result.isEmpty && keywords.ranges.isEmpty {
                return nil
            }

            self.init(baseIdentifier: result.span, keywords: keywords)
        }

        /// The language code, for example "en".
        var languageCode: String? {
            componentRanges.language.map { Self.string(from: identifier.utf8Span.span.extracting($0)) }
        }

        /// The script code, for example "Hant".
        var scriptCode: String? {
            componentRanges.script.map { Self.string(from: identifier.utf8Span.span.extracting($0)) }
        }

        /// The region code, for example "US".
        var regionCode: String? {
            componentRanges.region.map { Self.string(from: identifier.utf8Span.span.extracting($0)) }
        }

        /// The variant code in uppercase, with "_" between its subtags, for example "POSIX".
        var variantCode: String? {
            componentRanges.variant.map { Self.string(from: identifier.utf8Span.span.extracting($0), uppercased: true, hyphenToUnderscore: true) }
        }

        /// The region code in uppercase. Uses the region code of the "rg" keyword if there is one.
        var region: String? {
            regionRange.map { Self.string(from: identifier.utf8Span.span.extracting($0), uppercased: true) }
        }

        /// Returns the value of `key`, or `nil` if there is no such key.
        func keywordValue(_ key: String) -> String? {
            keywordValueRange(key).map { Self.string(from: identifier.utf8Span.span.extracting($0)) }
        }

        /// Returns the range in `identifier` of the value of `key`, or `nil` if there is no such key.
        func keywordValueRange(_ key: String) -> Range<Int>? {
            let identifier = identifier.utf8Span.span
            let key = key.utf8Span.span
            for (keyRange, valueRange) in keywordRanges where identifier.extracting(keyRange).elementsEqual(key) {
                return valueRange
            }
            return nil
        }

        /// The ICU identifier in the form of `language_Script_REGION_VARIANT@key=value;...`.
        var icuIdentifier: String {
            icuString(includingKeywords: true)
        }

        /// The ICU identifier without its key-value pairs, in the form of `language_Script_REGION_VARIANT`.
        var icuBaseName: String {
            icuString(includingKeywords: false)
        }

        /// Appends to `buffer` the two forms of `source` that localization matching compares, without making strings: its base name, which is `icuBaseName` of `CanonicalizedIdentifier(canonicalizing: source, forLocalizationMatching: true)`, and the base name with the alias from `withLocalizationAlias(of:componentRanges:_:)`, if one applies. Returns the ranges of the two forms in `buffer`, which are the same if no alias applies, and the ranges of the parts of the second form, from its start.
        static func appendLocalizationMatchingForms(of source: String, to buffer: inout OutputSpan<UInt8>) -> (baseName: Range<Int>, normalized: Range<Int>, normalizedParts: ComponentRanges) {
            guard canCanonicalize(source) else {
                return (buffer.count..<buffer.count, buffer.count..<buffer.count, (nil, nil, nil, nil))
            }
            let span = source.utf8Span.span
            let base = span.extracting(0..<localizationMatchingBaseEnd(of: span))
            return withCanonicalBase(of: base, forLocalizationMatching: true) { canonical, ranges in
                let baseName = appendICUBaseName(of: canonical, componentRanges: ranges, to: &buffer)
                let aliased = withLocalizationAlias(of: canonical, componentRanges: ranges) { alias, aliasRanges in
                    (appendICUBaseName(of: alias, componentRanges: aliasRanges, to: &buffer), aliasRanges)
                }
                return (baseName, aliased?.0 ?? baseName, aliased?.1 ?? ranges)
            }
        }

        /// The most bytes that `appendLocalizationMatchingForms(of:to:)` appends for `source`. Canonicalization for localization matching doesn't make an identifier longer, and the base name of an identifier adds at most one byte to it, so the base name has at most one byte more than `source`. The alias form is at most one byte more than the longest alias of a whole identifier, or than `source` with its language replaced by the longest language alias.
        static func maxLocalizationMatchingFormsCount(of source: String) -> Int {
            let count = source.utf8.count
            return (count + 1) + max(Locale._maxLocalizationAliasLength, count + Locale._maxOtherLocaleStringPrefixReplacementLength) + 1
        }

        /// The end of the base of `identifier` for localization matching, which leaves out what isn't part of the base name: the first "@" and everything after it, or, if there is no "@", the delimiter before the first one-character subtag and everything after it, which is a BCP 47 extension or private use, such as "-u-ca-chinese" in "en-US-u-ca-chinese". A one-character first subtag, as in "i-klingon" or "x-foo", is part of the language.
        // TODO: Convert a BCP 47 language tag the way `Locale` does, which tries `init?(languageTag:)` before `init(canonicalizing:)`. Split `init?(languageTag:)` into a core that gives the converted base identifier to `withCanonicalBase(of:forLocalizationMatching:_:)`, as `init(baseIdentifier:keywords:forLocalizationMatching:)` does, and use it here, so that the rules for extended languages ("zh-cmn" to "cmn"), "und" and "va-posix" apply too.
        private static func localizationMatchingBaseEnd(of identifier: Span<UInt8>) -> Int {
            if let atIndex = identifier.firstIndex(of: ._at) {
                return atIndex
            }
            var subtagStart = 0
            for i in 0...identifier.count where i == identifier.count || identifier[i] == ._minus || identifier[i] == ._underscore {
                if subtagStart > 0 && i - subtagStart == 1 {
                    return subtagStart - 1
                }
                subtagStart = i + 1
            }
            return identifier.count
        }

        /// Appends the ICU base name of `identifier`, whose parts are at `componentRanges`, to `buffer`. Returns its range in `buffer`.
        private static func appendICUBaseName(of identifier: Span<UInt8>, componentRanges: ComponentRanges, to buffer: inout OutputSpan<UInt8>) -> Range<Int> {
            let start = buffer.count
            writeICUBaseName(of: identifier, componentRanges: componentRanges, into: &buffer)
            return start..<buffer.count
        }

        /// Calls `body` with `base`, a canonical identifier for localization matching without key-value strings whose parts are at `componentRanges`, with the alias that localization matching applies to a base name, and with the ranges of its parts. Returns `nil` without calling `body` if no alias applies.
        /// First comes an alias of the whole base name: one from `localizationAlias(forBaseName:)`, such as "zh_CN" to "zh-Hans_CN", or a legacy language name from `oldAppleLocaleToCanonical`, matched regardless of case, such as "english" to "en". Otherwise, the language gets the canonicalizer's alias, except that "no" stays "no". An alias with no script or region keeps the script, region and variant of the identifier, as "mo_MD" becomes "ro_MD"; an alias that ends in a script keeps only the region, if there is no variant, as "sh_RS" becomes "sr-Latn_RS"; and an alias with a region keeps nothing, as "prs_IR" becomes "fa_AF".
        private static func withLocalizationAlias<R: ~Copyable>(of base: Span<UInt8>, componentRanges: ComponentRanges, _ body: (Span<UInt8>, ComponentRanges) throws -> R) rethrows -> R? {
            if let alias = Locale.localizationAlias(forBaseName: base) {
                return try body(alias.utf8Span.span, Self.componentRanges(of: alias.utf8Span.span))
            }
            // A legacy language name, such as "english" for "English.lproj". Only an identifier of 4 or more letters can be one, so the others skip the long `switch`.
            if base.count >= 4, Self.scanSegment(base, fromIndex: 0).letterCount == base.count, let canonical = Locale.oldAppleLocaleToCanonical(base, caseInsensitive: true) {
                return try body(canonical.utf8Span.span, Self.componentRanges(of: canonical.utf8Span.span))
            }
            guard let language = componentRanges.language else { return nil }
            let languageCode = base.extracting(language)
            if case "no" = RawByteSpanComparator(languageCode) { return nil }
            guard let replacement = Locale.otherLocaleStringPrefixToCanonical(languageCode) else { return nil }
            let replacementBytes = replacement.utf8Span.span
            let replacementRanges = Self.componentRanges(of: replacementBytes)
            let region = (componentRanges.variant == nil) ? componentRanges.region : nil
            return try withTemporaryAllocation(of: UInt8.self, capacity: replacementBytes.count + base.count) { output in
                if let replacementLanguage = replacementRanges.language, let script = replacementRanges.script {
                    output._append(copying: replacementBytes.extracting(replacementLanguage))
                    output.append(._minus)
                    output._append(copying: replacementBytes.extracting(script))
                    if let region {
                        output.append(._underscore)
                        output._append(copying: base.extracting(region))
                    }
                } else {
                    output._append(copying: replacementBytes)
                    if replacementRanges.region == nil {
                        output._append(copying: base.extracting(language.upperBound...))
                    }
                }
                return try body(output.span, Self.componentRanges(of: output.span))
            }
        }

        // FIXME: Replace deprecated language, script, region, variant and subdivision codes with their current codes. For example, replace the region "DD" with "DE".
        private func icuString(includingKeywords: Bool) -> String {
            // The output has the subtags and keywords of the identifier, plus one "_" for a missing region before a variant.
            String(_capacity: identifier.utf8.count + 1) { output in
                writeICUString(includingKeywords: includingKeywords, into: &output)
            }
        }

        /// Writes the ICU identifier, with or without its key-value pairs, to `output`, which needs room for the bytes of `identifier` plus one.
        private func writeICUString(includingKeywords: Bool, into output: inout OutputSpan<UInt8>) {
            let identifier = identifier.utf8.span
            Self.writeICUBaseName(of: identifier, componentRanges: componentRanges, into: &output)
            // Copy the "@key=value;..." section, which starts with the "@" before the first key.
            if includingKeywords, let first = keywordRanges.first, let last = keywordRanges.last {
                output._append(copying: identifier.extracting((first.key.lowerBound - 1)..<last.value.upperBound))
            }
        }

        /// Writes the ICU base name of `identifier`, whose parts are at `componentRanges`, to `output`, which needs room for the bytes of `identifier` plus one.
        private static func writeICUBaseName(of identifier: Span<UInt8>, componentRanges: ComponentRanges, into output: inout OutputSpan<UInt8>) {

            // Find the subtags of the variant, and sort them in uppercase byte order.
            var variantSubtags: [Range<Int>] = []
            if let variant = componentRanges.variant {
                var start = variant.lowerBound
                for i in variant.lowerBound...variant.upperBound {
                    let byte = i < variant.upperBound ? identifier[i] : ._underscore
                    guard byte == ._underscore || byte == ._minus else { continue }
                    if i > start { variantSubtags.append(start..<i) }
                    start = i + 1
                }
                // There are only a few subtags, so an insertion sort is enough.
                for a in variantSubtags.indices.dropFirst() {
                    var b = a
                    while b > 0, Self.precedesInUppercase(identifier.extracting(variantSubtags[b]), identifier.extracting(variantSubtags[b - 1])) {
                        variantSubtags.swapAt(b, b - 1)
                        b -= 1
                    }
                }
            }

            if let language = componentRanges.language {
                output._append(copying: identifier.extracting(language))
            }
            if let script = componentRanges.script {
                output.append(._underscore)
                output._append(copying: identifier.extracting(script))
            }
            if let region = componentRanges.region {
                output.append(._underscore)
                output._append(copying: identifier.extracting(region))
            } else if componentRanges.variant != nil {
                output.append(._underscore)
            }
            for subtag in variantSubtags {
                output.append(._underscore)
                for i in subtag {
                    output.append(identifier[i]._uppercased)
                }
            }
        }

        // MARK: - Canonicalization steps

        /// Returns the bytes of `subtag` as a String.
        static func string(from subtag: Span<UInt8>, uppercased: Bool = false, hyphenToUnderscore: Bool = false) -> String {
            String(_capacity: subtag.count) { output in
                for i in 0..<subtag.count {
                    var byte = subtag[i]
                    if uppercased { byte = byte._uppercased }
                    output.append(hyphenToUnderscore && byte == ._minus ? ._underscore : byte)
                }
            }
        }

        /// Splits an identifier without key-value strings on `"-"` and `"_"` in the following order
        /// - Language: if it has 1 to 11 bytes, including "i-" and "x-"
        /// - Script: 4 ASCII letters
        /// - Region: 2 or 3 bytes
        /// - The rest is the variant
        static func componentRanges(of s: Span<UInt8>) -> ComponentRanges {
            var result: ComponentRanges = (nil, nil, nil, nil)

            // A leading "i-" or "x-" is part of the language.
            let hasPrefix = s.count >= 2 && (s[0]._lowercased == UInt8(ascii: "i") || s[0]._lowercased == UInt8(ascii: "x")) && (s[1] == ._minus || s[1] == ._underscore)

            var nextPart = Part.language
            var segmentStart = 0
            while segmentStart <= s.count {
                let (end, letterCount, _) = Self.scanSegment(s, fromIndex: segmentStart == 0 && hasPrefix ? 2 : segmentStart)
                let length = end - segmentStart

                if nextPart == .language {
                    // The first segment is always the language position, even if it is empty.
                    if length >= 1 && length <= 11 {
                        result.language = segmentStart..<end
                    }
                    nextPart = .script
                } else if nextPart == .script, length == 4, letterCount == 4 {
                    result.script = segmentStart..<end
                    nextPart = .region
                } else if nextPart <= .region, length == 2 || length == 3 {
                    result.region = segmentStart..<end
                    nextPart = .variant
                } else if length > 0 {
                    // The rest, including any separators, is the variant.
                    result.variant = segmentStart..<s.count
                    break
                } else {
                    // Skip an empty segment. After it, only the variant can follow.
                    nextPart = .variant
                }
                segmentStart = end + 1
            }
            return result
        }

        // MARK: - Table lookups

        /// Returns the default script to remove given a region, for example, "-Hans" for "_CN".
        private static func defaultScriptToRemove(forRegion region: Span<UInt8>) -> String? {
            guard region.count == 3, region[0] == ._underscore else { return nil }
            return Locale.defaultScript(forRegion: TwoLetterCode(region[1], region[2]))
        }

        // MARK: - Updating codes

        /// Writes `source` into `buffer` with normalized codes: normalizes the case and the delimiters, replaces obsolete codes, and removes a repeated region code. For example, "EN-uk_GB" becomes "en_GB".
        /// Returns the range of the region. Returns `nil` if there is no region.
        private static func normalizeCodes(_ source: Span<UInt8>, into buffer: inout OutputSpan<UInt8>, forLocalizationMatching: Bool) -> Range<Int>? {
            let positions = normalizeCaseAndDelimiters(source, into: &buffer)
            if positions.hasDelimiter, !forLocalizationMatching {
                updateObsoleteCodes(in: &buffer, primaryLanguage: positions.primaryLanguage, underscoreRegionStartIndex: positions.underscoreRegionRange?.lowerBound)
            }
            if let hyphenRegionStartIndex = positions.hyphenRegionStartIndex, let underscoreRegionRange = positions.underscoreRegionRange {
                removeRepeatedRegionCode(in: &buffer, hyphenRegionStartIndex: hyphenRegionStartIndex, underscoreRegionStartIndex: underscoreRegionRange.lowerBound)
            }
            return positions.underscoreRegionRange
        }

        /// Writes `source` into `buffer` code by code, and normalizes the case and the delimiter of each code. For example, "EN_latn_us_posix" becomes "en-Latn_US_POSIX".
        /// Returns these positions in `buffer`
        /// - `hyphenRegionStartIndex`: the index of the "-" before a region code written after the language.
        /// - `underscoreRegionRange`: the range of the region, from its "_" to the end of the region code.
        /// - `primaryLanguage`: the first subtag, if it has 2 letters. For example, "sh" in "sh_HR".
        /// - `hasDelimiter`: whether the identifier has a "-" or "_"
        private static func normalizeCaseAndDelimiters(_ source: Span<UInt8>, into buffer: inout OutputSpan<UInt8>) -> (hyphenRegionStartIndex: Int?, underscoreRegionRange: Range<Int>?, primaryLanguage: TwoLetterCode?, hasDelimiter: Bool) {
            var hyphenRegionStartIndex: Int? = nil
            var underscoreRegionRange: Range<Int>? = nil
            var primaryLanguage: TwoLetterCode? = nil
            var hasDelimiter = false

            // 257 == _maxIdentifierLength
            var subtagStorage = InlineArray<257, UInt8>(repeating: 0)
            var subtagLength = 0
            var subtagHasDigits = false
            var hadRegion = false

            var i = 0
            while true {
                if i < source.count, source[i].isLetter {
                    subtagStorage[subtagLength] = hadRegion ? source[i]._uppercased : source[i]._lowercased
                    subtagLength += 1
                } else if i < source.count, source[i].isDigit {
                    subtagHasDigits = true
                    subtagStorage[subtagLength] = source[i]
                    subtagLength += 1
                } else {
                    // The end of the subtag
                    if subtagLength == 0 || (subtagStorage[0] != ._minus && subtagStorage[0] != ._underscore) {
                        // The first subtag. Stop reading if it has a digit.
                        if subtagHasDigits {
                            for j in 0..<subtagLength { buffer.append(subtagStorage[j]) }
                            break
                        }
                        if subtagLength == 2 {
                            primaryLanguage = TwoLetterCode(subtagStorage[0], subtagStorage[1])
                        }
                    } else if !hadRegion {
                        // `subtagLength` includes the delimiter.
                        if subtagLength == 3, !subtagHasDigits {
                            // A region code of 2 letters: the region code after "_" ("_US"), or the first region code after "-" ("en-GB"). Uppercase it.
                            if subtagStorage[0] == ._underscore {
                                underscoreRegionRange = buffer.count..<(buffer.count + subtagLength)
                                hadRegion = true
                                subtagStorage[1] = subtagStorage[1]._uppercased
                                subtagStorage[2] = subtagStorage[2]._uppercased
                            } else if hyphenRegionStartIndex == nil {
                                hyphenRegionStartIndex = buffer.count
                                subtagStorage[1] = subtagStorage[1]._uppercased
                                subtagStorage[2] = subtagStorage[2]._uppercased
                            }
                        } else if subtagLength == 4, subtagHasDigits {
                            // A region code of 3 digits, such as "_419" or "es-419".
                            if subtagStorage[0] == ._underscore {
                                underscoreRegionRange = buffer.count..<(buffer.count + subtagLength)
                                hadRegion = true
                            } else if hyphenRegionStartIndex == nil {
                                hyphenRegionStartIndex = buffer.count
                            }
                        } else if subtagLength == 5, !subtagHasDigits {
                            // A script of 4 letters. Uppercase its first letter: "-latn" becomes "-Latn".
                            subtagStorage[1] = subtagStorage[1]._uppercased
                        } else if subtagLength == 1, subtagStorage[0] == ._underscore {
                            // An empty region, as in "en__POSIX". The subtags after it are uppercase.
                            hadRegion = true
                        }

                        if !hadRegion {
                            subtagStorage[0] = ._minus
                        }
                    }

                    // Write everything else after the region as part of the variant.
                    buffer._append(copying: subtagStorage.span.extracting(0..<subtagLength))
                    subtagLength = 0

                    if i < source.count, source[i] == ._minus || source[i] == ._underscore {
                        hasDelimiter = true
                        subtagStorage[0] = source[i]
                        subtagLength = 1
                        subtagHasDigits = false
                    } else {
                        break
                    }
                }
                i += 1
            }

            // Copy the rest that we didn't change above
            if i < source.count {
                buffer._append(copying: source.extracting(i...))
                hasDelimiter = true
            }
            return (hyphenRegionStartIndex, underscoreRegionRange, primaryLanguage, hasDelimiter)
        }

        /// Replaces obsolete region and language codes.
        private static func updateObsoleteCodes(in buffer: inout OutputSpan<UInt8>, primaryLanguage: TwoLetterCode?, underscoreRegionStartIndex: Int?) {
            var language = primaryLanguage
            let updates = Locale.obsoleteCodeUpdates
            for i in updates.indices where updates[i].language == nil || updates[i].language == language {
                let update = updates[i]
                if !update.replacesLanguage {
                    replaceRegionCode(update.regionCode, with: update.to, in: &buffer, underscoreRegionStartIndex: underscoreRegionStartIndex)
                } else if hasRegionCode(update.regionCode, in: buffer.span, underscoreRegionStartIndex: underscoreRegionStartIndex) {
                    overwrite(&buffer, at: 0, with: update.to)
                    language = update.to
                }
            }
        }

        /// Removes the region code after the language if it is the same as the region code in the end.
        /// For example, "en-GB_GB" becomes "en_GB".
        // TODO: Consider removing support for en-GB_GB as it is not a valid form
        private static func removeRepeatedRegionCode(in buffer: inout OutputSpan<UInt8>, hyphenRegionStartIndex: Int, underscoreRegionStartIndex: Int) {
            let languageRegion = TwoLetterCode(buffer.span.extracting((hyphenRegionStartIndex + 1)...))
            let region = TwoLetterCode(buffer.span.extracting((underscoreRegionStartIndex + 1)...))
            if languageRegion == region {
                buffer.removeSubrange(hyphenRegionStartIndex..<(hyphenRegionStartIndex + 3))
            }
        }

        /// Replaces the region code `old` with `new` in the region
        private static func replaceRegionCode(_ old: TwoLetterCode, with new: TwoLetterCode, in buffer: inout OutputSpan<UInt8>, underscoreRegionStartIndex: Int?) {
            if let hyphenIndex = firstHyphenIndex(before: old, in: buffer.span) {
                overwrite(&buffer, at: hyphenIndex + 1, with: new)
            }
            if let underscoreRegionStartIndex, TwoLetterCode(buffer.span.extracting((underscoreRegionStartIndex + 1)...)) == old {
                overwrite(&buffer, at: underscoreRegionStartIndex + 1, with: new)
            }
        }

        /// Returns whether `code` is in the region
        private static func hasRegionCode(_ code: TwoLetterCode, in buffer: Span<UInt8>, underscoreRegionStartIndex: Int?) -> Bool {
            if firstHyphenIndex(before: code, in: buffer) != nil {
                return true
            }
            guard let underscoreRegionStartIndex else { return false }
            return TwoLetterCode(buffer.extracting((underscoreRegionStartIndex + 1)...)) == code
        }

        /// Returns the index of the first "-" followed by `code` in `buffer`. The match can be anywhere, as in "en_US-UK".
        /// Returns `nil` if a letter or digit follows the first match, and does not look for a later match. This matches CoreFoundation.
        private static func firstHyphenIndex(before code: TwoLetterCode, in buffer: Span<UInt8>) -> Int? {
            guard buffer.count >= 3 else { return nil }
            for i in 0...(buffer.count - 3) where buffer[i] == ._minus && buffer[i + 1] == code.byte0 && buffer[i + 2] == code.byte1 {
                return i + 3 == buffer.count || !buffer[i + 3].isAlphanumeric ? i : nil
            }
            return nil
        }

        private static func overwrite(_ main: inout OutputSpan<UInt8>, at position: Int, with replacement: TwoLetterCode) {
            main[position] = replacement.byte0
            main[position + 1] = replacement.byte1
        }

        // MARK: - Prefix matching

        // Case-insensitive prefix match to map 3-letter & obsolete ISO 639 codes, plus obsolete RFC 3066 codes, to canonical prefix.
        private static func canonicalizeLanguagePrefix(_ source: Span<UInt8>, forLocalizationMatching: Bool) -> (keyLength: Int, result: String)? {
            guard source.count > 0 else { return nil }

            // no need to match beyond the known longest key
            var limit = min(Locale._maxLocaleStringPrefixToCanonicalKeyLength, source.count)
            for i in 0..<limit where source[i] == ._underscore {
                limit = i
                break
            }

            // 10 == _maxLocaleStringPrefixToCanonicalKeyLength
            var lowered = InlineArray<10, UInt8>(repeating: 0)
            for i in 0..<limit {
                lowered[i] = source[i]._lowercased
            }

            // Try the longest prefix first
            for length in stride(from: limit, through: 1, by: -1) {
                if length < source.count, source[length].isAlphanumeric {
                    continue
                }
                let candidate = lowered.span.extracting(0..<length)
                // Localization matching only replaces the 3-letter codes in `iso639ThreeLetterCodeToTwoLetterCode`.
                if let result = (forLocalizationMatching ? Locale.iso639ThreeLetterCodeToTwoLetterCode(candidate) : Locale.localeStringPrefixToCanonical(candidate)) {
                    return (length, result)
                }
            }
            return nil
        }

        /// Appends `alias`, a language alias with a script or a region, such as "sr_Latn" or "fa_AF", combined with the rest of `identifier`, as CLDR's rules for language aliases do: the script and region of `identifier` take precedence over those of `alias`, and the variants of `identifier` are kept. For example, with the alias "sr_Latn", "sh_RS" becomes "sr_Latn_RS" and "sh_Cyrl_RS" becomes "sr_Cyrl_RS"; with the alias "fa_AF", "prs" becomes "fa_AF" and "prs_IR" becomes "fa_IR".
        private static func appendAlias(_ alias: Span<UInt8>, combinedWith identifier: Span<UInt8>, into output: inout OutputSpan<UInt8>) {
            let aliasRanges = componentRanges(of: alias)
            let identifierRanges = componentRanges(of: identifier)
            if let language = aliasRanges.language {
                output._append(copying: alias.extracting(language))
            }
            // A part of `identifier` keeps the delimiter before it, which the rest of canonicalization looks at.
            if let script = identifierRanges.script {
                output._append(copying: identifier.extracting((script.lowerBound - 1)..<script.upperBound))
            } else if let script = aliasRanges.script {
                output.append(._underscore)
                output._append(copying: alias.extracting(script))
            }
            if let region = identifierRanges.region {
                output._append(copying: identifier.extracting((region.lowerBound - 1)..<region.upperBound))
            } else if let region = aliasRanges.region {
                output.append(._underscore)
                output._append(copying: alias.extracting(region))
            }
            if let variant = identifierRanges.variant {
                output._append(copying: identifier.extracting((variant.lowerBound - 1)...))
            }
        }

        /// Returns the default codes of the language of `identifier`, for example "-Latn" for "en-Latn_US".
        /// Returns `nil` if we can't find the language tag
        static func defaultCodesToRemove(forLanguageOf identifier: Span<UInt8>) -> (first: String, second: String?)? {
            var end = 0
            while end < identifier.count, identifier[end].isLetter {
                end += 1
            }
            guard end == 2 || end == 3, end < identifier.count, identifier[end] == ._minus else {
                return nil
            }
            let language = identifier.extracting(0..<end)
            guard let first = Locale.defaultScript(forLanguage: language) else {
                return nil
            }
            return (first, Locale.secondDefaultCode(forLanguage: language))
        }

        /// Removes the first occurrence of `substring` from `main`, if there is one.
        static func removeFirst(_ substring: String, from main: inout OutputSpan<UInt8>) {
            if let found = main.span.firstRange(of: substring.utf8Span.span) {
                main.removeSubrange(found)
            }
        }

        // MARK: - BCP 47 language tags

        /// Returns whether the subtag at `index` in `tag` is a singleton
        /// For example, "u" in "u-ca-chinese" and "x" in "x-foo"
        static func isSingleton(_ tag: Span<UInt8>, at index: Int) -> Bool {
            tag[index].isAlphanumeric && (index + 1 == tag.count || tag[index + 1] == ._minus)
        }

        /// Returns `endIndex`, the index of the next "-" or "_" from `start`, or the end of `s`, and the number of letters and digits from `start` to `endIndex`.
        static func scanSegment(_ s: Span<UInt8>, fromIndex start: Int) -> (endIndex: Int, letterCount: Int, digitCount: Int) {
            var end = start
            var letterCount = 0
            var digitCount = 0
            while end < s.count, s[end] != ._minus, s[end] != ._underscore {
                if s[end].isLetter {
                    letterCount += 1
                } else if s[end].isDigit {
                    digitCount += 1
                }
                end += 1
            }
            return (end, letterCount, digitCount)
        }

        /// The parts of a base identifier, in their order.
        private enum Part: Int, Comparable {
            case language, extendedLanguage, script, region, variant
            static func < (lhs: Part, rhs: Part) -> Bool { lhs.rawValue < rhs.rawValue }
        }

        static let privateUseSingleton = UInt8(ascii: "x")
        static let unicodeExtensionSingleton = UInt8(ascii: "u")

        /// A language or region code of 2 ASCII bytes, such as "sh" or "US".
        struct TwoLetterCode: ExpressibleByStringLiteral, Equatable {
            let byte0: UInt8
            let byte1: UInt8

            init(_ byte0: UInt8, _ byte1: UInt8) {
                self.byte0 = byte0
                self.byte1 = byte1
            }

            init(stringLiteral value: StaticString) {
                precondition(value.utf8CodeUnitCount == 2, "Tag must be exactly 2 bytes")
                let p = value.utf8Start
                byte0 = p[0]
                byte1 = p[1]
            }

            init(_ span: Span<UInt8>) {
                precondition(span.count >= 2)
                self.byte0 = span[0]
                self.byte1 = span[1]
            }
        }

        private static let _maxIdentifierLength = 257

        // MARK: - ASCII helpers

        /// Returns whether `lhs` comes before `rhs` in byte order, comparing ASCII letters in uppercase.
        private static func precedesInUppercase(_ lhs: Span<UInt8>, _ rhs: Span<UInt8>) -> Bool {
            for i in 0..<min(lhs.count, rhs.count) where lhs[i]._uppercased != rhs[i]._uppercased {
                return lhs[i]._uppercased < rhs[i]._uppercased
            }
            return lhs.count < rhs.count
        }
    }
}
