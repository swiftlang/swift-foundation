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
import _FoundationInternationalizationData
#endif // FOUNDATION_FRAMEWORK

@Suite("Encoded Locale Subtags", .tags(.locale))
private struct EncodedLocaleSubtagsTests {
    @Test func encodingKeepsTheSubtags() throws {
        let cases = [
            ("aa", "aa"),
            ("ZZZ", "zzz"),
            ("fil_Aaaa_AA", "fil_Aaaa_AA"),
            ("en_Zzzy_ZY", "en_Zzzy_ZY"),
            ("es_000", "es_000"),
            ("es_999", "es_999"),
            // "Zzzz" (unknown script) and "ZZ" (unknown region) are encoded as no script and no region.
            ("en_Zzzz_ZZ", "en"),
            // However any 4-letter language will be encoded the script, even "Zzzz"
            ("ZZZZ", "und_Zzzz"),
        ]
        for (identifier, expected) in cases {
            let canonicalized = Locale.CanonicalizedIdentifier(canonicalizing: identifier, stripsDefaultScripts: false)
            let subtags = try #require(EncodedLocaleSubtags(canonicalized), "\"\(identifier)\"")
            #expect(canonicalized.icuIdentifier(replacingSubtagsWith: subtags) == expected, "\"\(identifier)\"")
        }
    }

    @Test func invalidSubtags() {
        for identifier in ["e", "e1", "abcdefgh", "und_USA", "und_4a9"] {
            #expect(EncodedLocaleSubtags(Locale.CanonicalizedIdentifier(canonicalizing: identifier, stripsDefaultScripts: false)) == nil, "\"\(identifier)\"")
        }
    }

    @Test func likelySubtagsInData() throws {
        let cases: [(identifier: String, likely: String?)] = [
            // A language alone
            ("es", "es_Latn_ES"),
            // A language with a script or a region, and "und"
            ("sr_ME", "sr_Latn_ME"),
            ("und_419", "es_Latn_419"),
            ("und", "en_Latn_US"),
            // Not in the data
            ("xx", nil),
            ("es_Latn", nil),
        ]
        for (identifier, likely) in cases {
            let canonicalized = Locale.CanonicalizedIdentifier(canonicalizing: identifier, stripsDefaultScripts: false)
            let subtags = try #require(EncodedLocaleSubtags(canonicalized), "\"\(identifier)\"")
            #expect(subtags.likelySubtagsInData.map { canonicalized.icuIdentifier(replacingSubtagsWith: $0) } == likely, "\"\(identifier)\"")
        }
    }
}
