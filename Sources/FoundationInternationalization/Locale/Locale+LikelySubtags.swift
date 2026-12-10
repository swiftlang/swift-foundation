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

#if canImport(_FoundationInternationalizationData)
internal import _FoundationInternationalizationData
#endif

extension Locale.CanonicalizedIdentifier {
    /// Returns `localeID` as an ICU identifier with the likely script and region added, for example `en_Latn_US@numbers=thai` for `en-u-nu-thai`.
    static func icuIdentifierWithLikelySubtags(for localeID: String) -> String {
        let canonicalized = Self(languageTag: localeID, stripsDefaultScripts: false) ?? Self(canonicalizing: localeID, stripsDefaultScripts: false)
        return canonicalized.icuIdentifierWithLikelySubtags
    }

    /// The ICU identifier with the likely script and region added, for example `en_Latn_US` for `en`.
    /// Returns `icuIdentifier` if there are no likely subtags for it in the data.
    var icuIdentifierWithLikelySubtags: String {
        guard let encodedSubtags = EncodedLocaleSubtags(self), let maximized = Self.maximized(encodedSubtags) else {
            return icuIdentifier
        }
        return icuIdentifier(replacingSubtagsWith: maximized)
    }

    /// The ICU identifier without the likely script and region, for example `en` for `en_Latn_US`.
    /// Returns `icuIdentifier` if there are no likely subtags for it in the data.
    var icuIdentifierWithMinimalSubtags: String {
        guard let encodedSubtags = EncodedLocaleSubtags(self), let minimized = Self.minimized(encodedSubtags) else {
            return icuIdentifier
        }
        return icuIdentifier(replacingSubtagsWith: minimized)
    }

    /// Returns `subtags` with the likely script and region added, or `nil` if there are none in the data.
    private static func maximized(_ subtags: EncodedLocaleSubtags) -> EncodedLocaleSubtags? {
        // Try the identifier with the most subtags first. Skip an identifier that is the same as one before it.
        if subtags.script != nil, subtags.region != nil, let result = likelySubtags(of: subtags, keepingScript: true, keepingRegion: true) {
            return result
        }
        if subtags.script != nil, let result = likelySubtags(of: subtags, keepingScript: true, keepingRegion: false) {
            return result
        }
        if subtags.region != nil, let result = likelySubtags(of: subtags, keepingScript: false, keepingRegion: true) {
            return result
        }
        return likelySubtags(of: subtags, keepingScript: false, keepingRegion: false)
    }

    /// Returns the likely subtags of `subtags` without its script, its region, or both, but with the script and region of `subtags` if it has them.
    private static func likelySubtags(of subtags: EncodedLocaleSubtags, keepingScript: Bool, keepingRegion: Bool) -> EncodedLocaleSubtags? {
        let key = EncodedLocaleSubtags(language: subtags.language, script: keepingScript ? subtags.script : nil, region: keepingRegion ? subtags.region : nil)
        guard let likely = key.likelySubtagsInData else {
            return nil
        }
        return EncodedLocaleSubtags(language: likely.language, script: subtags.script ?? likely.script, region: subtags.region ?? likely.region)
    }

    /// Returns `subtags` without the script and region that `maximized(_:)` adds again, or `nil` if there are none in the data.
    private static func minimized(_ subtags: EncodedLocaleSubtags) -> EncodedLocaleSubtags? {
        // Implementation follows Remove Likely Subtags of UTS #35.
        guard let maximal = maximized(subtags) else {
            return nil
        }
        // Try the shortest result first: the language, then the language and region, then the language and script.
        let language = EncodedLocaleSubtags(language: maximal.language, script: nil, region: nil)
        if maximized(language) == maximal {
            return language
        }
        let languageAndRegion = EncodedLocaleSubtags(language: maximal.language, script: nil, region: maximal.region)
        if maximized(languageAndRegion) == maximal {
            return languageAndRegion
        }
        let languageAndScript = EncodedLocaleSubtags(language: maximal.language, script: maximal.script, region: nil)
        if maximized(languageAndScript) == maximal {
            return languageAndScript
        }
        return maximal
    }

    /// Returns the ICU identifier with the language, script and region of `subtags`, and the same variants and keywords.
    func icuIdentifier(replacingSubtagsWith subtags: EncodedLocaleSubtags) -> String {
        // The output has the variants and keywords of the identifier, plus at most 13 bytes:
        // the language (3), "_", the script (4), "_", the region (3), and one "_" for a missing region before a variant.
        return String(_capacity: identifier.utf8.count + 13) { output in
            let identifier = identifier.utf8.span
            output.append(subtags.language)
            if let script = subtags.script {
                output.append(._underscore)
                output.append(script)
            }
            if let region = subtags.region {
                output.append(._underscore)
                output.append(region)
            }
            // Copy the variants in their order, uppercased, like Add and Remove Likely Subtags of UTS #35.
            if let variant = componentRanges.variant {
                if subtags.region == nil {
                    output.append(._underscore)
                }
                var startsSubtag = true
                for i in variant {
                    let byte = identifier[i]
                    if byte == ._underscore || byte == ._minus {
                        startsSubtag = true
                        continue
                    }
                    if startsSubtag {
                        output.append(._underscore)
                        startsSubtag = false
                    }
                    output.append(byte._uppercased)
                }
            }
            // Copy the "@key=value;..." section, which starts with the "@" before the first key.
            if let first = keywordRanges.first, let last = keywordRanges.last {
                output._append(copying: identifier.extracting((first.key.lowerBound - 1)..<last.value.upperBound))
            }
        }
    }
}

extension EncodedLocaleSubtags {
    /// Creates the language, script and region of `canonicalized` to look up likely subtags for. Returns `nil` if there is nothing to look up.
    init?(_ canonicalized: Locale.CanonicalizedIdentifier) {
        let identifier = canonicalized.identifier.utf8.span
        let ranges = canonicalized.componentRanges
        let language: Span<UInt8>? = if let range = ranges.language { identifier.extracting(range) } else { nil }
        let script: Span<UInt8>? = if let range = ranges.script { identifier.extracting(range) } else { nil }
        let region: Span<UInt8>? = if let range = ranges.region { identifier.extracting(range) } else { nil }
        self.init(language: language, script: script, region: region)
    }
}
