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

import Testing

#if canImport(TestSupport)
import TestSupport
#endif

#if FOUNDATION_FRAMEWORK
@testable import Foundation
#else
@testable import FoundationEssentials
@testable import FoundationInternationalization
#endif // FOUNDATION_FRAMEWORK

@Suite("Locale Likely Subtags", .tags(.locale))
private struct LocaleLikelySubtagsTests {
    // The expected values are the results of `uloc_addLikelySubtags` and `uloc_minimizeSubtags`.
    static let cases: [(identifier: String, maximal: String, minimal: String)] = [
        // Language only
        ("en", "en_Latn_US", "en"),
        ("sr", "sr_Cyrl_RS", "sr"),
        ("fil", "fil_Latn_PH", "fil"),

        // Language and region
        ("en_US", "en_Latn_US", "en"),
        ("en_GB", "en_Latn_GB", "en_GB"),
        ("zh_TW", "zh_Hant_TW", "zh_TW"),
        ("sr_ME", "sr_Latn_ME", "sr_ME"),
        ("es_419", "es_Latn_419", "es_419"),

        // Language and script
        ("zh_Hant", "zh_Hant_TW", "zh_TW"),
        ("sr_Latn", "sr_Latn_RS", "sr_Latn"),

        // Language, script and region. A script that the language uses by default stays.
        ("en_Latn_US", "en_Latn_US", "en"),
        ("zh_Hant_TW", "zh_Hant_TW", "zh_TW"),
        ("sr_Cyrl_ME", "sr_Cyrl_ME", "sr_Cyrl_ME"),
        ("ko_Hang_KR", "ko_Hang_KR", "ko_Hang"),

        // No language: the script and region decide the language
        ("", "en_Latn_US", "en"),
        ("und", "en_Latn_US", "en"),
        ("und_Arab", "ar_Arab_EG", "ar"),
        ("und_Arab_AF", "fa_Arab_AF", "fa_AF"),
        ("und_419", "es_Latn_419", "es_419"),

        // Variants and keywords stay
        ("ca_ES_VALENCIA", "ca_Latn_ES_VALENCIA", "ca__VALENCIA"),
        // The variants keep their order.
        ("sl_IT_ROZAJ_BISKE", "sl_Latn_IT_ROZAJ_BISKE", "sl_IT_ROZAJ_BISKE"),
        ("de_DE_PINYIN_1901", "de_Latn_DE_PINYIN_1901", "de__PINYIN_1901"),
        ("de_AT_1996", "de_Latn_AT_1996", "de_AT_1996"),
        ("en@calendar=chinese", "en_Latn_US@calendar=chinese", "en@calendar=chinese"),

        // A language with an alias
        ("nob", "nb_Latn_NO", "nb"),

        // A 4-letter language is a script, as in "und_Hant" of UTS #35. ICU returns "en_hant_US" and "en_Hant" instead.
        ("Hant", "zh_Hant_TW", "zh_TW"),
        // "Zzzz" and "ZZ" mean unknown
        ("en_Zzzz", "en_Latn_US", "en"),
        ("en_ZZ", "en_Latn_US", "en"),

        // A language without likely subtags stays as it is
        ("xx", "xx", "xx"),
        ("root", "root", "root"),
        ("abcdefgh_US", "abcdefgh_US", "abcdefgh_US"),
    ]

    @Test func likelySubtags() {
        for (identifier, maximal, minimal) in Self.cases {
            let canonicalized = Locale.CanonicalizedIdentifier(canonicalizing: identifier, stripsDefaultScripts: false)
            #expect(canonicalized.icuIdentifierWithLikelySubtags == maximal, "maximal of \"\(identifier)\"")
            #expect(canonicalized.icuIdentifierWithMinimalSubtags == minimal, "minimal of \"\(identifier)\"")
        }
    }

    // The expected values are the results of `uloc_addLikelySubtags`.
    @Test func likelySubtagsOfLocaleIdentifier() {
        let cases = [
            // A BCP 47 extension or private use becomes keywords.
            ("en-u-nu-thai", "en_Latn_US@numbers=thai"),
            ("zh-Hant-TW-u-ca-chinese", "zh_Hant_TW@calendar=chinese"),
            ("en-x-private", "en_Latn_US@x=private"),
            // A default script stays.
            ("sr-Cyrl-ME-u-nu-latn", "sr_Cyrl_ME@numbers=latn"),
            ("sr_Cyrl_ME", "sr_Cyrl_ME"),
        ]
        for (localeID, maximal) in cases {
            #expect(Locale.CanonicalizedIdentifier.icuIdentifierWithLikelySubtags(for: localeID) == maximal, "maximal of \"\(localeID)\"")
        }
    }
}
