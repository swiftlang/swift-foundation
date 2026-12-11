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
#elseif canImport(FoundationInternationalization)
@testable import FoundationEssentials
@testable import FoundationInternationalization
#endif // FOUNDATION_FRAMEWORK

// MARK: - Preferred localizations

private struct PreferredLocalizationsCase : Sendable, CustomTestStringConvertible {
    let available: [String]
    let preferences: [String]
    let expected: [String]

    var testDescription: String {
        "\(preferences) in \(available)"
    }
}

private let portugueseCases: [PreferredLocalizationsCase] = [
    // pt is used if it is present
    PreferredLocalizationsCase(available: ["en", "fr", "de", "pt", "pt_PT"], preferences: ["pt"], expected: ["pt"]),
    // For Portuguese in Portugal, pt is a fallback if it is present in the bundle
    PreferredLocalizationsCase(available: ["en", "fr", "de", "pt", "pt_PT"], preferences: ["pt_PT"], expected: ["pt_PT", "pt"]),
    // If only pt_PT is present, pt falls back to pt_PT
    PreferredLocalizationsCase(available: ["en", "fr", "de", "pt_PT"], preferences: ["pt"], expected: ["pt_PT"]),
]

private let chineseCases: [PreferredLocalizationsCase] = [
    // zh-Hant does not fall back to zh
    PreferredLocalizationsCase(available: ["en", "fr", "de", "zh"], preferences: ["zh_Hant"], expected: ["en"]),
    // zh-Hans falls back to zh
    PreferredLocalizationsCase(available: ["en", "fr", "de", "zh"], preferences: ["zh-Hans"], expected: ["zh"]),
    // zh-Hant in the preferences uses zh-Hant if it is present
    PreferredLocalizationsCase(available: ["en", "fr", "de", "zh-Hant"], preferences: ["zh-Hant"], expected: ["zh-Hant"]),
    // zh-Hant in the preferences uses zh_TW if it is present
    PreferredLocalizationsCase(available: ["en", "fr", "de", "zh_TW"], preferences: ["zh-Hant"], expected: ["zh_TW"]),
    // zh_TW in the preferences uses zh-Hant if it is present
    PreferredLocalizationsCase(available: ["en", "fr", "de", "zh-Hant"], preferences: ["zh_TW"], expected: ["zh-Hant"]),
    // zh_TW in the preferences and as an lproj is used, even though - is different from _
    PreferredLocalizationsCase(available: ["en", "fr", "de", "zh-TW"], preferences: ["zh_TW"], expected: ["zh-TW"]),
    // zh-Hans in the preferences uses zh_CN
    PreferredLocalizationsCase(available: ["en", "fr", "de", "zh_CN", "zh_TW"], preferences: ["zh-Hans"], expected: ["zh_CN"]),
    // zh_HK falls back to zh-Hant
    PreferredLocalizationsCase(available: ["en", "fr", "de", "zh_CN", "zh_TW", "zh-Hant"], preferences: ["zh_HK"], expected: ["zh-Hant"]),
]

private let englishCases: [PreferredLocalizationsCase] = [
    // en_IN is used if present, with its fallbacks
    PreferredLocalizationsCase(available: ["en", "en_IN", "en_GB", "fr", "de", "zh_TW"], preferences: ["en_IN"], expected: ["en_IN", "en_GB", "en"]),
    PreferredLocalizationsCase(available: ["en", "en_GB", "fr", "de", "zh_TW"], preferences: ["en_IN"], expected: ["en_GB", "en"]),
    PreferredLocalizationsCase(available: ["en", "fr", "de", "zh_TW"], preferences: ["en_IN"], expected: ["en"]),
]

private let spanishCases: [PreferredLocalizationsCase] = [
    // Fallback from es_MX to es
    PreferredLocalizationsCase(available: ["es", "es_MX", "English", "en_GB"], preferences: ["es_MX", "es"], expected: ["es_MX", "es"]),
    // Fallback from es_MX to Spanish
    PreferredLocalizationsCase(available: ["Spanish", "es_MX", "English", "en_GB"], preferences: ["es_MX"], expected: ["es_MX", "Spanish"]),
    PreferredLocalizationsCase(available: ["Spanish", "English", "en_GB"], preferences: ["es_MX"], expected: ["Spanish"]),
]

private let oldAndNewNames: [(old: String, new: String)] = [
    ("English", "en"),
    ("French", "fr"),
    ("German", "de"),
    ("Italian", "it"),
    ("Dutch", "nl"),
    ("Spanish", "es"),
    ("Japanese", "ja"),
]

private func backslashes(_ count: Int) -> String {
    String(repeating: "\\", count: count)
}

@Suite("Bundle Preferred Localizations")
private struct BundlePreferredLocalizationsTests {
    @Test func fallbacks() {
        let result = Bundle.preferredLocalizations(from: ["en", "fr", "de"], forPreferences: ["en_GB", "en_IN"])
        #expect(result == ["en"])
    }

    @Test func fallbacksWithOldNames() {
        let result = Bundle.preferredLocalizations(from: ["English", "fr", "de"], forPreferences: ["en_GB", "fr", "en_IN"])
        #expect(result == ["English"])
    }

    @Test
    func fallbacksPortuguese() {
        for testCase in portugueseCases {
            #expect(Bundle.preferredLocalizations(from: testCase.available, forPreferences: testCase.preferences) == testCase.expected, "\(testCase)")
        }
    }

    @Test
    func fallbacksChinese() {
        for testCase in chineseCases {
            #expect(Bundle.preferredLocalizations(from: testCase.available, forPreferences: testCase.preferences) == testCase.expected, "\(testCase)")
        }
    }

    @Test
    func fallbacksEnglish() {
        for testCase in englishCases {
            #expect(Bundle.preferredLocalizations(from: testCase.available, forPreferences: testCase.preferences) == testCase.expected, "\(testCase)")
        }
    }

    @Test
    func fallbacksSpanish() {
        for testCase in spanishCases {
            #expect(Bundle.preferredLocalizations(from: testCase.available, forPreferences: testCase.preferences) == testCase.expected, "\(testCase)")
        }
    }

    @Test func fallbacksTotalBackstop() {
        // Nothing matches, so the only localization is used
        let result = Bundle.preferredLocalizations(from: ["fr"], forPreferences: ["es"])
        #expect(result == ["fr"])
    }

    @Test func fallbacksWithReallyLongList() {
        let preferences = ["hi-IN", "hin", "hi", "hu-HU", "hun", "hu", "it-IT", "ita", "it", "pt-BR", "por", "pt", "ru-RU", "rus", "bul", "bg", "cs-CZ", "ces", "cs", "da-DK", "dan", "da", "el-GR", "ell", "el", "en", "et-EE", "est", "et", "lv", "nl-NL", "nld", "nl", "no-NO", "nb-NO", "nob", "nb", "pl-PL", "pol", "pl", "pt-PT", "ro-RO", "ron", "ru", "ta-LK", "tam", "ta", "te-SG", "tel", "te", "tr-TR", "tur", "tr", "uk-UA", "ukr", "uk", "bg-BG", "bul", "bg", "cs-CZ", "ces", "cs", "da-DK", "dan", "da", "el-GR", "ell", "el", "et-EE", "est", "et", "fi-FI", "fin", "fi", "hr-HR", "hrv", "hr", "is-IS", "isl", "is", "lt-LT", "lit", "lt", "lv-LV", "lav", "ro", "sl-SI", "slv", "sl", "sr-RS", "srp", "sr", "sv-SE", "swe", "sv", "fr-CA", "fra", "fr", "fr-FR"]
        let result = Bundle.preferredLocalizations(from: ["swe"], forPreferences: preferences)
        #expect(result == ["swe"])
    }

    @Test func fallbacksWithReallyLongName() {
        // The ultimate fallback is en_US. The localizations have English in the list, so it is the result when the search fails.
        let preferences = Array(repeating: "zh-Hant-US", count: 63)
        let result = Bundle.preferredLocalizations(from: ["es", "es_MX", "English", "en_GB"], forPreferences: preferences)
        #expect(result == ["English"])
    }

    @Test
    func nonCanonicalizableString() {
        for preferences in [["en"], ["漢語"]] {
            let expected = "漢語"
            let result = Bundle.preferredLocalizations(from: [expected], forPreferences: preferences)
            #expect(result == [expected], "\(preferences)")
        }
    }

    @Test func longMalformedLocalizations() {
        // Identifiers that are much longer than any locale identifier, with characters that can never be in one. They come from malformed lproj directory names. Looking up the preferred one must not crash.
        let localizations = [
            backslashes(10) + "?J" + backslashes(13) + "A|" + backslashes(12) + "cpn," + backslashes(1) + "conen.lproen",
            "zh_H" + backslashes(6) + "?J~`" + backslashes(11) + "@|" + backslashes(12) + "con@" + backslashes(1) + "cones.lproen",
            "zh_H" + backslashes(6) + "?J" + backslashes(13) + "@|" + backslashes(9) + "\u{14}" + backslashes(2) + "con@" + backslashes(1) + "cones.lproen",
            "zh_H" + backslashes(6) + "?J" + backslashes(13) + "@|" + backslashes(6) + "\u{1C}" + backslashes(5) + "con@" + backslashes(1) + "cones.lproen",
            backslashes(10) + "?J" + backslashes(9) + "\n" + backslashes(3) + "@|" + backslashes(12) + "coo@" + backslashes(1) + "conen.lproen",
            "zh_H" + backslashes(6) + "?J" + backslashes(38) + "@|" + backslashes(12) + "con@" + backslashes(1) + "cones.lproen",
            "zh_H" + backslashes(6) + "?J" + backslashes(13) + "@|" + backslashes(12) + "con@" + backslashes(1) + "cones.lproen",
            "zh_H" + backslashes(6) + "H" + backslashes(6) + "H" + backslashes(6) + "H" + backslashes(6) + "H" + backslashes(6) + "H" + backslashes(6) + "H" + backslashes(6) + "?J" + backslashes(13) + "@|" + backslashes(12) + "con@" + backslashes(1) + "cones.lproen",
        ]
        #expect(localizations.contains { $0.utf8.count > 64 })

        // The result is one or more of the localizations, and never empty
        for preferred in [localizations[0], localizations[7], localizations[5]] {
            let result = Bundle.preferredLocalizations(from: localizations, forPreferences: [preferred])
            #expect(!result.isEmpty)
            #expect(result.allSatisfy { localizations.contains($0) })
        }

        // A long identifier among the preferences, with short ones available
        let longPreference = String(repeating: "x", count: 200)
        let result = Bundle.preferredLocalizations(from: ["en", "fr"], forPreferences: [longPreference])
        #expect(!result.isEmpty)
        #expect(result.allSatisfy { ["en", "fr"].contains($0) })
    }

    @Test
    func usingOldNameWithNewName() {
        for (oldName, newName) in oldAndNewNames {
            // The old names in the localizations, the new name in the preferences
            let fromNewName = Bundle.preferredLocalizations(from: oldAndNewNames.map(\.old), forPreferences: [newName])
            #expect(fromNewName == [oldName], "old: \(oldName), new: \(newName)")

            // The other direction
            let fromOldName = Bundle.preferredLocalizations(from: oldAndNewNames.map(\.new), forPreferences: [oldName])
            #expect(fromOldName == [newName], "old: \(oldName), new: \(newName)")
        }
    }
}

// MARK: - Bundle localizations

/// A bundle with an Info.plist that has a development region, and one or two lproj directories next to an optional Base.lproj.
private struct DevelopmentRegionInsertionCase : Sendable, CustomTestStringConvertible {
    let developmentRegion: String
    let firstLProj: String
    let secondLProj: String?
    let shouldHaveDevelopmentRegion: Bool

    var lprojs: [String] {
        [firstLProj] + (secondLProj.map { [$0] } ?? [])
    }

    var testDescription: String {
        "development region \(developmentRegion), lprojs \(lprojs), expecting it to be added: \(shouldHaveDevelopmentRegion)"
    }
}

private let developmentRegionInsertionCases: [DevelopmentRegionInsertionCase] = [
    // Normal cases where the development region is inserted, because there clearly is no matching lproj
    .init(developmentRegion: "English", firstLProj: "fr", secondLProj: nil, shouldHaveDevelopmentRegion: true),
    .init(developmentRegion: "French", firstLProj: "en", secondLProj: nil, shouldHaveDevelopmentRegion: true),

    // These cases all have clear matches, so the development region is not inserted
    .init(developmentRegion: "English", firstLProj: "en", secondLProj: "fr", shouldHaveDevelopmentRegion: false),
    .init(developmentRegion: "English", firstLProj: "English", secondLProj: "fr", shouldHaveDevelopmentRegion: true),
    .init(developmentRegion: "en", firstLProj: "English", secondLProj: "fr", shouldHaveDevelopmentRegion: false),
    .init(developmentRegion: "en", firstLProj: "en", secondLProj: "fr", shouldHaveDevelopmentRegion: true),
    .init(developmentRegion: "French", firstLProj: "en", secondLProj: "fr", shouldHaveDevelopmentRegion: false),
    .init(developmentRegion: "French", firstLProj: "English", secondLProj: "French", shouldHaveDevelopmentRegion: true),

    // A bundle developed in generic English, with more specific versions, has the development region inserted
    .init(developmentRegion: "English", firstLProj: "en_GB", secondLProj: "en_AU", shouldHaveDevelopmentRegion: true),
    .init(developmentRegion: "en", firstLProj: "en_GB", secondLProj: "en_AU", shouldHaveDevelopmentRegion: true),
    .init(developmentRegion: "pt", firstLProj: "pt_PT", secondLProj: nil, shouldHaveDevelopmentRegion: true),

    // A more specific version of English matches other specific versions of English
    .init(developmentRegion: "en_AU", firstLProj: "en_US", secondLProj: "en_GB", shouldHaveDevelopmentRegion: true),

    // Different representations of the same locale match
    .init(developmentRegion: "en-US", firstLProj: "en_US", secondLProj: "fr", shouldHaveDevelopmentRegion: false),

    // If the development region is specific, but there is an lproj for a more generic version of that language, the more specific development region is still inserted
    .init(developmentRegion: "pt_PT", firstLProj: "pt", secondLProj: nil, shouldHaveDevelopmentRegion: true),

    // If a version of US English is already known, the development region is not added
    .init(developmentRegion: "en_US", firstLProj: "English", secondLProj: "fr", shouldHaveDevelopmentRegion: false),
    .init(developmentRegion: "en_US", firstLProj: "en", secondLProj: "fr", shouldHaveDevelopmentRegion: false),
    .init(developmentRegion: "en_GB", firstLProj: "en", secondLProj: "fr", shouldHaveDevelopmentRegion: true),
    .init(developmentRegion: "en_GB", firstLProj: "en_001", secondLProj: "fr", shouldHaveDevelopmentRegion: true),

    // The development region is not added if the default, more generic, language is already known
    .init(developmentRegion: "pt_BR", firstLProj: "pt", secondLProj: nil, shouldHaveDevelopmentRegion: false),
    .init(developmentRegion: "de_DE", firstLProj: "de", secondLProj: nil, shouldHaveDevelopmentRegion: false),
    .init(developmentRegion: "de_DE", firstLProj: "German", secondLProj: nil, shouldHaveDevelopmentRegion: false),
    .init(developmentRegion: "German", firstLProj: "de_DE", secondLProj: nil, shouldHaveDevelopmentRegion: false),
]

private struct BundleLocalizationsListCase : Sendable, CustomTestStringConvertible {
    let developmentRegion: String?
    let localizations: [String]?
    let expected: Set<String>

    var plist: [String : Any] {
        var result: [String : Any] = [:]
        if let developmentRegion {
            result["CFBundleDevelopmentRegion"] = developmentRegion
        }
        if let localizations {
            result["CFBundleLocalizations"] = localizations
        }
        return result
    }

    var testDescription: String {
        "development region \(developmentRegion ?? "none"), CFBundleLocalizations \(localizations ?? [])"
    }
}

private let bundleLocalizationsListCases: [BundleLocalizationsListCase] = [
    // Only the lproj directories
    .init(developmentRegion: nil, localizations: nil, expected: ["Base", "en", "en_GB", "en_IN", "es"]),
    // fr is not an lproj, but Base.lproj is. Base.lproj contains French strings, so this bundle supports French.
    .init(developmentRegion: "fr", localizations: nil, expected: ["Base", "en", "en_GB", "en_IN", "es", "fr"]),
    // The lproj directories and the predefined localizations
    .init(developmentRegion: nil, localizations: ["en", "es", "fr"], expected: ["Base", "en", "en_GB", "en_IN", "es", "fr"]),
    // The lproj directories, the predefined localizations and the development region
    .init(developmentRegion: "pt-PT", localizations: ["en", "es", "fr"], expected: ["Base", "en", "en_GB", "en_IN", "es", "fr", "pt-PT"]),
]

private func localizedFileText(at url: URL) throws -> String {
    let data = try Data(contentsOf: url)
    return try #require(String(bytes: data, encoding: .utf8))
}

private func containingDirectoryName(of url: URL?) -> String? {
    url?.deletingLastPathComponent().lastPathComponent
}

/// The localizations of a bundle that has an Info.plist with the development region, and exactly the lproj directories given. The directories are made after the bundle is built, because they vary by test.
private func withBundle(developmentRegion: String, lprojs: [String], _ body: (Bundle) throws -> Void) throws {
    try BundleBuilder {
        InfoPlist(contents: ["CFBundleDevelopmentRegion" : developmentRegion])
        Resources { }
    }.testURL { url in
        let resources = url.appending(path: "Contents/Resources", directoryHint: .isDirectory)
        for lproj in lprojs {
            try FileManager.default.createDirectory(at: resources.appending(path: lproj + ".lproj", directoryHint: .isDirectory), withIntermediateDirectories: true)
        }
        let bundle = try #require(Bundle(url: url))
        try body(bundle)
    }
}

@Suite("Bundle Localizations")
private struct BundleLocalizationsTests {
    // MARK: Which localizations a bundle has

    @Test
    func developmentRegionInsertion() throws {
        for testCase in developmentRegionInsertionCases {
            for includeBase in [true, false] {
                let lprojs = (includeBase ? ["Base"] : []) + testCase.lprojs
                try withBundle(developmentRegion: testCase.developmentRegion, lprojs: lprojs) { bundle in
                    let count = bundle.localizations.filter { $0 == testCase.developmentRegion }.count
                    if testCase.shouldHaveDevelopmentRegion {
                        #expect(count == 1, "Localizations should include the development region exactly once: \(bundle.localizations) (\(testCase), includeBase: \(includeBase))")
                    } else {
                        #expect(count == 0, "Localizations should not include the development region: \(bundle.localizations) (\(testCase), includeBase: \(includeBase))")
                    }
                }
            }
        }
    }

#if !FOUNDATION_FRAMEWORK
    @Test
    func developmentRegionInsertionOnlyIfContainsBase() throws {
        for testCase in developmentRegionInsertionCases {
            // With a Base.lproj, the development region is inserted the same way as for the plain list
            try withBundle(developmentRegion: testCase.developmentRegion, lprojs: ["Base"] + testCase.lprojs) { bundle in
                let localizations = bundle.inner.bundleLocalizationsAddingDevelopmentLocalizationOnlyIfContainsBaseLProj()
                #expect(localizations.contains(testCase.developmentRegion) == testCase.shouldHaveDevelopmentRegion, "with Base: \(testCase)")
            }

            // Without a Base.lproj, the development region is only in the list if it is one of the lprojs
            try withBundle(developmentRegion: testCase.developmentRegion, lprojs: testCase.lprojs) { bundle in
                let localizations = bundle.inner.bundleLocalizationsAddingDevelopmentLocalizationOnlyIfContainsBaseLProj()
                #expect(localizations.contains(testCase.developmentRegion) == testCase.lprojs.contains(testCase.developmentRegion), "without Base: \(testCase)")
            }
        }
    }
#endif

#if FOUNDATION_FRAMEWORK
    /// The localizations from the CoreFoundation functions. Each call uses a new bundle, because a bundle remembers the localizations that it gave.
    private func cfLocalizations(of testCase: DevelopmentRegionInsertionCase, lprojs: [String], behavior: _CFBundleAddingDevelopmentLocalizationBehavior?) throws -> [String] {
        var result: [String] = []
        try withBundle(developmentRegion: testCase.developmentRegion, lprojs: lprojs) { bundle in
            let cfBundle = try #require(_CFBundleCreateUnique(nil, bundle.bundleURL as CFURL)?.takeRetainedValue())
            let localizations: CFArray?
            if let behavior {
                localizations = _CFBundleCopyBundleLocalizationsAddingDevelopmentLocalization(cfBundle, behavior)?.takeRetainedValue()
            } else {
                localizations = CFBundleCopyBundleLocalizations(cfBundle)
            }
            result = (localizations as? [String]) ?? []
        }
        return result
    }

    @Test
    func cfDevelopmentRegionInsertion() throws {
        for testCase in developmentRegionInsertionCases {
            // With a Base.lproj, the development region is inserted the same way as for the plain list
            let withBase = try cfLocalizations(of: testCase, lprojs: ["Base"] + testCase.lprojs, behavior: .onlyIfContainsBaseProj)
            #expect(withBase.contains(testCase.developmentRegion) == testCase.shouldHaveDevelopmentRegion, "with Base: \(withBase) (\(testCase))")

            // Without a Base.lproj, the development region is only in the list if it is one of the lprojs
            let withoutBase = try cfLocalizations(of: testCase, lprojs: testCase.lprojs, behavior: .onlyIfContainsBaseProj)
            #expect(withoutBase.contains(testCase.developmentRegion) == testCase.lprojs.contains(testCase.developmentRegion), "without Base: \(withoutBase) (\(testCase))")

            // The default behavior is the behavior of CFBundleCopyBundleLocalizations
            for lprojs in [["Base"] + testCase.lprojs, testCase.lprojs] {
                let byDefault = try cfLocalizations(of: testCase, lprojs: lprojs, behavior: .default)
                let plain = try cfLocalizations(of: testCase, lprojs: lprojs, behavior: nil)
                #expect(byDefault == plain, "lprojs \(lprojs) (\(testCase))")
            }
        }
    }

    @Test func cfFlushedLocalizationsCache() throws {
        try withBundle(developmentRegion: "devLang", lprojs: ["en", "sv"]) { bundle in
            let cfBundle = try #require(_CFBundleCreateUnique(nil, bundle.bundleURL as CFURL)?.takeRetainedValue())
            func localizations(_ behavior: _CFBundleAddingDevelopmentLocalizationBehavior) -> [String]? {
                _CFBundleCopyBundleLocalizationsAddingDevelopmentLocalization(cfBundle, behavior)?.takeRetainedValue() as? [String]
            }

            // The default behavior always gives the development region
            #expect(localizations(.default) == ["en", "sv", "devLang"])
            if !swiftBundleImplementationEnabled {
                // The legacy implementation remembers the first result, whatever the behavior is
                #expect(localizations(.onlyIfContainsBaseProj) == ["en", "sv", "devLang"])
            }

            // After the caches are flushed, the behavior is used again. There is no Base.lproj, so the development region is not added.
            _CFBundleFlushBundleCaches(cfBundle)
            #expect(localizations(.onlyIfContainsBaseProj) == ["en", "sv"])
        }

        // The same with the behaviors in the other order
        try withBundle(developmentRegion: "devLang", lprojs: ["en", "sv"]) { bundle in
            let cfBundle = try #require(_CFBundleCreateUnique(nil, bundle.bundleURL as CFURL)?.takeRetainedValue())
            func localizations(_ behavior: _CFBundleAddingDevelopmentLocalizationBehavior) -> [String]? {
                _CFBundleCopyBundleLocalizationsAddingDevelopmentLocalization(cfBundle, behavior)?.takeRetainedValue() as? [String]
            }

            #expect(localizations(.onlyIfContainsBaseProj) == ["en", "sv"])
            if !swiftBundleImplementationEnabled {
                #expect(localizations(.default) == ["en", "sv"])
            }

            _CFBundleFlushBundleCaches(cfBundle)
            #expect(localizations(.default) == ["en", "sv", "devLang"])
        }
    }

    @Test func cfFlushedDevelopmentRegion() throws {
        try withBundle(developmentRegion: "en", lprojs: ["en"]) { bundle in
            let cfBundle = try #require(_CFBundleCreateUnique(nil, bundle.bundleURL as CFURL)?.takeRetainedValue())
            func developmentRegions() throws -> (fromInfo: String?, fromAccessor: String?) {
                let info = try #require(CFBundleGetInfoDictionary(cfBundle) as? [String : Any])
                return (info["CFBundleDevelopmentRegion"] as? String, CFBundleGetDevelopmentRegion(cfBundle) as String?)
            }

            let before = try developmentRegions()
            #expect(before.fromInfo == "en")
            #expect(before.fromAccessor == "en")

            _CFBundleFlushBundleCaches(cfBundle)

            let after = try developmentRegions()
            #expect(after.fromInfo == "en")
            #expect(after.fromAccessor == "en")
        }
    }
#endif // FOUNDATION_FRAMEWORK

    @Test func noLocalizations() throws {
        try BundleBuilder {
            Resources(style: .flat) { }
        }.test { bundle in
            #expect(bundle.localizations.isEmpty)
        }
    }

    @Test func emptyStringsInBundleLocalizationsAreDropped() throws {
        try BundleBuilder {
            InfoPlist(contents: ["CFBundleLocalizations" : ["en", "", "ThePreviousValueIsEmptyToTestABug"]])
            Resources { }
        }.test { bundle in
            // The Info.plist has 3 entries, one is blank.
            #expect(bundle.localizations == ["en", "ThePreviousValueIsEmptyToTestABug"])
            #expect(bundle.localizations.allSatisfy { !$0.isEmpty })
        }
    }

    @Test
    func copyBundleLocalizations() throws {
        for testCase in bundleLocalizationsListCases {
            for layout in BundleTestLayout.supported {
                try BundleBuilder(layout: layout, infoPlist: testCase.plist) {
                    LProj("en_IN") {
                        PlainTextFile("foo.txt", contents: "en_IN")
                    }
                    LProj("en_GB") {
                        PlainTextFile("only_en_GB.txt", contents: "en_GB")
                        PlainTextFile("foo.txt", contents: "en_GB")
                    }
                    LProj("es") {
                        PlainTextFile("foo.txt", contents: "es")
                    }
                    LProj("en") {
                        PlainTextFile("only_en_GB.txt", contents: "en")
                        PlainTextFile("foo.txt", contents: "en")
                    }
                    LProj("Base") {
                        PlainTextFile("base.txt", contents: "base")
                        PlainTextFile("foo.txt", contents: "base")
                    }
                }.test(folderName: layout.bundleName) { bundle in
                    #expect(Set(bundle.localizations) == testCase.expected, "\(testCase), layout: \(layout)")
                }
            }
        }
    }

    @Test func appleDoubleFilesAreIgnored() throws {
        // Volumes that cannot store extended attributes get an AppleDouble file ("._" followed by the name) next to each file. They must not show up as resources or as localizations.
        try BundleBuilder {
            InfoPlist(contents: ["CFBundleIdentifier" : "com.example.appledouble"])
            Resources {
                LProj("en") {
                    PlainTextFile("a.txt")
                }
                LProj("._fr") {
                    PlainTextFile("a.txt")
                }
                PlainTextFile("b.txt")
                PlainTextFile("._b.txt")
            }
        }.test(unique: true) { bundle in
            #expect(bundle.localizations == ["en"])

            let urls = try #require(bundle.urls(forResourcesWithExtension: "txt", subdirectory: nil))
            // a.txt is in en.lproj
            #expect(Set(urls.map(\.lastPathComponent)) == ["a.txt", "b.txt"])
        }
    }

    /// Every entry named `<name>.lproj` is a localization, whether it is a directory, a symbolic link to one, a link that points nowhere, or a plain file. A name that is only `.lproj` is not.
    @Test func localizationsIncludeEveryLprojEntry() throws {
        try BundleBuilder {
            InfoPlist(style: .flat, contents: ["CFBundleIdentifier" : "com.example.lprojEntries", "CFBundleDevelopmentRegion" : "xx"])
            Resources(style: .flat) {
                LProj("en") {
                    PlainTextFile("loc.txt")
                }
                ResourceSubdirectory("real")
                ResourceSubdirectory("real/fr")
                PlainTextFile("real/fr/loc.txt")
            }
        }.testURL { url in
            let fm = FileManager.default
            // A link to a directory in the bundle, one to a directory outside it, a link to nothing, and a plain file
            try fm.createSymbolicLink(atPath: url.appending(path: "fr.lproj").fileSystemPath(), withDestinationPath: "real/fr")
            let outside = url.deletingLastPathComponent().appending(path: UUID().uuidString, directoryHint: .isDirectory)
            try fm.createDirectory(at: outside, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: outside) }
            try fm.createSymbolicLink(atPath: url.appending(path: "de.lproj").fileSystemPath(), withDestinationPath: outside.fileSystemPath())
            try fm.createSymbolicLink(atPath: url.appending(path: "pt.lproj").fileSystemPath(), withDestinationPath: "does-not-exist")
            try Data().write(to: url.appending(path: "es.lproj"))
            // Names that are not localizations: no name before the suffix, wrong case, and a longer extension
            try fm.createDirectory(at: url.appending(path: ".lproj", directoryHint: .isDirectory), withIntermediateDirectories: true)
            try fm.createDirectory(at: url.appending(path: "x.LPROJ", directoryHint: .isDirectory), withIntermediateDirectories: true)
            try fm.createDirectory(at: url.appending(path: "ja.lproj.bak", directoryHint: .isDirectory), withIntermediateDirectories: true)

            let bundle = try #require(Bundle(url: url))
            #expect(Set(bundle.localizations) == ["de", "en", "es", "fr", "pt", "xx"])

            // The resources behind a link are found by name of the localization
            #expect(bundle.url(forResource: "loc", withExtension: "txt", subdirectory: nil, localization: "fr") != nil)
        }
    }

    // MARK: Resources and localizations

    @Test func baseLprojDirectory() throws {
        try BundleBuilder {
            // The development region is French. The Base.lproj has the strings for it.
            InfoPlist(contents: ["CFBundleDevelopmentRegion" : "fr"])
            Resources {
                LProj("en") { }
                LProj("es") { }
                LProj("fr") { }
                LProj("Base") { }
                PlainTextFile("top_level.foo", contents: "")
                PlainTextFile("en.lproj/top_level.foo", contents: "")
                PlainTextFile("Base.lproj/top_level.foo", contents: "")
                PlainTextFile("en.lproj/en_specific.foo", contents: "")
                PlainTextFile("Base.lproj/en_specific.foo", contents: "")
                PlainTextFile("Base.lproj/itzed.foo", contents: "")
                PlainTextFile("fr.lproj/fr_specific.foo", contents: "")
                PlainTextFile("Base.lproj/fr_specific.foo", contents: "")
                PlainTextFile("fr.lproj/fr_only.foo", contents: "")
            }
        }.test { bundle in
            let bundleURL = bundle.bundleURL

            // There are two lookup paths: with a bundle object and with just a URL. Both are checked.
            func directories(of name: String) -> [String?] {
                [
                    containingDirectoryName(of: bundle.url(forResource: name, withExtension: "foo")),
                    containingDirectoryName(of: Bundle.url(forResource: name, withExtension: "foo", subdirectory: nil, in: bundleURL)),
                ]
            }

            // Top level resources are found first
            #expect(directories(of: "top_level") == ["Resources", "Resources"])

            // Something only in Base.lproj is found
            #expect(directories(of: "itzed") == ["Base.lproj", "Base.lproj"])

            // Something only in the development region (fr) is found
            #expect(directories(of: "fr_only") == ["fr.lproj", "fr.lproj"])

            // These two depend on the first preferred language of the process. The lookup cannot be told the language, so they are checked when the preferred language is English.
            if bundle.preferredLocalizations.first == "en" {
                // Something in both en.lproj (the preferred language) and Base.lproj finds the en.lproj resource
                #expect(directories(of: "en_specific") == ["en.lproj", "en.lproj"])

                // Something in Base.lproj and the development region (fr) finds the Base.lproj resource
                #expect(directories(of: "fr_specific") == ["Base.lproj", "Base.lproj"])
            }
        }
    }

    @Test func baseLprojSubdirectory() throws {
        try BundleBuilder {
            Resources {
                LProj("en") {
                    ResourceSubdirectory("proj")
                    PlainTextFile("proj/proj.strings", contents: "test = \"en\";")
                }
                LProj("Base") {
                    PlainTextFile("base.strings", contents: "test = \"Base\";")
                    ResourceSubdirectory("subdir")
                    PlainTextFile("subdir/subdir.strings", contents: "test = \"Base\";")
                }
            }
        }.test { bundle in
            // A file in Base.lproj
            #expect(bundle.url(forResource: "base", withExtension: "strings") != nil)

            // A file in Base.lproj/subdir
            #expect(bundle.url(forResource: "subdir", withExtension: "strings", subdirectory: "subdir") != nil)

            // A file in en.lproj/proj. The only other lproj is Base, so English is the search result for any user language.
            #expect(bundle.url(forResource: "proj", withExtension: "strings", subdirectory: "proj") != nil)
        }
    }

    @Test func resourcesInSpecificLocalizations() throws {
        let localizations = ["ro", "he", "en", "e", "pt", "pt-PT"]
        // Only these have a subdirectory
        let withSubdirectory: Set<String> = ["ro", "he", "en"]

        try BundleBuilder {
            Resources(style: .flat) {
                LProj("ro") {
                    PlainTextFile("schema.strings", contents: "test = \"ro\";")
                    ResourceSubdirectory("proj")
                    PlainTextFile("proj/proj.strings", contents: "test = \"ro\";")
                }
                LProj("he") {
                    PlainTextFile("schema.strings", contents: "test = \"he\";")
                    ResourceSubdirectory("proj")
                    PlainTextFile("proj/proj.strings", contents: "test = \"he\";")
                }
                LProj("en") {
                    PlainTextFile("schema.strings", contents: "test = \"en\";")
                    ResourceSubdirectory("proj")
                    PlainTextFile("proj/proj.strings", contents: "test = \"en\";")
                }
                LProj("e") {
                    PlainTextFile("schema.strings", contents: "test = \"e\";")
                }
                LProj("pt") {
                    PlainTextFile("schema.strings", contents: "test = \"pt\";")
                }
                LProj("pt-PT") {
                    PlainTextFile("schema.strings", contents: "test = \"pt-PT\";")
                }
            }
        }.test { bundle in
            for localization in localizations {
                let schema = try #require(bundle.url(forResource: "schema", withExtension: "strings", subdirectory: nil, localization: localization), "\(localization)")
                #expect(try localizedFileText(at: schema) == "test = \"\(localization)\";")

                // proj.strings is in a subdirectory, so it is not found without naming it
                #expect(bundle.url(forResource: "proj", withExtension: "strings", subdirectory: nil, localization: localization) == nil, "\(localization)")

                if withSubdirectory.contains(localization) {
                    let inSubdirectory = try #require(bundle.url(forResource: "proj", withExtension: "strings", subdirectory: "proj", localization: localization), "\(localization)")
                    #expect(try localizedFileText(at: inSubdirectory) == "test = \"\(localization)\";")
                } else {
                    #expect(bundle.url(forResource: "proj", withExtension: "strings", subdirectory: "proj", localization: localization) == nil, "\(localization)")
                }

                // There is no subdirectory with this name
                #expect(bundle.url(forResource: "proj", withExtension: "strings", subdirectory: "g", localization: localization) == nil, "\(localization)")
            }
        }
    }

    @Test
    func simpleResource() throws {
        for localization in ["en", "es"] {
            for layout in BundleTestLayout.supported {
                try simpleResource(inLocalization: localization, layout: layout)
            }
        }
    }

    private func simpleResource(inLocalization localization: String, layout: BundleTestLayout) throws {
        try BundleBuilder(layout: layout, infoPlist: [:]) {
            LProj("en_IN") {
                PlainTextFile("foo.txt", contents: "en_IN")
            }
            LProj("en_GB") {
                PlainTextFile("only_en_GB.txt", contents: "en_GB")
                PlainTextFile("foo.txt", contents: "en_GB")
            }
            LProj("es") {
                PlainTextFile("foo.txt", contents: "es")
            }
            LProj("en") {
                PlainTextFile("only_en_GB.txt", contents: "en")
                PlainTextFile("foo.txt", contents: "en")
                ResourceSubdirectory("ASubDir")
                PlainTextFile("ASubDir/foo.strings", contents: "foo")
                PlainTextFile("ASubDir/bar.strings", contents: "bar")
                PlainTextFile("ASubDir/baz.strings", contents: "baz")
            }
        }.test(folderName: layout.bundleName) { bundle in
            guard let file = bundle.url(forResource: "foo", withExtension: "txt", subdirectory: nil, localization: localization) else {
                Issue.record("\(localization), layout: \(layout)")
                return
            }
            do {
                #expect(try localizedFileText(at: file) == localization, "\(localization), layout: \(layout)")
            } catch {
                Issue.record(error, "\(localization), layout: \(layout)")
            }
        }
    }

    // MARK: Localization names that are not paths

    /// A localization name that cannot be made into a file system path, such as one with a NUL character, cannot name an lproj. Looking in it finds nothing, instead of stopping the process.
    @Test func localizationNameThatIsNotAPath() throws {
        try BundleBuilder {
            InfoPlist {
                "CFBundleIdentifier" => "com.example.badLocalizationName"
                "CFBundleDevelopmentRegion" => "en"
            }
            Resources {
                PlainTextFile("a.txt")
                ResourceSubdirectory("Sub")
                PlainTextFile("Sub/c.txt")
                LProj("en") {
                    PlainTextFile("loc.txt")
                }
            }
        }.test { bundle in
            // Controls: with a valid name the lproj's file is found, and the file outside any lproj is found either way.
            let bad = "e\u{0}n"
            #expect(bundle.url(forResource: "loc", withExtension: "txt", subdirectory: nil, localization: "en") != nil)
            #expect(bundle.url(forResource: "a", withExtension: "txt", subdirectory: nil, localization: bad) != nil)

            // The lproj of the bad name is not searched, so what only it has is not found.
            #expect(bundle.url(forResource: "loc", withExtension: "txt", subdirectory: nil, localization: bad) == nil)

            // A lookup without a name gives only what is outside any lproj.
            #expect(bundle.url(forResource: nil, withExtension: "txt", subdirectory: nil, localization: bad)?.lastPathComponent != "loc.txt")

#if FOUNDATION_FRAMEWORK
            #expect(bundle.path(forResource: "loc", ofType: "txt", inDirectory: nil, forLocalization: bad) == nil)

            // Lists give only what is outside any lproj.
            #expect(bundle.urls(forResourcesWithExtension: "txt", subdirectory: nil, localization: bad)?.map(\.lastPathComponent) == ["a.txt"])
            #expect(bundle.paths(forResourcesOfType: "txt", inDirectory: nil, forLocalization: bad).map { URL(filePath: $0).lastPathComponent } == ["a.txt"])
            #expect(bundle.urls(forResourcesWithExtension: nil, subdirectory: nil, localization: bad)?.contains { $0.lastPathComponent == "loc.txt" } == false)
#endif
        }
    }

    // MARK: Backup files

    @Test func backupFilesAreNotMatched() throws {
        // file.plist~ is the backup of file.plist that some editors make. A lookup of "file.plist" finds only the original.
        try BundleBuilder {
            Resources {
                DataFile("file.plist", propertyList: ["foo" : "bar"])
                DataFile("file.plist~", propertyList: ["foo" : "backup"])
            }
        }.test { bundle in
            let url = try #require(bundle.url(forResource: "file", withExtension: "plist"))
            #expect(url.lastPathComponent == "file.plist")
            let contents = try PropertyListDecoder().decode([String : String].self, from: Data(contentsOf: url))
            #expect(contents["foo"] == "bar")

            let all = try #require(bundle.urls(forResourcesWithExtension: "plist", subdirectory: nil))
            #expect(all.map(\.lastPathComponent) == ["file.plist"])
        }
    }
}

#if FOUNDATION_FRAMEWORK
// MARK: - User languages

// This suite changes the user's languages for the process while a test runs. Tests in other suites, like the ones for Locale.current, read the user's languages, so the change is made with `usingCurrentInternationalizationPreferences`. That runs one test at a time with the tests that use it, and resets the locale caches before and after.
@Suite("Bundle User Languages", .serialized, .swiftBundleImplementation)
private struct BundleUserLanguagesTests {
    /// A NULL array of localizations means the user's languages for `CFBundleCopyLocalizedStringForLocalizations`. The NSBundle method it calls does not accept nil, so the CF function has to supply the languages itself. Handing the method nil would become an empty array, which ignores the user's languages.
    @Test func nilLocalizationsMeansUserLanguages() async throws {
        try await usingCurrentInternationalizationPreferences {
            try BundleBuilder {
                InfoPlist(style: .contents, contents: ["CFBundleDevelopmentRegion" : "en"])
                Resources {
                    LProj("en") {
                        StringsTable("Localizable") { "key" => "english" }
                    }
                    LProj("fr") {
                        StringsTable("Localizable") { "key" => "french" }
                    }
                }
            }.test { bundle in
                // Make French the user's language for the duration of this test.
                try BundleCache.cache.withBundleUserLanguages(["fr"]) {
                    let cfBundle = try #require(CFBundleCreate(nil, bundle.bundleURL as CFURL))
                    let fromCF = CFBundleCopyLocalizedStringForLocalizations(cfBundle, "key" as CFString, "MISSING" as CFString, nil, nil) as String?
                    #expect(fromCF == "french")

                    // An empty array is different: it names no languages, so the bundle's own default applies.
                    #expect(bundle.__localizedString(forKey: "key", value: "MISSING", table: nil, localizations: []) == "english")
                    #expect(bundle.__localizedString(forKey: "key", value: "MISSING", table: nil, localizations: ["en"]) == "english")
                }
            }
        }
    }

    // MARK: Strings and stringsdict precedence

    /// The strings and stringsdict content of each language of one test bundle, and the values the user's languages `["pt-PT", "pt"]` must find. A stringsdict entry maps a key to its format string.
    struct StringsDictPrecedenceCase : Sendable, CustomTestStringConvertible {
        var testDescription: String
        var strings: [String : [String : String]] = [:]
        var stringsDict: [String : [String : String]] = [:]
        var expected: [String : String]
    }

    static let precedenceCases: [StringsDictPrecedenceCase] = [
        // The stringsdict overwrites the content of strings, and the content of strings stays.
        StringsDictPrecedenceCase(
            testDescription: "stringsdict is more specific",
            strings: ["pt" : ["KEY_ONLY_IN_STRINGS" : "value", "KEY_OVERWRITE" : "value will be overwritten"]],
            stringsDict: ["pt-PT" : ["KEY_OVERWRITE" : "stringsdict overwrite value", "UNIQUE_TO_STRINGSDICT" : "Value still intact"]],
            expected: ["KEY_OVERWRITE" : "stringsdict overwrite value", "KEY_ONLY_IN_STRINGS" : "value", "UNIQUE_TO_STRINGSDICT" : "Value still intact"]),
        // The stringsdict adds its content, but does not overwrite the strings of a more specific language.
        StringsDictPrecedenceCase(
            testDescription: "strings is more specific",
            strings: ["pt-PT" : ["KEY_ONLY_IN_STRINGS" : "value", "KEY_OVERWRITE" : "value of strings file is not overwritten by stringsdict"]],
            stringsDict: ["pt" : ["KEY_OVERWRITE" : "This value should NOT overwrite the strings from pt-PT", "UNIQUE_TO_STRINGSDICT" : "Value still intact"]],
            expected: ["KEY_OVERWRITE" : "value of strings file is not overwritten by stringsdict", "KEY_ONLY_IN_STRINGS" : "value", "UNIQUE_TO_STRINGSDICT" : "Value still intact"]),
        // Both are in pt-PT, so the stringsdict overwrites the strings. The content of pt is ignored.
        StringsDictPrecedenceCase(
            testDescription: "same specificness",
            strings: [
                "pt-PT" : ["KEY_ONLY_IN_STRINGS" : "Correct value from PT-pt", "KEY_OVERWRITE" : "value of strings file is not overwritten by stringsdict"],
                "pt" : ["KEY_ONLY_IN_STRINGS" : "Value that is never loaded"],
            ],
            stringsDict: [
                "pt-PT" : ["KEY_OVERWRITE" : "stringsdict overwrite value from PT-pt", "UNIQUE_TO_STRINGSDICT" : "Value still intact"],
                "pt" : ["KEY_OVERWRITE" : "Value from stringsdict that is never loaded", "UNIQUE_TO_STRINGSDICT" : "Value that is never loaded"],
            ],
            expected: ["KEY_OVERWRITE" : "stringsdict overwrite value from PT-pt", "KEY_ONLY_IN_STRINGS" : "Correct value from PT-pt", "UNIQUE_TO_STRINGSDICT" : "Value still intact"]),
        // There is no pt-PT content. The lookup falls back to pt.
        StringsDictPrecedenceCase(
            testDescription: "more specific language is empty",
            strings: ["pt" : ["KEY_ONLY_IN_STRINGSPt" : "value", "KEY_OVERWRITE" : "value of strings file is not overwritten by stringsdict"]],
            stringsDict: ["pt" : ["KEY_OVERWRITE" : "stringsdict overwrite value", "UNIQUE_TO_STRINGSDICT" : "Value still intact"]],
            expected: ["KEY_OVERWRITE" : "stringsdict overwrite value", "KEY_ONLY_IN_STRINGSPt" : "value", "UNIQUE_TO_STRINGSDICT" : "Value still intact"]),
    ]

    /// Strings and stringsdict content of the same language are merged, with the stringsdict first. Across languages, the more specific language of the user's list wins. The same content is checked as `.strings` and `.stringsdict` files and as a loctable.
    ///
    /// The bundle also has French content for every key, and French is its development region. With the user's languages `["pt-PT", "pt"]` the Portuguese content must win, and with `["fr"]` the French content must win, so the result depends on the user's languages. The competing language is not English, because other bundles follow the language of the main bundle, and the main bundle of the test runner is in English.
    @Test
    func stringsDictPrecedence() async throws {
        for testCase in Self.precedenceCases {
            for asLocTable in [false, true] {
                try await usingCurrentInternationalizationPreferences {
                    let french = Dictionary(uniqueKeysWithValues: testCase.expected.keys.map { ($0, "French \($0)") })
                    var strings = testCase.strings
                    strings["fr"] = french
                    let languages = Set(strings.keys).union(testCase.stringsDict.keys)
                    var components = [BundleResourcesBuilder.ResourcesComponent]()
                    if asLocTable {
                        var contents = [String : [String : Any]]()
                        for language in languages {
                            var table = [String : Any]()
                            table.merge(strings[language] ?? [:]) { $1 }
                            for (key, format) in testCase.stringsDict[language] ?? [:] {
                                table[key] = ["NSStringLocalizedFormatKey" : format]
                            }
                            contents[language] = table
                        }
                        components.append(.loctable(LocTable("Localizable", contents: contents)))
                        // The bundle's localizations come from its .lproj directories, so the loctable needs an empty one per language
                        for language in languages.sorted() {
                            components.append(.lproj(LProj(language, components: [])))
                        }
                    } else {
                        for language in languages.sorted() {
                            var inner = [BundleResourcesBuilder.ResourcesComponent]()
                            if let strings = strings[language] {
                                inner.append(.stringsTable(StringsTable("Localizable", contents: strings)))
                            }
                            if let dict = testCase.stringsDict[language] {
                                inner.append(.stringsDictTable(StringsDictTable("Localizable", contents: dict.mapValues { ["NSStringLocalizedFormatKey" : $0] })))
                            }
                            components.append(.lproj(LProj(language, components: inner)))
                        }
                    }

                    for (userLanguages, expected) in [(["pt-PT", "pt"], testCase.expected), (["fr"], french)] {
                        // A new bundle for each list of languages, so that a localization chosen for one list does not stay for the other
                        try BundleBuilder {
                            InfoPlist(style: .contents, contents: ["CFBundleIdentifier" : "com.example.stringsdict.\(UUID().uuidString)", "CFBundleDevelopmentRegion" : "fr"])
                            Resources(components: components)
                        }.test(unique: true) { bundle in
                            BundleCache.cache.withBundleUserLanguages(userLanguages) {
                                for (key, value) in expected {
                                    #expect(bundle.localizedString(forKey: key, value: "Fallback", table: "Localizable") == value, "key \(key) with user languages \(userLanguages) (\(testCase), asLocTable: \(asLocTable))")
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
#endif // FOUNDATION_FRAMEWORK
