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

/// An Info.plist with generic values and values for each platform and product, to test which one is chosen.
nonisolated(unsafe) let keyOverridesInfoPlist: [String : Any] = [
    "key1" : "value1-generic",
    "key1-macos" : "value1-macos",
    "key1-macos~" : "value1-macos-platform",
    "key1-iphoneos" : "value1-iphoneos",
    "key1-iphoneos~ipad" : "value1-iphoneos~ipad",
    "key1-iphoneos~ipod" : "value1-iphoneos~ipod",
    "key1-iphoneos~iphone" : "value1-iphoneos~iphone",
    "key1-watchos" : "value1-watchos",
    "key1-watchos~applewatch" : "value1-watchos-applewatch",
    "key1-tvos" : "value1-tvos",
    "key1-tvos~appletv" : "value1-tvos-appletv",
    "key1-visionos~applevision" : "value1-visionos-applevision",
    "key1-visionos" : "value1-visionos",
    "key3~ipod" : "value3-ipod",
    "key3~iphone" : "value3-iphone",
    "key3~ipad" : "value3-ipad",
    "key3" : "value3-generic",
    "key2" : ["value2-generic-0", "value2-generic-1", "value2-generic-2"],
    "key2-iphoneos" : ["value2-iphoneos-0", "value2-iphoneos-1", "value2-iphoneos-2"],
    "key2-macos" : ["value2-macos-0", "value2-macos-1", "value2-macos-2"],
    "key4" : "foo",
    "key2-tvos" : ["value2-tvos-0", "value2-tvos-1", "value2-tvos-2"],
    "key2-watchos" : ["value2-watchos-0", "value2-watchos-1", "value2-watchos-2"],
    "key2-visionos" : ["value2-visionos-0", "value2-visionos-1", "value2-visionos-2"],
    "override1" : "override1-generic",
    "override1~ipad" : "override1~ipad",
    "override2-macos~ipad" : "override2-macos~ipad",
    "override2~ipad" : "override2~ipad",
    "override2-visionos~ipad" : "override2-visionos~ipad",
    "override3" : "override3-generic",
    "override3-iphoneos" : "override3-iphoneos",
    "override2" : "override2-generic",
]

/// The values that `key1`, `key2` and `key3` of `keyOverridesInfoPlist` get on this platform.
var expectedKeyOverrides: (key1: String, key2: [String], key3: String) {
    func array(_ prefix: String) -> [String] {
        (0..<3).map { "\(prefix)-\($0)" }
    }
#if targetEnvironment(exclaveKit) || !canImport(Darwin)
    // These platforms use no platform or product suffixes
    return ("value1-generic", array("value2-generic"), "value3-generic")
#elseif os(macOS)
    return ("value1-macos-platform", array("value2-macos"), "value3-generic")
#elseif os(watchOS)
    return ("value1-watchos-applewatch", array("value2-watchos"), "value3-generic")
#elseif os(tvOS)
    return ("value1-tvos-appletv", array("value2-tvos"), "value3-generic")
#elseif os(visionOS)
    // The product-only variants of key3 need a platform too, so key3 stays generic
    return ("value1-visionos-applevision", array("value2-visionos"), "value3-generic")
#elseif os(iOS)
    let product = ProductAndPlatform.productName
    if ["ipad", "ipod", "iphone"].contains(product) {
        return ("value1-iphoneos~\(product)", array("value2-iphoneos"), "value3-\(product)")
    }
#if targetEnvironment(macCatalyst)
    return ("value1-macos-platform", array("value2-macos"), "value3-generic")
#else
    return ("value1-iphoneos", array("value2-iphoneos"), "value3-generic")
#endif
#else
    return ("value1-generic", array("value2-generic"), "value3-generic")
#endif
}

/// The values that `override1`, `override2` and `override3` of `keyOverridesInfoPlist` get when the bundle is treated as an iPad app that runs on this platform.
var expectedCompatibleAppOverrides: (override1: String, override2: String, override3: String) {
#if targetEnvironment(exclaveKit) || !canImport(Darwin)
    return ("override1-generic", "override2-generic", "override3-generic")
#elseif os(macOS)
    // The ~ipad key replaces the generic one. The key with a platform and a product is the most specific, so it replaces the key with only a product.
    return ("override1~ipad", "override2-macos~ipad", "override3-iphoneos")
#elseif os(visionOS)
    return ("override1~ipad", "override2-visionos~ipad", "override3-iphoneos")
#elseif os(iOS)
    if ProductAndPlatform.productName == "ipad" {
        return ("override1~ipad", "override2~ipad", "override3-iphoneos")
    }
    return ("override1-generic", "override2-generic", "override3-iphoneos")
#else
    return ("override1-generic", "override2-generic", "override3-generic")
#endif
}

/// The entries of an `InfoPlist.strings` file or a localization of an `InfoPlist.loctable`, with values that start with `localization`.
func localizedKeyOverrides(_ localization: String) -> [String : String] {
    let suffixes: [(key: String, value: String)] = [
        ("key1", "value1-generic"),
        ("key1-macos", "value1-macos"),
        ("key1-macos~", "value1-macos-platform"),
        ("key1-watchos~applewatch", "value1-watchos-applewatch"),
        ("key1-tvos", "value1-tvos"),
        ("key1-tvos~appletv", "value1-tvos-appletv"),
        ("key1-iphoneos", "value1-iphoneos"),
        ("key1-iphoneos~ipad", "value1-iphoneos~ipad"),
        ("key1-iphoneos~ipod", "value1-iphoneos~ipod"),
        ("key1-iphoneos~iphone", "value1-iphoneos~iphone"),
        ("key1-visionos", "value1-visionos"),
        ("key1-visionos~applevision", "value1-visionos-applevision"),
        ("key2", "value2-generic"),
        ("key2-watchos", "value2-watchos"),
        ("key2-tvos", "value2-tvos"),
        ("key2-visionos", "value2-visionos"),
        ("key3~ipod", "value3-ipod"),
        ("key3~iphone", "value3-iphone"),
        ("key3~ipad", "value3-ipad"),
        ("key3~applevision", "value3-applevision"),
        ("key3", "value3-generic"),
    ]
    return Dictionary(uniqueKeysWithValues: suffixes.map { ($0.key, "\(localization)-\($0.value)") })
}

/// The values that `key1`, `key2` and `key3` of `localizedKeyOverrides` get on this platform, without the localization at the start.
var expectedLocalizedKeyOverrides: (key1: String, key2: String, key3: String) {
#if targetEnvironment(exclaveKit) || !canImport(Darwin)
    return ("value1-generic", "value2-generic", "value3-generic")
#elseif os(macOS)
    return ("value1-macos-platform", "value2-generic", "value3-generic")
#elseif os(watchOS)
    return ("value1-watchos-applewatch", "value2-watchos", "value3-generic")
#elseif os(tvOS)
    return ("value1-tvos-appletv", "value2-tvos", "value3-generic")
#elseif os(visionOS)
    return ("value1-visionos-applevision", "value2-visionos", "value3-applevision")
#elseif os(iOS)
    let product = ProductAndPlatform.productName
    if ["ipad", "ipod", "iphone"].contains(product) {
        return ("value1-iphoneos~\(product)", "value2-generic", "value3-\(product)")
    }
#if targetEnvironment(macCatalyst)
    return ("value1-macos-platform", "value2-generic", "value3-generic")
#else
    return ("value1-iphoneos", "value2-generic", "value3-generic")
#endif
#else
    return ("value1-generic", "value2-generic", "value3-generic")
#endif
}

/// Reads the Info.plist of the bundle at `url` the way a client does that asks for only some key paths.
private func filteredInfoPlist(at url: URL, keyPaths: Set<String>, forceCompatibleApp: Bool = false) -> BundleInfoDictionaryStorage {
    let queryTable = BundleQueryTable(url: url, forceCompatibleApp: forceCompatibleApp, isMain: false, filteredKeyPaths: InfoDictionary.keyPaths(from: keyPaths))!
#if FOUNDATION_FRAMEWORK
    return queryTable.infoDictionary.contents.storage
#else
    return queryTable.infoDictionary.contents
#endif
}

@Suite("Bundle Swift Key Overrides")
private struct BundleSwiftKeyOverridesTests {
    @Test(.swiftBundleImplementation)
    func keyOverrides() throws {
        try BundleBuilder {
            InfoPlist(contents: keyOverridesInfoPlist)
        }.test(unique: true) { bundle in
            let expected = expectedKeyOverrides
            #expect(bundle.object(forInfoDictionaryKey: "key1") as? String == expected.key1)
            #expect(bundle.object(forInfoDictionaryKey: "key2") as? [String] == expected.key2)
            #expect(bundle.object(forInfoDictionaryKey: "key3") as? String == expected.key3)
            // A key without variants is not changed
            #expect(bundle.object(forInfoDictionaryKey: "key4") as? String == "foo")
        }
    }

    @Test
    func filteredInfoPlist_picksValuesForPlatform() throws {
        try BundleBuilder {
            InfoPlist(contents: keyOverridesInfoPlist)
        }.testURL { url in
            let info = filteredInfoPlist(at: url, keyPaths: ["key1", "key2:1", "key3"])
            let expected = expectedKeyOverrides

            #expect(info["key1"] as? String == expected.key1)
            // The index in the key path keeps only that element of the array
            #expect(info["key2"] as? [String] == [expected.key2[1]])
            #expect(info["key3"] as? String == expected.key3)
            // A key that was not asked for is not read
            #expect(info["key4"] == nil)
        }
    }

    @Test
    func filteredInfoPlist_asIfCompatibleApp() throws {
        try BundleBuilder {
            InfoPlist(contents: keyOverridesInfoPlist)
        }.testURL { url in
            // These keys have values for iPad apps
            let info = filteredInfoPlist(at: url, keyPaths: ["override1", "override1~ipad", "override2", "override3"], forceCompatibleApp: true)
            let expected = expectedCompatibleAppOverrides

            #expect(info["override1"] as? String == expected.override1)
            #expect(info["override2"] as? String == expected.override2)
            #expect(info["override3"] as? String == expected.override3)
        }
    }
}

@Suite("Bundle Swift filtered localized Info.plist", .swiftBundleImplementation)
private struct BundleSwiftFilteredLocalizedInfoPlistTests {
    /// Reads the localized Info.plist of a bundle, asking for `keyPaths` in the `localization` localization.
    private func filteredLocalizedInfoPlist(_ builder: BundleBuilder, keyPaths: Set<String>, localization: String = "en") throws -> [String : Any] {
        var result: [String : Any] = [:]
        try builder.testPath { path in
            let bundle = try #require(Bundle(path: path))
            result = bundle.inner.filteredLocalizedInfoPropertyList(withKeyPaths: InfoDictionary.keyPaths(from: keyPaths) ?? [], localizationName: localization, mapped: false)
        }
        return result
    }

    private var loctableBundle: BundleBuilder {
        let platform = ProductAndPlatform.platformName
        return BundleBuilder {
            InfoPlist {
                "CFBundleIdentifier" => "com.example.filtered-localized"
                "CFBundleName" => "Unlocalized"
            }
            Resources {
                LocTable("InfoPlist") {
                    "en" => [
                        "key1" : "key1-generic",
                        "key1-\(platform)" : "key1-platform",
                        "key2" : "key2-generic",
                        "key3" : "key3-generic",
                        "NestedKeys" : [ "A" : "B", "C" : "D" ],
                    ]
                }
            }
        }
    }

    @Test
    func loctable_singleKey() throws {
        let platform = ProductAndPlatform.platformName
        let result = try filteredLocalizedInfoPlist(loctableBundle, keyPaths: ["key1"])
#if canImport(Darwin)
        // The entry that supplied the value of the key is kept with it
        #expect(Set(result.keys) == ["key1", "key1-\(platform)"])
        #expect(result["key1"] as? String == "key1-platform")
#else
        // Only Apple platforms have platform suffixes on keys
        #expect(Set(result.keys) == ["key1"])
        #expect(result["key1"] as? String == "key1-generic")
        _ = platform
#endif
    }

    @Test
    func loctable_severalKeys() throws {
        let result = try filteredLocalizedInfoPlist(loctableBundle, keyPaths: ["key2", "key3"])
        #expect(result as? [String : String] == ["key2" : "key2-generic", "key3" : "key3-generic"])
    }

    @Test
    func loctable_missingKeys() throws {
        #expect(try filteredLocalizedInfoPlist(loctableBundle, keyPaths: ["nope", "nor this"]).isEmpty)
        // A key that is only in the Info.plist is not in the localized one
        #expect(try filteredLocalizedInfoPlist(loctableBundle, keyPaths: ["CFBundleName"]).isEmpty)

        let result = try filteredLocalizedInfoPlist(loctableBundle, keyPaths: ["key2", "nope"])
        #expect(result as? [String : String] == ["key2" : "key2-generic"])
    }

    @Test
    func loctable_nestedValue() throws {
        let whole = try filteredLocalizedInfoPlist(loctableBundle, keyPaths: ["NestedKeys"])
        #expect(whole["NestedKeys"] as? [String : String] == ["A" : "B", "C" : "D"])

        let part = try filteredLocalizedInfoPlist(loctableBundle, keyPaths: ["NestedKeys:A"])
        #expect(Set(part.keys) == ["NestedKeys"])
        #expect(part["NestedKeys"] as? [String : String] == ["A" : "B"])
    }

    @Test
    func stringsFile_isNotFiltered() throws {
        // The whole .strings file is returned whatever key paths are asked for. If .strings files are filtered in the future, change the expectations here.
        let bundle = BundleBuilder {
            InfoPlist {
                "CFBundleIdentifier" => "com.example.filtered-localized-strings"
            }
            Resources {
                LProj("en") {
                    PlainTextFile("InfoPlist.strings", contents: """
"key1" = "key1-generic";
"key2" = "key2-generic";
"key3" = "key3-generic";
""")
                }
            }
        }
        let expected = ["key1" : "key1-generic", "key2" : "key2-generic", "key3" : "key3-generic"]
        #expect(try filteredLocalizedInfoPlist(bundle, keyPaths: ["key1"]) as? [String : String] == expected)
        #expect(try filteredLocalizedInfoPlist(bundle, keyPaths: ["nope"]) as? [String : String] == expected)
    }

    private func stringsFileText(_ localization: String) -> String {
        localizedKeyOverrides(localization).map { "\"\($0.key)\" = \"\($0.value)\";" }.sorted().joined(separator: "\n")
    }

    private func expectLocalizedKeyOverrides(_ result: [String : Any], localization: String) {
        let expected = expectedLocalizedKeyOverrides
        #expect(result["key1"] as? String == "\(localization)-\(expected.key1)")
        #expect(result["key2"] as? String == "\(localization)-\(expected.key2)")
        #expect(result["key3"] as? String == "\(localization)-\(expected.key3)")
    }

    @Test(arguments: ["es", "fr"])
    func keyOverrides_stringsFiles(localization: String) throws {
        let bundle = BundleBuilder {
            InfoPlist(contents: keyOverridesInfoPlist)
            Resources {
                LProj("es") {
                    PlainTextFile("InfoPlist.strings", contents: stringsFileText("es"))
                }
                LProj("fr") {
                    PlainTextFile("InfoPlist.strings", contents: stringsFileText("fr"))
                }
            }
        }
        let result = try filteredLocalizedInfoPlist(bundle, keyPaths: ["key1", "key2", "key3"], localization: localization)
        expectLocalizedKeyOverrides(result, localization: localization)
    }

    @Test(arguments: ["es", "fr"])
    func keyOverrides_loctable(localization: String) throws {
        let bundle = BundleBuilder {
            InfoPlist(contents: keyOverridesInfoPlist)
            Resources {
                LProj("es") { }
                LProj("fr") { }
                LocTable("InfoPlist") {
                    "es" => localizedKeyOverrides("es")
                    "fr" => localizedKeyOverrides("fr")
                }
            }
        }
        let result = try filteredLocalizedInfoPlist(bundle, keyPaths: ["key1", "key2", "key3"], localization: localization)
        expectLocalizedKeyOverrides(result, localization: localization)
    }

    @Test
    func emptyBundle() throws {
        try BundleBuilder { }.test(folderName: "foo spaces.bundle") { bundle in
            for localization in ["es", "fr"] {
                let result = bundle.inner.filteredLocalizedInfoPropertyList(withKeyPaths: InfoDictionary.keyPaths(from: ["key1", "key3"]) ?? [], localizationName: localization, mapped: false)
                #expect(result.isEmpty)
            }
        }
    }
}
