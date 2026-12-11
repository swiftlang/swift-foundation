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

private func makeIdentifier(_ name: String) -> String {
    "com.example.bundlelocalizations.\(name).\(UUID().uuidString)"
}

private func language(_ identifier: String) -> Locale.Language {
    Locale.Language(identifier: identifier)
}

@Suite("Bundle Localization Lookups")
private struct BundleLocalizationLookupTests {
    /// Three localizations of one table, plus a table that exists as a loctable and as strings files that override it.
    private var lookupBundle: BundleBuilder {
        BundleBuilder {
            InfoPlist {
                "CFBundleIdentifier" => makeIdentifier("lookup")
            }
            Resources {
                LProj("en") {
                    StringsTable("plain") {
                        "key1" => "en-first string"
                        "key2" => "en-second string"
                        "key3" => "An unattributed string"
                    }
                    StringsTable("loctablestringsoverride") {
                        "overridden-strings" => "overridden-strings-strings.en"
                    }
                }
                LProj("he") {
                    StringsTable("plain") {
                        "key1" => "he-first string"
                        "key2" => "he-second string"
                        "key3" => "he-An unattributed string"
                    }
                    StringsTable("loctablestringsoverride") {
                        "overridden-all" => "overridden-all-strings.he"
                        "overridden-strings" => "overridden-strings-strings.he"
                    }
                }
                LProj("ro") {
                    StringsTable("plain") {
                        "key1" => "ro-first string"
                        "key2" => "ro-second string"
                        "key3" => "ro-An unattributed string"
                    }
                }
                LocTable("loctablestringsoverride") {
                    "en" => [
                        "overridden-strings" : "overridden-strings-loctable.en"
                    ]
                    "he" => [
                        "overridden-strings" : "overridden-strings-loctable.he"
                    ]
                }
                LocTable("loctabletest") {
                    "en" => [
                        "en-only" : "en-only.en",
                        "overridden-all" : "overridden-all-loctable.en"
                    ]
                    "he" => [
                        "overridden-all" : "overridden-all-loctable.he"
                    ]
                }
            }
        }
    }

    @Test func stringInASpecificLocalization() throws {
        try lookupBundle.test { bundle in
            #expect(bundle.localizedString(forKey: "key3", value: "not found", table: "plain", localizations: [language("ro")]) == "ro-An unattributed string")
            #expect(bundle.localizedString(forKey: "key3", value: "not found", table: "plain", localizations: [language("he")]) == "he-An unattributed string")
            #expect(bundle.localizedString(forKey: "key3", value: "not found", table: "plain", localizations: [language("en")]) == "An unattributed string")
        }
    }

    @Test func emptyKeyAndValue() throws {
        try lookupBundle.test { bundle in
            let en = [language("en")]
            #expect(bundle.localizedString(forKey: "", value: "not found", table: nil, localizations: en) == "not found")
            #expect(bundle.localizedString(forKey: "", value: nil, table: nil, localizations: en) == "")
            #expect(bundle.localizedString(forKey: "", value: nil, table: "loctabletest", localizations: en) == "")
            #expect(bundle.localizedString(forKey: "", value: "not found", table: "loctabletest", localizations: en) == "not found")
        }
    }

    @Test func missingKeyAndTable() throws {
        try lookupBundle.test { bundle in
            let en = [language("en")]
            // A missing value gives back the key
            #expect(bundle.localizedString(forKey: "DOES NOT EXIST", value: nil, table: "plain", localizations: en) == "DOES NOT EXIST")
            // A nil table reads `Localizable`, which this bundle does not have
            #expect(bundle.localizedString(forKey: "key1", value: "FALLBACK", table: nil, localizations: en) == "FALLBACK")
        }
    }

    @Test func emptyLocalizationsUseTheDefaultLocalization() throws {
        try lookupBundle.test { bundle in
            let preferred = try #require(Bundle.preferredLocalizations(from: bundle.localizations, forPreferences: []).first)
            let defaultLocalization = bundle.localizedString(forKey: "key1", value: "FALLBACK", table: "plain", localizations: [language(preferred)])
            #expect(defaultLocalization != "FALLBACK")

            let emptyLocalizations = bundle.localizedString(forKey: "key1", value: "FALLBACK", table: "plain", localizations: [])
            #expect(emptyLocalizations == defaultLocalization)

            let emptyLanguage = bundle.localizedString(forKey: "key1", value: "FALLBACK", table: "plain", localizations: [language("")])
            #expect(emptyLanguage == defaultLocalization)
        }
    }

    @Test func languageNameMatching() throws {
        try lookupBundle.test { bundle in
            let englishName = bundle.localizedString(forKey: "key1", value: "not found", table: "plain", localizations: [language("English")])
            let code = bundle.localizedString(forKey: "key1", value: "not found", table: "plain", localizations: [language("en")])
            #expect(code == "en-first string")
            #expect(englishName == code)
        }
    }

    @Test func firstChoiceWinsWithoutMixingLocalizations() throws {
        try lookupBundle.test { bundle in
            let enThenHe = [language("en"), language("he")]
            // A strings file overrides the loctable
            #expect(bundle.localizedString(forKey: "overridden-strings", value: "FALLBACK", table: "loctablestringsoverride", localizations: enThenHe) == "overridden-strings-strings.en")
            // `overridden-all` is available in Hebrew only. It is not used, to avoid a mixed localization
            #expect(bundle.localizedString(forKey: "overridden-all", value: "FALLBACK", table: "loctablestringsoverride", localizations: enThenHe) == "FALLBACK")
        }
    }

    @Test func secondChoiceIsUsedWhenItIsTheBestMatch() throws {
        try lookupBundle.test { bundle in
            let heThenEn = [language("he"), language("en")]
            #expect(bundle.localizedString(forKey: "overridden-all", value: "FALLBACK", table: "loctablestringsoverride", localizations: heThenEn) == "overridden-all-strings.he")
            #expect(bundle.localizedString(forKey: "overridden-strings", value: "FALLBACK", table: "loctablestringsoverride", localizations: heThenEn) == "overridden-strings-strings.he")
        }
    }

    private var regionalBundle: BundleBuilder {
        BundleBuilder {
            InfoPlist {
                "CFBundleIdentifier" => makeIdentifier("regional")
            }
            Resources {
                LProj("en") {
                    StringsTable("test") {
                        "key1" => "value1-en"
                        "key2" => "value2-en"
                        "key3" => "value3-en"
                    }
                }
                LProj("fr") {
                    StringsTable("test") {
                        "key1" => "value1-fr"
                        "key2" => "value2-fr"
                        "key3" => "value3-fr"
                        "key-fr" => "value-fr"
                    }
                }
                LProj("en_GB") {
                    StringsTable("test") {
                        "key1" => "value1-en_GB"
                        "key2" => "value2-en_GB"
                        // "key3" is not available in en_GB
                    }
                }
            }
        }
    }

    @Test func regionalLocalizationIsAFallbackForAnotherRegion() throws {
        try regionalBundle.test { bundle in
            // The bundle has no en_IN, so the preferences fall back to en_GB
            let preferences = [language("en_IN"), language("en_GB")]
            #expect(bundle.localizedString(forKey: "key1", value: "FALLBACK", table: "test", localizations: preferences) == "value1-en_GB")
            #expect(bundle.localizedString(forKey: "key2", value: "FALLBACK", table: "test", localizations: preferences) == "value2-en_GB")

            // The given value is used if the key is not in en_GB. The strings of other localizations are not mixed in
            #expect(bundle.localizedString(forKey: "key3", value: "FALLBACK", table: "test", localizations: preferences) == "FALLBACK")
            #expect(bundle.localizedString(forKey: "key-fr", value: "FALLBACK", table: "test", localizations: preferences) == "FALLBACK")
        }
    }

    @Test func emptyAndUnknownLanguagesUseTheDefaultLocalization() throws {
        try regionalBundle.test { bundle in
            let preferred = try #require(Bundle.preferredLocalizations(from: bundle.localizations, forPreferences: []).first)
            let defaultLocalization = bundle.localizedString(forKey: "key1", value: "FALLBACK", table: "test", localizations: [language(preferred)])
            #expect(defaultLocalization != "FALLBACK")

            #expect(bundle.localizedString(forKey: "key1", value: "FALLBACK", table: "test", localizations: []) == defaultLocalization)
            #expect(bundle.localizedString(forKey: "key1", value: "FALLBACK", table: "test", localizations: [language("")]) == defaultLocalization)

            // A language that does not exist must not fail, and gives the string of one of the localizations
            let unknown = bundle.localizedString(forKey: "key1", value: "FALLBACK", table: "test", localizations: [language("NOT_A_LANGUAGE_CODE")])
            #expect(["value1-en", "value1-fr", "value1-en_GB"].contains(unknown))
        }
    }
}

@Suite("Bundle Unique Instances")
private struct BundleUniqueInstanceTests {
    private func uniqueBundle(at path: String) throws -> Bundle {
        let url = URL(filePath: path, directoryHint: .isDirectory)
#if FOUNDATION_FRAMEWORK
        return Bundle._uniqueBundle(with: url, options: [])
#else
        return try #require(Bundle.uniqueBundle(url: url))
#endif
    }

    @Test func uniqueBundlesAreNotShared() throws {
        let identifier = makeIdentifier("unique")
        try BundleBuilder {
            InfoPlist {
                "CFBundleIdentifier" => identifier
            }
        }.testPath { path in
            let unique = try uniqueBundle(at: path)
            #expect(unique.bundleIdentifier == identifier)

            // A unique bundle is not in the tables of bundles
            #expect(Bundle(identifier: identifier) == nil)
            for bundle in Bundle.allBundles {
                #expect(bundle != unique)
                #expect(bundle.bundleIdentifier != identifier)
            }

            // Another unique bundle at the same path is a different instance
            let unique2 = try uniqueBundle(at: path)
            #expect(unique2.bundleIdentifier == identifier)
            #expect(unique != unique2)
        }
    }
}
