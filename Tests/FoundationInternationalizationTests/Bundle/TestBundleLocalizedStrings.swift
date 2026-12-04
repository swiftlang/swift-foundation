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

/// Looks up the raw string for `key`, as `Bundle.localizedString(forKey:value:table:)` does. A `nil` localization uses the bundle's preferred localizations. `String(localized:table:bundle:)` is not a replacement: it takes a static key and also formats the result.
///
/// With a localization this reads that localization exactly. The public `localizedString(forKey:value:table:localizations:)` is not a replacement: it picks the best match among the localizations of the bundle, which are the `.lproj` directories, so it does not find a localization that only a loctable has.
private func lookUp(_ bundle: Bundle, _ key: String, table: String?, value: String? = nil, localization: String? = nil) -> String {
    guard let localization else {
        return bundle.localizedString(forKey: key, value: value, table: table)
    }
    // The SPI of NSBundle, which reads exactly one localization
    return bundle.localizedString(forKey: key, value: value, table: table, localization: localization)
}

/// macOS has no device-specific resources, so the tests that use them do not run there.
private let hasDeviceSpecificResources: Bool = {
#if os(macOS)
    false
#else
    true
#endif
}()

private extension BundleBuilder {
    /// A bundle that is not shared. In the framework it also keeps the strings of every localization in its cache.
    func testUniqueWithExtendedStringCache(_ tester: (Bundle) throws -> Void) throws {
#if FOUNDATION_FRAMEWORK
        try test(unique: true, options: .withExtendedLocalizedStringCache, tester)
#else
        try test(unique: true, tester)
#endif
    }
}

@Suite("Bundle Loctables")
private struct BundleLoctableTests {
    private let loctableWithGenericAndDeviceSpecificStrings = {
        let product = ProductAndPlatform.productName
        return BundleBuilder {
            Resources {
                LocTable("test") {
                    "en" => [
                        "platform-specific" : "generic-value"
                    ]
                    "en~\(product)" => [
                        "platform-specific" : "platform-specific-value"
                    ]
                    "uk" => [
                        "platform-specific" : "generic-value.uk"
                    ]
                    "uk~\(product)" => [
                        "platform-specific" : "platform-specific-value.uk"
                    ]
                }
            }
        }
    }()

    @Test(.enabled(if: hasDeviceSpecificResources))
    func genericAndDeviceSpecificStrings() throws {
        try loctableWithGenericAndDeviceSpecificStrings.test { bundle in
            #expect(lookUp(bundle, "platform-specific", table: "test") == "platform-specific-value")
        }
    }

    @Test(.enabled(if: hasDeviceSpecificResources))
    func genericAndDeviceSpecificStringsInExplicitLocalization() throws {
        try loctableWithGenericAndDeviceSpecificStrings.test { bundle in
            #expect(lookUp(bundle, "platform-specific", table: "test", localization: "uk") == "platform-specific-value.uk")
        }
    }

    private let loctableWithGenericStringsDictPlatformSpecificStrings = {
        let platform = ProductAndPlatform.platformName
        return BundleBuilder {
            Resources {
                LocTable("test") {
                    "en" => [
                        "teststring1" : [ "NSStringLocalizedFormatKey" : "teststring2" ],
                        "teststring3" : [ "NSStringLocalizedFormatKey" : "teststring4" ]
                    ]
                    "en-\(platform)" => [
                        "platform-specific" : "platform-specific-value"
                    ]
                    "uk" => [
                        "teststring1" : [ "NSStringLocalizedFormatKey" : "teststring2.uk" ],
                        "teststring3" : [ "NSStringLocalizedFormatKey" : "teststring4.uk" ]
                    ]
                    "uk-\(platform)" => [
                        "platform-specific" : "platform-specific-value.uk"
                    ]
                }
            }
        }
    }()

    @Test func genericStringsDictPlatformSpecificStrings() throws {
        try loctableWithGenericStringsDictPlatformSpecificStrings.test { bundle in
#if FOUNDATION_FRAMEWORK
            #expect(lookUp(bundle, "teststring1", table: "test") == "teststring2")
            #expect(lookUp(bundle, "teststring3", table: "test") == "teststring4")
#endif
            #expect(lookUp(bundle, "platform-specific", table: "test") == "platform-specific-value")
        }
    }

    @Test func genericStringsDictPlatformSpecificStringsInExplicitLocalization() throws {
        try loctableWithGenericStringsDictPlatformSpecificStrings.test { bundle in
#if FOUNDATION_FRAMEWORK
            #expect(lookUp(bundle, "teststring1", table: "test", localization: "uk") == "teststring2.uk")
            #expect(lookUp(bundle, "teststring3", table: "test", localization: "uk") == "teststring4.uk")
#endif
            #expect(lookUp(bundle, "platform-specific", table: "test", localization: "uk") == "platform-specific-value.uk")
        }
    }

    private let loctableWithGenericStringsPlatformSpecificStringsDict = {
        let platform = ProductAndPlatform.platformName
        return BundleBuilder {
            Resources {
                LocTable("test") {
                    "en-\(platform)" => [
                        "teststring1" : [ "NSStringLocalizedFormatKey" : "teststring2" ],
                        "teststring3" : [ "NSStringLocalizedFormatKey" : "teststring4" ]
                    ]
                    "en" => [
                        "platform-specific" : "platform-specific-value"
                    ]
                    "uk-\(platform)" => [
                        "teststring1" : [ "NSStringLocalizedFormatKey" : "teststring2.uk" ],
                        "teststring3" : [ "NSStringLocalizedFormatKey" : "teststring4.uk" ]
                    ]
                    "uk" => [
                        "platform-specific" : "platform-specific-value.uk"
                    ]
                }
            }
        }
    }()

    @Test func genericStringsPlatformSpecificStringsDict() throws {
        try loctableWithGenericStringsPlatformSpecificStringsDict.test { bundle in
#if FOUNDATION_FRAMEWORK
            #expect(lookUp(bundle, "teststring1", table: "test") == "teststring2")
            #expect(lookUp(bundle, "teststring3", table: "test") == "teststring4")
#endif
            #expect(lookUp(bundle, "platform-specific", table: "test") == "platform-specific-value")
        }
    }

    @Test func genericStringsPlatformSpecificStringsDictInExplicitLocalization() throws {
        try loctableWithGenericStringsPlatformSpecificStringsDict.test { bundle in
#if FOUNDATION_FRAMEWORK
            #expect(lookUp(bundle, "teststring1", table: "test", localization: "uk") == "teststring2.uk")
            #expect(lookUp(bundle, "teststring3", table: "test", localization: "uk") == "teststring4.uk")
#endif
            #expect(lookUp(bundle, "platform-specific", table: "test", localization: "uk") == "platform-specific-value.uk")
        }
    }

    @Test func nonASCIIKeys() throws {
        try BundleBuilder {
            Resources {
                LocTable("test") {
                    "en" => [
                        "Curly “.txt” in key" : "v1",
                        "Couldn’t use a curly" : "v2",
                    ]
                }
            }
        }.test { bundle in
            #expect(lookUp(bundle, "Curly “.txt” in key", table: "test") == "v1")
            #expect(lookUp(bundle, "Couldn’t use a curly", table: "test") == "v2")
        }
    }

    @Test func twoLoctablesReadInEveryLocalization() throws {
        // The data of the files a bundle reads localized strings from is cached by path, and one loctable normally serves every localization, so each path is looked up once per localization. This checks that a lookup gets the contents of its own file: a cache that matched paths too loosely would answer for "second" with the contents of "first".
        let localizations = ["en", "uk", "de"]

        try BundleBuilder {
            Resources {
                LocTable("first") {
                    "en" => [ "key" : "first.en" ]
                    "uk" => [ "key" : "first.uk" ]
                    "de" => [ "key" : "first.de" ]
                }
                LocTable("second") {
                    "en" => [ "key" : "second.en" ]
                    "uk" => [ "key" : "second.uk" ]
                    "de" => [ "key" : "second.de" ]
                }
            }
        }.test { bundle in
            // Twice around, so the second pass is served from the cache rather than from the file.
            for _ in 0..<2 {
                for localization in localizations {
                    #expect(lookUp(bundle, "key", table: "first", localization: localization) == "first.\(localization)")
                    #expect(lookUp(bundle, "key", table: "second", localization: localization) == "second.\(localization)")
                }
            }
        }
    }

    @Test func uniqueBundleLoctableCache() throws {
        try BundleBuilder {
            InfoPlist {
                "Test" => "Unlocalized"
            }
            Resources {
                LocTable("InfoPlist") {
                    "en" => [
                        "Test" : "Localized"
                    ]
                }
            }
        }.test(unique: true) { bundle in
#if FOUNDATION_FRAMEWORK
            // Pull in the loctable cache via InfoPlist loading.
            #expect(bundle.localizedInfoDictionary as? [String : String] == ["Test" : "Localized"])
#endif

            // Try to access the string directly.
            #expect(lookUp(bundle, "Test", table: "InfoPlist") == "Localized")
        }
    }

    @Test func stringsFileOverridesLoctableAndOtherLocalizationReadsLoctable() throws {
        try BundleBuilder {
            Resources {
                LocTable("Test") {
                    "en" => [
                        "Test" : "Localized"
                    ]
                    "uk" => [
                        "Test" : "Localized.uk"
                    ]
                }
                LProj("en") {
                    StringsTable("Test") {
                        "Test" => "Localized.lproj"
                    }
                }
                LProj("uk") { }
            }
        }.test { bundle in
            // First attempt to load the English strings from the lproj.
            #expect(lookUp(bundle, "Test", table: "Test", value: "FAIL", localization: "en") == "Localized.lproj")

            // Then, with the state that operation cached, load another localization's string from the loctable.
            #expect(lookUp(bundle, "Test", table: "Test", value: "FAIL", localization: "uk") == "Localized.uk")

            // And the first lookup still gives the same answer.
            #expect(lookUp(bundle, "Test", table: "Test", value: "FAIL", localization: "en") == "Localized.lproj")
        }
    }

    @Test func emptyKeyAndEmptyValue() throws {
        try BundleBuilder {
            Resources {
                LocTable("Localizable") {
                    "en" => [
                        "" : "hi",
                        "x" : ""
                    ]
                }
            }
        }.test(unique: true) { bundle in
            #expect(lookUp(bundle, "", table: nil, value: "") == "hi")
            #expect(lookUp(bundle, "x", table: nil, value: "x") == "")
        }
    }

    private let loctableTestBundle = BundleBuilder {
        Resources {
            LocTable("loctabletest") {
                "en" => [
                    "en-only" : "en-only.en",
                    "longstringsonottaggedpointerNSString" : "longstringsonottaggedpointerNSString.en",
                    "overridden-all" : "overridden-all-loctable.en",
                    "overridden-strings" : "overridden-strings-loctable.en",
                ]
                "he" => [
                    "longstringsonottaggedpointerNSString" : "longstringsonottaggedpointerNSString.he",
                    "overridden-all" : "overridden-all-loctable.he",
                    "overridden-strings" : "overridden-strings-loctable.he",
                ]
            }
        }
    }

    @Test func lookUpInPreferredAndExplicitLocalizations() throws {
        try loctableTestBundle.test { bundle in
            #expect(lookUp(bundle, "longstringsonottaggedpointerNSString", table: "loctabletest") == "longstringsonottaggedpointerNSString.en")
            #expect(lookUp(bundle, "longstringsonottaggedpointerNSString", table: "loctabletest", localization: "he") == "longstringsonottaggedpointerNSString.he")
            #expect(lookUp(bundle, "en-only", table: "loctabletest") == "en-only.en")

            // A key that the other localization does not have comes back as the key.
            #expect(lookUp(bundle, "en-only", table: "loctabletest", localization: "he") == "en-only")
        }
    }

    @Test func lookUpInUniqueBundle() throws {
        try loctableTestBundle.test(unique: true) { bundle in
            #expect(lookUp(bundle, "longstringsonottaggedpointerNSString", table: "loctabletest", localization: "he") == "longstringsonottaggedpointerNSString.he")
            #expect(lookUp(bundle, "longstringsonottaggedpointerNSString", table: "loctabletest", localization: "en") == "longstringsonottaggedpointerNSString.en")
        }
    }

    @Test func stringsFilesOverrideLoctableStrings() throws {
        try BundleBuilder {
            Resources {
                LocTable("loctablestringsoverride") {
                    "en" => [
                        "overridden-strings" : "overridden-strings-loctable.en"
                    ]
                    "he" => [
                        "overridden-strings" : "overridden-strings-loctable.he"
                    ]
                }
                LProj("en") {
                    StringsTable("loctablestringsoverride") {
                        "overridden-strings" => "overridden-strings-strings.en"
                    }
                }
                LProj("he") {
                    StringsTable("loctablestringsoverride") {
                        "overridden-all" => "overridden-all-strings.he"
                        "overridden-strings" => "overridden-strings-strings.he"
                    }
                }
            }
        }.test { bundle in
            #expect(lookUp(bundle, "overridden-strings", table: "loctablestringsoverride") == "overridden-strings-strings.en")
            #expect(lookUp(bundle, "overridden-strings", table: "loctablestringsoverride", localization: "he") == "overridden-strings-strings.he")
        }
    }

    @Test func wholeTableFromLoctableAndOverridingStringsFile() throws {
        try BundleBuilder {
            Resources {
                LocTable("loctabletest") {
                    "en" => [
                        "en-only" : "en-only.en",
                        "longstringsonottaggedpointerNSString" : "longstringsonottaggedpointerNSString.en",
                        "overridden-all" : "overridden-all-loctable.en",
                        "overridden-strings" : "overridden-strings-loctable.en",
                    ]
                    "he" => [
                        "longstringsonottaggedpointerNSString" : "longstringsonottaggedpointerNSString.he",
                        "overridden-all" : "overridden-all-loctable.he",
                        "overridden-strings" : "overridden-strings-loctable.he",
                    ]
                }
                LocTable("loctablestringsoverride") {
                    "en" => [
                        "overridden-strings" : "overridden-strings-loctable.en"
                    ]
                    "he" => [
                        "overridden-strings" : "overridden-strings-loctable.he"
                    ]
                }
                LProj("en") {
                    StringsTable("loctablestringsoverride") {
                        "overridden-strings" => "overridden-strings-strings.en"
                    }
                }
            }
        }.test { bundle in
            let expectedEnglish = [
                "en-only" : "en-only.en",
                "longstringsonottaggedpointerNSString" : "longstringsonottaggedpointerNSString.en",
                "overridden-all" : "overridden-all-loctable.en",
                "overridden-strings" : "overridden-strings-loctable.en",
            ]
            #expect(bundle.localizedStrings(forTable: "loctabletest", localization: "en") == expectedEnglish)
            #expect(bundle.localizedStrings(forTable: "loctabletest", localization: nil) == expectedEnglish)

            #expect(bundle.localizedStrings(forTable: "loctabletest", localization: "he") == [
                "longstringsonottaggedpointerNSString" : "longstringsonottaggedpointerNSString.he",
                "overridden-all" : "overridden-all-loctable.he",
                "overridden-strings" : "overridden-strings-loctable.he",
            ])

            // The strings file replaces what the loctable has for the same key.
            #expect(bundle.localizedStrings(forTable: "loctablestringsoverride", localization: "en") == [
                "overridden-strings" : "overridden-strings-strings.en"
            ])

            #expect(bundle.localizedStrings(forTable: "loctabletest", localization: "doesnotexist") == [:])
            #expect(bundle.localizedStrings(forTable: "doesnotexist", localization: nil) == [:])
        }
    }

    @Test func malformedLoctableGivesDefaultValue() throws {
        let garbage = Data("this is { not a ( property list".utf8)
        try BundleBuilder {
            Resources {
                DataFile("malformed.loctable", contents: garbage)
                LProj("en") {
                    DataFile("malformed.strings", contents: garbage)
                }
            }
        }.test { bundle in
            #expect(lookUp(bundle, "foo", table: "malformed", value: "bar") == "bar")
            #expect(lookUp(bundle, "foo", table: "malformed") == "foo")
            #expect(bundle.localizedStrings(forTable: "malformed", localization: nil) == [:])
        }
    }

    @Test func emptyStringsTable() throws {
        // The table is read twice, because the second read comes from the cache.
        try BundleBuilder {
            Resources {
                LProj("en") {
                    StringsTable("Localizable", format: .xml) { }
                }
            }
        }.test(folderName: "Bundle.bundle") { bundle in
            #expect(bundle.localizedStrings(forTable: "Localizable", localization: nil) == [:])
            #expect(bundle.localizedStrings(forTable: "Localizable", localization: nil) == [:])
        }
    }
}

@Suite("Bundle Localized Strings")
private struct BundleLocalizedStringsTests {
    @Test func binaryAndXMLStringsTablesInOneBundle() throws {
        // A file's binary plist is scanned once when it is read and shared with every reader of it. An XML plist has no map.
        // This puts one of each in the same bundle, behind the same cache, and reads both more than once.
        try BundleBuilder {
            Resources {
                LProj("en") {
                    StringsTable("mixed", format: .binary) {
                        "key" => "binary.en"
                    }
                }
                LProj("uk") {
                    StringsTable("mixed", format: .xml) {
                        "key" => "xml.uk"
                    }
                }
            }
        }.test { bundle in
            for _ in 0..<2 {
                #expect(lookUp(bundle, "key", table: "mixed", localization: "en") == "binary.en")
                #expect(lookUp(bundle, "key", table: "mixed", localization: "uk") == "xml.uk")
            }
        }
    }

    @Test func colonsInStringsKeys() throws {
        try BundleBuilder {
            Resources {
                LProj("en") {
                    StringsTable("Test") {
                        "key:with:colon" => "value"
                    }
                    StringsDictTable("Test") {
                        "stringsdict:key" => "stringsdictvalue"
                    }
                }
            }
        }.test { bundle in
            #expect(lookUp(bundle, "key:with:colon", table: "Test", value: "FAIL") == "value")
            #expect(lookUp(bundle, "stringsdict:key", table: "Test", value: "FAIL") == "stringsdictvalue")
        }
    }

#if FOUNDATION_FRAMEWORK
    @Test func stringsDictOnlyWholeTable() throws {
        let format = "en.format.string.long.enough.to.skip.tagged.encoding.%#@v@"
        try BundleBuilder {
            Resources {
                LProj("en") {
                    StringsDictTable("T") {
                        "k" => [
                            "NSStringLocalizedFormatKey": format,
                            "v": [
                                "NSStringFormatSpecTypeKey": "NSStringPluralRuleType",
                                "NSStringFormatValueTypeKey": "d",
                                "one": "en.one",
                                "other": "en.other",
                            ]
                        ]
                    }
                }
            }
        }.test(unique: true) { bundle in
            #expect(bundle.localizedStrings(forTable: "T", localization: nil)["k"] == format)

            // A subsequent single-key lookup must resolve from the cache, not return the raw key.
            #expect(lookUp(bundle, "k", table: "T", value: "not-found") == format)
        }
    }
#endif // FOUNDATION_FRAMEWORK

    // MARK: - Strings and stringsdict from different sources

    private let genericStringsFileAndLoctableWithDeviceSpecificStringsDictBundle = {
        let platform = ProductAndPlatform.platformName
        return BundleBuilder {
            Resources {
                LProj("en") {
                    StringsTable("test") {
                        "stringskey" => "stringsval"
                    }
                }
                LProj("uk") {
                    StringsTable("test") {
                        "stringskey" => "stringsval.uk"
                    }
                }
                LocTable("test") {
                    "en-\(platform)" => [
                        "teststring1" : [ "NSStringLocalizedFormatKey" : "teststring2" ],
                        "teststring3" : [ "NSStringLocalizedFormatKey" : "teststring4" ]
                    ]
                    "uk-\(platform)" => [
                        "teststring1" : [ "NSStringLocalizedFormatKey" : "teststring2.uk" ],
                        "teststring3" : [ "NSStringLocalizedFormatKey" : "teststring4.uk" ]
                    ]
                }
            }
        }
    }()

    @Test func genericStringsFileAndLoctableWithDeviceSpecificStringsDict() throws {
        try genericStringsFileAndLoctableWithDeviceSpecificStringsDictBundle.test { bundle in
#if FOUNDATION_FRAMEWORK
            #expect(lookUp(bundle, "teststring1", table: "test") == "teststring2")
            #expect(lookUp(bundle, "teststring3", table: "test") == "teststring4")
#endif
            #expect(lookUp(bundle, "stringskey", table: "test") == "stringsval")
        }
    }

    @Test func genericStringsFileAndLoctableWithDeviceSpecificStringsDictInExplicitLocalization() throws {
        try genericStringsFileAndLoctableWithDeviceSpecificStringsDictBundle.test { bundle in
#if FOUNDATION_FRAMEWORK
            #expect(lookUp(bundle, "teststring1", table: "test", localization: "uk") == "teststring2.uk")
            #expect(lookUp(bundle, "teststring3", table: "test", localization: "uk") == "teststring4.uk")
#endif
            #expect(lookUp(bundle, "stringskey", table: "test", localization: "uk") == "stringsval.uk")
        }
    }

    /// With the extended string cache, a localization that has only a `.strings` file still gets its `.stringsdict` content from the loctable, on the first lookup and on the lookups after it, in any order.
#if FOUNDATION_FRAMEWORK
    @Test(arguments: [["stringskey", "teststring1", "teststring3"], ["teststring1", "stringskey", "teststring3"], ["teststring3", "teststring1", "stringskey"]])
#else
    @Test(arguments: [["stringskey"]])
#endif
    func extendedCacheStringsFileAndLoctableStringsDict(keys: [String]) throws {
        let expected = ["stringskey" : "stringsval", "teststring1" : "teststring2", "teststring3" : "teststring4"]
        let expectedUK = ["stringskey" : "stringsval.uk", "teststring1" : "teststring2.uk", "teststring3" : "teststring4.uk"]
        try genericStringsFileAndLoctableWithDeviceSpecificStringsDictBundle.testUniqueWithExtendedStringCache { bundle in
            for round in 0..<2 {
                for key in keys {
                    #expect(lookUp(bundle, key, table: "test", localization: "uk") == expectedUK[key], "round \(round), key \(key), order \(keys)")
                }
                for key in keys {
                    #expect(lookUp(bundle, key, table: "test") == expected[key], "preferred language, round \(round), key \(key), order \(keys)")
                }
            }
        }
    }

    private let genericStringsDictFileAndLoctableWithDeviceSpecificStringsBundle = {
        let platform = ProductAndPlatform.platformName
        return BundleBuilder {
            Resources {
                LProj("en") {
                    StringsDictTable("test") {
                        "stringsdictkey" => "stringsdictval"
                    }
                }
                LProj("uk") {
                    StringsDictTable("test") {
                        "stringsdictkey" => "stringsdictval.uk"
                    }
                }
                LocTable("test") {
                    "en-\(platform)" => [
                        "teststring1" : "teststring2",
                        "teststring3" : "teststring4"
                    ]
                    "uk-\(platform)" => [
                        "teststring1" : "teststring2.uk",
                        "teststring3" : "teststring4.uk"
                    ]
                }
            }
        }
    }()

    @Test func genericStringsDictFileAndLoctableWithDeviceSpecificStrings() throws {
        try genericStringsDictFileAndLoctableWithDeviceSpecificStringsBundle.test { bundle in
            #expect(lookUp(bundle, "teststring1", table: "test") == "teststring2")
            #expect(lookUp(bundle, "teststring3", table: "test") == "teststring4")
            #expect(lookUp(bundle, "stringsdictkey", table: "test") == "stringsdictval")
        }
    }

    @Test func genericStringsDictFileAndLoctableWithDeviceSpecificStringsInExplicitLocalization() throws {
        try genericStringsDictFileAndLoctableWithDeviceSpecificStringsBundle.test { bundle in
            #expect(lookUp(bundle, "teststring1", table: "test", localization: "uk") == "teststring2.uk")
            #expect(lookUp(bundle, "teststring3", table: "test", localization: "uk") == "teststring4.uk")
            #expect(lookUp(bundle, "stringsdictkey", table: "test", localization: "uk") == "stringsdictval.uk")
        }
    }

    /// The same as `extendedCacheStringsFileAndLoctableStringsDict`, with the kinds the other way round: the localization has only a `.stringsdict` file and the loctable supplies the `.strings` content.
    @Test(arguments: [["stringsdictkey", "teststring1", "teststring3"], ["teststring1", "stringsdictkey", "teststring3"], ["teststring3", "teststring1", "stringsdictkey"]])
    func extendedCacheStringsDictFileAndLoctableStrings(keys: [String]) throws {
        let expected = ["stringsdictkey" : "stringsdictval", "teststring1" : "teststring2", "teststring3" : "teststring4"]
        let expectedUK = ["stringsdictkey" : "stringsdictval.uk", "teststring1" : "teststring2.uk", "teststring3" : "teststring4.uk"]
        try genericStringsDictFileAndLoctableWithDeviceSpecificStringsBundle.testUniqueWithExtendedStringCache { bundle in
            for round in 0..<2 {
                for key in keys {
                    #expect(lookUp(bundle, key, table: "test", localization: "uk") == expectedUK[key], "round \(round), key \(key), order \(keys)")
                }
                for key in keys {
                    #expect(lookUp(bundle, key, table: "test") == expected[key], "preferred language, round \(round), key \(key), order \(keys)")
                }
            }
        }
    }

    private let deviceSpecificStringsFileAndLoctableWithGenericStringsDictBundle = {
        let platform = ProductAndPlatform.platformName
        return BundleBuilder {
            Resources {
                LProj("en") {
                    StringsTable("test-\(platform)") {
                        "stringskey" => "stringsval"
                    }
                }
                LProj("uk") {
                    StringsTable("test-\(platform)") {
                        "stringskey" => "stringsval.uk"
                    }
                }
                LocTable("test") {
                    "en" => [
                        "teststring1" : [ "NSStringLocalizedFormatKey" : "teststring2" ],
                        "teststring3" : [ "NSStringLocalizedFormatKey" : "teststring4" ]
                    ]
                    "uk" => [
                        "teststring1" : [ "NSStringLocalizedFormatKey" : "teststring2.uk" ],
                        "teststring3" : [ "NSStringLocalizedFormatKey" : "teststring4.uk" ]
                    ]
                }
            }
        }
    }()

    @Test func deviceSpecificStringsFileAndLoctableWithGenericStringsDict() throws {
        try deviceSpecificStringsFileAndLoctableWithGenericStringsDictBundle.test { bundle in
#if FOUNDATION_FRAMEWORK
            #expect(lookUp(bundle, "teststring1", table: "test") == "teststring2")
            #expect(lookUp(bundle, "teststring3", table: "test") == "teststring4")
#endif
            #expect(lookUp(bundle, "stringskey", table: "test") == "stringsval")
        }
    }

    @Test func deviceSpecificStringsFileAndLoctableWithGenericStringsDictInExplicitLocalization() throws {
        try deviceSpecificStringsFileAndLoctableWithGenericStringsDictBundle.test { bundle in
#if FOUNDATION_FRAMEWORK
            #expect(lookUp(bundle, "teststring1", table: "test", localization: "uk") == "teststring2.uk")
            #expect(lookUp(bundle, "teststring3", table: "test", localization: "uk") == "teststring4.uk")
#endif
            #expect(lookUp(bundle, "stringskey", table: "test", localization: "uk") == "stringsval.uk")
        }
    }

    private let deviceSpecificStringsDictFileAndLoctableWithGenericStringsBundle = {
        let platform = ProductAndPlatform.platformName
        return BundleBuilder {
            Resources {
                LProj("en") {
                    StringsDictTable("test-\(platform)") {
                        "stringsdictkey" => "stringsdictval"
                    }
                }
                LProj("uk") {
                    StringsDictTable("test-\(platform)") {
                        "stringsdictkey" => "stringsdictval.uk"
                    }
                }
                LocTable("test") {
                    "en" => [
                        "teststring1" : "teststring2",
                        "teststring3" : "teststring4"
                    ]
                    "uk" => [
                        "teststring1" : "teststring2.uk",
                        "teststring3" : "teststring4.uk"
                    ]
                }
            }
        }
    }()

    @Test func deviceSpecificStringsDictFileAndLoctableWithGenericStrings() throws {
        try deviceSpecificStringsDictFileAndLoctableWithGenericStringsBundle.test { bundle in
            #expect(lookUp(bundle, "teststring1", table: "test") == "teststring2")
            #expect(lookUp(bundle, "teststring3", table: "test") == "teststring4")
            #expect(lookUp(bundle, "stringsdictkey", table: "test") == "stringsdictval")
        }
    }

    @Test func deviceSpecificStringsDictFileAndLoctableWithGenericStringsInExplicitLocalization() throws {
        try deviceSpecificStringsDictFileAndLoctableWithGenericStringsBundle.test { bundle in
            #expect(lookUp(bundle, "teststring1", table: "test", localization: "uk") == "teststring2.uk")
            #expect(lookUp(bundle, "teststring3", table: "test", localization: "uk") == "teststring4.uk")
            #expect(lookUp(bundle, "stringsdictkey", table: "test", localization: "uk") == "stringsdictval.uk")
        }
    }

    // MARK: - Device-specific stringsdict rules

    @Test func deviceSpecificStringsDict() throws {
        try BundleBuilder {
            Resources {
                LProj("en") {
                    StringsTable("device_specific") {
                        "foo" => "bar"
                        "iPadValueKey" => "Default"
                        "NoMacValueKey" => "Default"
                        "NoMacValueKeyWithOther" => "Default"
                        "otherKey" => "Something Else"
                        "UserInstructions" => "Interact here"
                        "UserInstructionsVariableWidth" => "Interact here"
                    }
                    StringsDictTable("device_specific") {
                        "iPadValueKey" => [
                            "NSStringDeviceSpecificRuleType" : [
                                "ipad" : "iPad",
                                "iphone" : "iPhone",
                            ]
                        ]
                        "NoMacValueKey" => [
                            "NSStringDeviceSpecificRuleType" : [
                                "iphone" : "iPhone",
                            ]
                        ]
                        "NoMacValueKeyWithOther" => [
                            "NSStringDeviceSpecificRuleType" : [
                                "iphone" : "iPhone",
                                "other" : "StringsDictDefault",
                            ]
                        ]
                        "UserInstructions" => [
                            "NSStringDeviceSpecificRuleType" : [
                                "appletv" : "Press here",
                                "applevision" : "Pinch here",
                                "iphone" : "Tap here",
                                "mac" : "Click here",
                            ]
                        ]
                        "UserInstructionsVariableWidth" => [
                            "NSStringDeviceSpecificRuleType" : [
                                "appletv" : "Press here",
                                "applevision" : "Pinch here",
                                "iphone" : "Tap here",
                                "mac" : [
                                    "NSStringVariableWidthRuleType" : [
                                        "100" : "ClkHere",
                                        "200" : "Click here",
                                        "300" : "Please click here",
                                    ]
                                ],
                            ]
                        ]
                    }
                }
            }
        }.test { bundle in
            let userInstructions = lookUp(bundle, "UserInstructions", table: "device_specific")
#if os(macOS)
            #expect(userInstructions == "Click here")
#elseif os(visionOS)
            #expect(userInstructions == "Pinch here")
#elseif os(iOS)
            #expect(userInstructions == "Tap here")
#elseif os(tvOS)
            #expect(userInstructions == "Press here")
#else
            // The value in the strings file
            #expect(userInstructions == "Interact here")
#endif

            // This version has a specific key only for iPhone. Others fall back to the value in the strings file.
            let noMacValue = lookUp(bundle, "NoMacValueKey", table: "device_specific")
#if os(visionOS)
#elseif os(iOS)
            #expect(noMacValue == "iPhone")
#else
            #expect(noMacValue == "Default")
#endif

            // Same thing as above, but the stringsdict has the "other" key, which is used instead of the strings file as the fallback.
            let noMacValueWithOther = lookUp(bundle, "NoMacValueKeyWithOther", table: "device_specific")
#if os(visionOS)
#elseif os(iOS)
            #expect(noMacValueWithOther == "iPhone")
#else
            #expect(noMacValueWithOther == "StringsDictDefault")
#endif

            // This version has a specific key for iPad.
            let iPadValue = lookUp(bundle, "iPadValueKey", table: "device_specific")
#if os(iOS)
            if ProductAndPlatform.productName == "ipad" {
                #expect(iPadValue == "iPad")
            } else if ProductAndPlatform.productName == "iphone" {
                #expect(iPadValue == "iPhone")
            }
#else
            #expect(iPadValue == "Default")
#endif

            // This string has nothing in the stringsdict.
            #expect(lookUp(bundle, "otherKey", table: "device_specific") == "Something Else")

            // The variable width rule inside the device-specific rule is only checked where the device does not pick it. On macOS the result is a string that varies with the presentation width.
#if !os(macOS)
            let variableWidth = lookUp(bundle, "UserInstructionsVariableWidth", table: "device_specific")
#if os(visionOS)
            #expect(variableWidth == "Pinch here")
#elseif os(iOS)
            #expect(variableWidth == "Tap here")
#elseif os(tvOS)
            #expect(variableWidth == "Press here")
#else
            #expect(variableWidth == "Interact here")
#endif
#endif
        }
    }
}

#if FOUNDATION_FRAMEWORK
@Suite("Bundle Stringsdict Formatting")
private struct BundleStringsDictFormattingTests {
    private static let englishLocale = Locale(identifier: "en_US")

    private let pluralizedBundle = BundleBuilder {
        Resources {
            LProj("en") {
                StringsDictTable("pluralized") {
                    "test" => [
                        "NSStringLocalizedFormatKey" : "%#@files@",
                        "files" : [
                            "NSStringFormatSpecTypeKey" : "NSStringPluralRuleType",
                            "NSStringFormatValueTypeKey" : "d",
                            "one" : "en.%d file remaining",
                            "other" : "en.%d files remaining",
                        ]
                    ]
                    "test_48472753" => [
                        "NSStringLocalizedFormatKey" : "%#@case@",
                        "case" : [
                            "NSStringFormatSpecTypeKey" : "NSStringPluralRuleType",
                            "NSStringFormatValueTypeKey" : "d",
                            "one" : "one",
                            "other" : "other",
                        ]
                    ]
                }
            }
            LProj("he") {
                StringsDictTable("pluralized") {
                    "test" => [
                        "NSStringLocalizedFormatKey" : "%#@files@",
                        "files" : [
                            "NSStringFormatSpecTypeKey" : "NSStringPluralRuleType",
                            "NSStringFormatValueTypeKey" : "d",
                            "one" : "he.%d file remaining",
                            "other" : "he.%d files remaining",
                        ]
                    ]
                    "test_48472753" => [
                        "NSStringLocalizedFormatKey" : "%#@case@",
                        "case" : [
                            "NSStringFormatSpecTypeKey" : "NSStringPluralRuleType",
                            "NSStringFormatValueTypeKey" : "d",
                            "one" : "one",
                            "other" : "other",
                            "two" : "two",
                        ]
                    ]
                }
            }
            LProj("ro") {
                StringsDictTable("pluralized") {
                    "test_48472753" => [
                        "NSStringLocalizedFormatKey" : "%#@case@",
                        "case" : [
                            "NSStringFormatSpecTypeKey" : "NSStringPluralRuleType",
                            "NSStringFormatValueTypeKey" : "d",
                            "few" : "few",
                            "one" : "one",
                            "other" : "other",
                        ]
                    ]
                }
            }
        }
    }

    @Test func pluralFormatInEnglish() throws {
        try pluralizedBundle.test { bundle in
            let format = lookUp(bundle, "test", table: "pluralized", localization: "en")
            #expect(String(format: format, locale: Self.englishLocale, 1) == "en.1 file remaining")
            #expect(String(format: format, locale: Self.englishLocale, 10) == "en.10 files remaining")
        }
    }

    @Test func pluralFormatInExplicitLocalization() throws {
        try pluralizedBundle.test { bundle in
            let format = lookUp(bundle, "test", table: "pluralized", localization: "he")
            #expect(String(format: format, locale: Self.englishLocale, 1) == "he.1 file remaining")
            #expect(String(format: format, locale: Self.englishLocale, 10) == "he.10 files remaining")
        }
    }

    struct PluralExpectation : Sendable, CustomTestStringConvertible {
        var language: String
        var locale: String
        var categories: [String]
        var testDescription: String { language }
    }

    // The categories are what the plural rules of the locale select for the values 0 through 9. The English row is the baseline. The other rows differ from it, so a failure that falls back to the English rules shows as "two" and "few" turning into "other".
    @Test(arguments: [
        PluralExpectation(language: "en", locale: "en_US", categories: ["other", "one", "other", "other", "other", "other", "other", "other", "other", "other"]),
        PluralExpectation(language: "he", locale: "he_IL", categories: ["other", "one", "two", "other", "other", "other", "other", "other", "other", "other"]),
        PluralExpectation(language: "ro", locale: "ro_RO", categories: ["few", "one", "few", "few", "few", "few", "few", "few", "few", "few"]),
    ])
    func pluralRulesWithLongLocaleIdentifier(expectation: PluralExpectation) throws {
        try pluralizedBundle.test { bundle in
            let format = lookUp(bundle, "test_48472753", table: "pluralized", localization: expectation.language)

            // A locale identifier longer than 20 characters used to fall back to the English rules. The attribute makes the identifier long. It must not be one that the locale has by default, or it is removed from the identifier.
            let locale = Locale(identifier: expectation.locale + "@calendar=buddhist")
            for number in 0..<10 {
                #expect(String(format: format, locale: locale, number) == expectation.categories[number], "number \(number)")
            }
        }
    }

    struct PositionalExpectation : Sendable, CustomTestStringConvertible {
        var key: String
        var first: Int
        var second: Int
        var expected: String
        var testDescription: String { "\(key) \(first), \(second)" }
    }

    // In `test1` the arguments are the total, the count of others, and the name. In `test2` the second and third are swapped.
    @Test(arguments: [
        PositionalExpectation(key: "test1", first: 1, second: 0, expected: "'file.txt'"),
        PositionalExpectation(key: "test1", first: 2, second: 1, expected: "'file.txt' and 1 other"),
        PositionalExpectation(key: "test1", first: 3, second: 2, expected: "'file.txt' and 2 others"),
        PositionalExpectation(key: "test2", first: 1, second: 0, expected: "'file.txt'"),
        PositionalExpectation(key: "test2", first: 2, second: 1, expected: "'file.txt' and 1 other"),
        PositionalExpectation(key: "test2", first: 3, second: 2, expected: "'file.txt' and 2 others"),
    ])
    func complexPositionalSpecifiers(expectation: PositionalExpectation) throws {
        try BundleBuilder {
            Resources {
                LProj("en") {
                    StringsDictTable("positional") {
                        "test1" => [
                            "NSStringLocalizedFormatKey" : "%1$#@numItems@",
                            "numItems" : [
                                "NSStringFormatSpecTypeKey" : "NSStringPluralRuleType",
                                "NSStringFormatValueTypeKey" : "lu",
                                "one" : "'%3$@'",
                                "other" : "'%3$@' and %2$#@others@",
                            ],
                            "others" : [
                                "NSStringFormatSpecTypeKey" : "NSStringPluralRuleType",
                                "NSStringFormatValueTypeKey" : "lu",
                                "one" : "%lu other",
                                "other" : "%lu others",
                            ],
                        ]
                        "test2" => [
                            "NSStringLocalizedFormatKey" : "%1$#@numItems@",
                            "numItems" : [
                                "NSStringFormatSpecTypeKey" : "NSStringPluralRuleType",
                                "NSStringFormatValueTypeKey" : "lu",
                                "one" : "'%2$@'",
                                "other" : "'%2$@' and %3$#@others@",
                            ],
                            "others" : [
                                "NSStringFormatSpecTypeKey" : "NSStringPluralRuleType",
                                "NSStringFormatValueTypeKey" : "lu",
                                "one" : "%lu other",
                                "other" : "%lu others",
                            ],
                        ]
                    }
                }
            }
        }.test { bundle in
            let format = lookUp(bundle, expectation.key, table: "positional", localization: "en")
            let name = "file.txt" as NSString
            let arguments: [CVarArg]
            if expectation.key == "test1" {
                arguments = [expectation.first, expectation.second, name]
            } else {
                arguments = [expectation.first, name, expectation.second]
            }
            #expect(String(format: format, locale: Self.englishLocale, arguments: arguments) == expectation.expected)
        }
    }

    @Test func variableWidthRuleWithKeyAndValueTheSame() throws {
        try BundleBuilder {
            Resources {
                StringsTable("samekeyvalue") {
                    "CrashingIsFun" => "CrashingIsFun"
                }
                StringsDictTable("samekeyvalue") {
                    "CrashingIsFun" => [
                        "NSStringVariableWidthRuleType" : [
                            "1" : "CrashingIsFun"
                        ]
                    ]
                }
            }
        }.test { bundle in
            #expect(lookUp(bundle, "CrashingIsFun", table: "samekeyvalue") == "CrashingIsFun")
        }
    }

    @Test func loctablePluralizedStringsDictContent() throws {
        try BundleBuilder {
            Resources {
                LocTable("Localizable") {
                    "en" => [
                        "%lu Items" : [
                            "_count_" : [
                                "comment" : "This is a comment for a localizer",
                                "NSStringFormatSpecTypeKey" : "NSStringPluralRuleType",
                                "NSStringFormatValueTypeKey" : "lu",
                                "one" : "%lu Item",
                                "other" : "%lu Items",
                                "zero" : "%lu Items",
                            ],
                            "NSStringLocalizedFormatKey" : "%#@_count_@",
                        ]
                    ]
                }
            }
        }.test { bundle in
            let result = bundle.localizedString(forKey: "%lu Items", value: nil, table: nil)
            #expect(String(format: result, locale: Self.englishLocale, 2) == "2 Items")
        }
    }

    @Test func loctableStringsDictOverriddenByStringsDictFile() throws {
        try BundleBuilder {
            Resources {
                LocTable("loctablestringsdictoverride") {
                    "en" => [
                        "overridden-stringsdict" : "overridden-stringsdict-loctable.en"
                    ]
                    "he" => [
                        "overridden-stringsdict" : "overridden-stringsdict-loctable.he"
                    ]
                }
                LProj("en") {
                    StringsDictTable("loctablestringsdictoverride") {
                        "overridden-stringsdict" => [ "NSStringLocalizedFormatKey" : "overridden-stringsdict-stringsdict.en" ]
                    }
                }
                LProj("he") {
                    StringsDictTable("loctablestringsdictoverride") {
                        "overridden-stringsdict" => [ "NSStringLocalizedFormatKey" : "overridden-stringsdict-stringsdict.he" ]
                    }
                }
            }
        }.test { bundle in
            #expect(lookUp(bundle, "overridden-stringsdict", table: "loctablestringsdictoverride") == "overridden-stringsdict-stringsdict.en")
            #expect(lookUp(bundle, "overridden-stringsdict", table: "loctablestringsdictoverride", localization: "he") == "overridden-stringsdict-stringsdict.he")
        }
    }

    @Test func wholeTableWithVariableWidthRules() throws {
        try BundleBuilder {
            Resources {
                LProj("en") {
                    StringsTable("variable_width") {
                        "foo" => "bar"
                    }
                    StringsDictTable("variable_width") {
                        "%d files" => [
                            "NSStringVariableWidthRuleType" : [
                                "100" : "en.%d",
                                "200" : "en.%d files are selected",
                            ]
                        ]
                        "Welcome" => [
                            "NSStringVariableWidthRuleType" : [
                                "100" : "en.Hi",
                                "200" : "en.Welcome",
                                "300" : "en.Welcome to the store!",
                            ]
                        ]
                    }
                }
                LProj("ro") {
                    StringsTable("variable_width") {
                        "foo" => "bar"
                    }
                    StringsDictTable("variable_width") {
                        "%d files" => [
                            "NSStringVariableWidthRuleType" : [
                                "100" : "ro.%d",
                                "200" : "ro.%d files are selected",
                            ]
                        ]
                        "Welcome" => [
                            "NSStringVariableWidthRuleType" : [
                                "100" : "ro.Hi",
                                "200" : "ro.Welcome",
                                "300" : "ro.Welcome to the store!",
                            ]
                        ]
                    }
                }
            }
        }.test { bundle in
            let expectedEnglish = [
                "%d files" : "en.%d",
                "Welcome" : "en.Hi",
                "foo" : "bar",
            ]
            #expect(bundle.localizedStrings(forTable: "variable_width", localization: nil) == expectedEnglish)
            #expect(bundle.localizedStrings(forTable: "variable_width", localization: "en") == expectedEnglish)
            #expect(bundle.localizedStrings(forTable: "variable_width", localization: "ro") == [
                "%d files" : "ro.%d",
                "Welcome" : "ro.Hi",
                "foo" : "bar",
            ])
        }
    }
}
#endif // FOUNDATION_FRAMEWORK

@Suite("Bundle Localized Strings Concurrency")
private struct BundleLocalizedStringsConcurrencyTests {
    @Test func concurrentLookups() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer {
            try? FileManager.default.removeItem(at: directory)
        }
        try BundleBuilder {
            Resources {
                LProj("en") {
                    StringsTable("Concurrent") {
                        "first" => "first.en"
                        "second" => "second.en"
                    }
                }
                LocTable("Loctable") {
                    "en" => [
                        "first" : "loctable.first.en",
                        "second" : "loctable.second.en",
                    ]
                    "uk" => [
                        "first" : "loctable.first.uk",
                        "second" : "loctable.second.uk",
                    ]
                }
            }
        }.build(at: directory)
        let bundle = try #require(Bundle(url: directory))

        // Twice, because the second round reads what the first round cached.
        for _ in 0..<2 {
            let results = await withTaskGroup(of: [String].self, returning: [[String]].self) { group in
                for i in 0..<10 {
                    group.addTask {
                        let key = i < 5 ? "first" : "second"
                        return [
                            lookUp(bundle, key, table: "Concurrent", localization: "en"),
                            lookUp(bundle, key, table: "Loctable", localization: "en"),
                            lookUp(bundle, key, table: "Loctable", localization: "uk"),
                        ]
                    }
                }
                var all: [[String]] = []
                for await result in group {
                    all.append(result)
                }
                return all
            }

            #expect(results.count == 10)
            #expect(results.filter { $0 == ["first.en", "loctable.first.en", "loctable.first.uk"] }.count == 5)
            #expect(results.filter { $0 == ["second.en", "loctable.second.en", "loctable.second.uk"] }.count == 5)
        }
    }
}

@Suite("Bundle Swift debug strings")
private struct BundleSwiftDebugStringsTests {
    /// Strings made only of composed sequences, which are never changed.
    @Test(arguments: [
        "",
        "\u{301}",
        "\u{1F363}\u{1F370}\u{1F364}\u{1F354}",
        "\u{924}\u{94B}",
        "\u{1106}\u{1167}\u{11BC}\u{110B}\u{116A}\u{11BC}\u{1109}\u{1165}\u{11BC}",
        "a\u{306}e\u{301}i\u{335}o\u{308}u\u{303}"
    ])
    func accentuated_skipsComposedSequences(string: String) {
        #expect(string.debugAccentuated == string)
    }

    @Test(arguments: Array("!@#$%^&*() 0123456789./?';-=_+<>"))
    func accentuated_skipsSingletonCharacters(character: Character) {
        let string = String(character)
        #expect(string.debugAccentuated == string)
    }

    @Test(arguments: [
        ("nothingbutcharstobeaccented", "n\u{303}o\u{325}t\u{303}h\u{303}i\u{325}n\u{303}g\u{327}b\u{303}u\u{325}t\u{303}c\u{325}h\u{303}a\u{327}r\u{300}s\u{327}t\u{303}o\u{325}b\u{303}e\u{308}a\u{327}c\u{325}c\u{325}e\u{308}n\u{303}t\u{303}e\u{308}d\u{30A}"),
        ("Fancy string!", "F\u{30A}a\u{327}n\u{303}c\u{325}y\u{327} s\u{327}t\u{303}r\u{300}i\u{325}n\u{303}g\u{327}!"),
        ("Abcdefg 12345 !@#$% \u{E9}\u{E0}\u{E7}\u{FE} \u{1F363} end.", "A\u{308}b\u{303}c\u{325}d\u{30A}e\u{308}f\u{300}g\u{327} 12345 !@#$% \u{E9}\u{308}\u{E0}\u{303}\u{E7}\u{325}\u{FE}\u{303} \u{1F363} e\u{308}n\u{303}d\u{30A}."),
        ("\u{648}\u{627}\u{644}\u{627}\u{646} \u{623}\u{635}\u{628}\u{62D}\u{62A} \u{627}\u{644}\u{645}\u{646}\u{627}\u{647}\u{62C} \u{62E}\u{627}\u{644}\u{64A}\u{629} \u{645}\u{646} \u{643}\u{648}\u{643}\u{628} \u{628}\u{644}\u{648}\u{62A}\u{648} \u{641}\u{642}\u{62F} \u{627}\u{639}\u{62A}\u{628}\u{631}\u{648}\u{647} (\u{643}\u{648}\u{64A}\u{643}\u{628}) \u{644}\u{627} \u{643}\u{648}\u{643}\u{628}.", "\u{648}\u{300}\u{627}\u{325}\u{644}\u{303}\u{627}\u{325}\u{646}\u{30A} \u{623}\u{308}\u{635}\u{308}\u{628}\u{30A}\u{62D}\u{325}\u{62A}\u{300} \u{627}\u{325}\u{644}\u{303}\u{645}\u{325}\u{646}\u{30A}\u{627}\u{325}\u{647}\u{308}\u{62C}\u{303} \u{62E}\u{30A}\u{627}\u{325}\u{644}\u{303}\u{64A}\u{303}\u{629}\u{308} \u{645}\u{325}\u{646}\u{30A} \u{643}\u{327}\u{648}\u{300}\u{643}\u{327}\u{628}\u{30A} \u{628}\u{30A}\u{644}\u{303}\u{648}\u{300}\u{62A}\u{300}\u{648}\u{300} \u{641}\u{308}\u{642}\u{300}\u{62F}\u{308} \u{627}\u{325}\u{639}\u{325}\u{62A}\u{300}\u{628}\u{30A}\u{631}\u{327}\u{648}\u{300}\u{647}\u{308} (\u{643}\u{327}\u{648}\u{300}\u{64A}\u{303}\u{643}\u{327}\u{628}\u{30A}) \u{644}\u{303}\u{627}\u{325} \u{643}\u{327}\u{648}\u{300}\u{643}\u{327}\u{628}\u{30A}."),
        ("\u{915}\u{93E}\u{92F}\u{92A}\u{930}\u{91A}\u{94D}\u{92F}\u{93E} \u{92A}\u{91F}\u{94D}\u{91F}\u{94D}\u{92F}\u{93E}\u{924}\u{940}\u{932} \u{907}\u{924}\u{930} \u{938}\u{926}\u{938}\u{94D}\u{92F}\u{93E}\u{902}\u{92A}\u{94D}\u{930}\u{92E}\u{93E}\u{923}\u{947} \u{92A}\u{94D}\u{932}\u{942}\u{91F}\u{94B}", "\u{915}\u{93E}\u{92F}\u{308}\u{92A}\u{300}\u{930}\u{300}\u{91A}\u{94D}\u{92F}\u{93E} \u{92A}\u{300}\u{91F}\u{94D}\u{91F}\u{94D}\u{92F}\u{93E}\u{924}\u{940}\u{932}\u{303} \u{907}\u{327}\u{924}\u{300}\u{930}\u{300} \u{938}\u{303}\u{926}\u{303}\u{938}\u{94D}\u{92F}\u{93E}\u{902}\u{92A}\u{94D}\u{930}\u{92E}\u{93E}\u{923}\u{947} \u{92A}\u{94D}\u{932}\u{942}\u{91F}\u{94B}")
    ])
    func accentuated(string: String, expected: String) {
        #expect(string.debugAccentuated == expected)
    }

    @Test(arguments: [
        ("nothingbutcharstobetransformed", "\u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A}nothingbutcharstobetransformed\u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A}"),
        ("Fancy string!", "\u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A}Fancy \u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A} string!\u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A}"),
        ("Abcdefg 12345 !@#$% \u{E9}\u{E0}\u{E7}\u{FE} \u{1F363} end.", "\u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A}Abcdefg \u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A} 12345 \u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A} !@#$% \u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A} \u{E9}\u{E0}\u{E7}\u{FE} \u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A} \u{1F363} \u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A} end.\u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A}"),
        ("(\u{643}\u{648}\u{64A}\u{643}\u{628}) \u{644}\u{627} \u{643}\u{648}\u{643}\u{628}.", "\u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A}(\u{643}\u{648}\u{64A}\u{643}\u{628}) \u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A} \u{644}\u{627} \u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A} \u{643}\u{648}\u{643}\u{628}.\u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A}"),
        ("\u{915}\u{93E}\u{92F}\u{92A}\u{930}\u{91A}\u{94D}\u{92F}\u{93E} \u{92A}\u{91F}\u{94D}\u{91F}\u{94D}\u{92F}\u{93E}\u{924}\u{940}\u{932} \u{907}\u{924}\u{930} ", "\u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A}\u{915}\u{93E}\u{92F}\u{92A}\u{930}\u{91A}\u{94D}\u{92F}\u{93E} \u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A} \u{92A}\u{91F}\u{94D}\u{91F}\u{94D}\u{92F}\u{93E}\u{924}\u{940}\u{932} \u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A} \u{907}\u{924}\u{930} \u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A} \u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A}")
    ])
    func tall(string: String, expected: String) {
        #expect(string.debugTall == expected)
    }

    @Test(arguments: [
        ("Double me!", "Double me! Double me!"),
        ("%@ string", "@ string %@ string")
    ])
    func doubled(string: String, expected: String) {
        // Format strings undergo transformation and doubling
        #expect(string.debugDoubled == expected)
    }

    @Test(arguments: [
        ("", "\u{202E}\u{202C}"),
        ("String without embedded directionality formatting overrides.", "\u{202E}String without embedded directionality formatting overrides.\u{202C}"),
    ])
    func rightToLeft(string: String, expected: String) {
        #expect(string.debugRightToLeft == expected)
    }

    @Test(arguments: [
        ("", "[#  #]"),
        ("Yet another fancy string!", "[# Yet another fancy string! #]"),
    ])
    func surrounded(string: String, expected: String) {
        #expect(string.debugSurrounded == expected)
    }
}
