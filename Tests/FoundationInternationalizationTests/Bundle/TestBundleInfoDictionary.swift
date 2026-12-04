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

/// The bytes of a binary property list whose dictionary has a value that is used where a key is expected. Parsing only some key paths must not crash on it, and the Info dictionary of a bundle that has it is empty.
private let malformedBinaryPropertyList = hexData("62706c6973743030d70102030405060708090a262728295f101a434642756e646c6553686f727456657273696f6e537472696e675f1012434642756e646c654964656e7469666965725e4c616e677561676541737365747333434642756e646c654e616d655f101d434642756e646c65496e666f44696374696f6e61727956657273696f6e5f1019434642756e646c65446576656c6f706d656e74526567696f6e5f100f434642756e646c6556657273696f6e53312e305f1018636f6d2e6170706c652e6c616e6775616765617373657464a20b1bd70c0d0e0f1011121314151718191a5f1013436f756e7472794174747269627574654b65795f10164964656e7469666965724174747269627574654b65795f10184578636c7573696f6e50726f6475637454797065734b6579594173736574547970655f10134e6f74696669636174696f6e426173654b65795f10144c616e67756167654174747269627574654b657958446f776e6c6f6164"
    + "59436f756e74726965735f101544696374696f6e6172795061636b6167654e616d65a116574170706c6554565f1036636f6d2e6170706c652e4d6f62696c6541737365742e44696374696f6e61727953657276696365732e64696374696f6e6172794f53585f10374170706c654d6f62696c65417373657444696374696f6e6172795365727669636573446f776e6c6f61644e6f74696669636174696f6e5f584c616e677561676509d90c0d0e0f10111c121d131e1f202122231a255f1011466f6e7446616d696c794e616d654b65795f101f4964656e746966696572436f6e7461696e65724174747269627574654b65795f1012506f7374536372697074466f6e744e616d65a1165f101b636f6d2e6170706c652e4d6f62696c6541737365742e466f6e74365f10294170706c654d6f62696c654173736574466f6e74446f776e6c6f61644e6f74696669636174696f6e5f5f1013466f6e7444657369676e4c616e6775616765735e466f6e7446616d696c794e616d650959466f6e74496e666f345e6c616e677561676561737365746453362e3052656e5131000800170034004900580065008500a100b300b700d200d500e400fa0113012e0138014e0165016e017801900192019a01d3020d02160217022a023e026002750277029502c102d702e602e702f10300030403070000000000000201000000000000002a00000000000000000000000000000309")

private func hexData(_ hex: String) -> Data {
    Data(capacity: hex.utf8.count / 2) { span in
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            span.append(UInt8(hex[index..<next], radix: 16)!)
            index = next
        }
    }
}

/// Reads the Info.plist of the bundle at `url`, keeping only `keyPaths` if it is not nil.
private func infoPlist(at url: URL, keyPaths: Set<String>?) -> BundleInfoDictionaryStorage {
    let queryTable = BundleQueryTable(url: url, forceCompatibleApp: false, isMain: false, filteredKeyPaths: InfoDictionary.keyPaths(from: keyPaths))!
#if FOUNDATION_FRAMEWORK
    return queryTable.infoDictionary.contents.storage
#else
    return queryTable.infoDictionary.contents
#endif
}

@Suite("Bundle Info Dictionary Values")
private struct BundleInfoDictionaryValuesTests {
    /// Reads the localized Info.plist of a bundle, asking for `keyPaths` in the "en" localization.
    private func filteredLocalizedInfoPlist(at path: String, keyPaths: Set<String>) throws -> [String : Any] {
        let bundle = try #require(Bundle(path: path))
        return bundle.inner.filteredLocalizedInfoPropertyList(withKeyPaths: InfoDictionary.keyPaths(from: keyPaths) ?? [], localizationName: "en", mapped: false)
    }

    @Test
    func localizedAndNonLocalizedKeys() throws {
        try BundleBuilder {
            InfoPlist {
                "CFBundleDevelopmentRegion" => "en"
                "TestNonLocalizedInfoPlistKey" => "non-localized value"
            }
            Resources {
                LProj("en") {
                    PlainTextFile("InfoPlist.strings", contents: """
"TestLocalizedInfoPlistKey" = "localized value";
""")
                }
            }
        }.test { bundle in
            #expect(bundle.object(forInfoDictionaryKey: "TestNonLocalizedInfoPlistKey") as? String == "non-localized value")
            #expect(bundle.object(forInfoDictionaryKey: "TestLocalizedInfoPlistKey") as? String == "localized value")
            #expect(bundle.object(forInfoDictionaryKey: "TestMissingInfoPlistKey") == nil)
        }
    }

    @Test
    func loctable() throws {
        try BundleBuilder {
            InfoPlist {
                "CFBundleDisplayName" => "unlocalized"
            }
            Resources {
                LProj("en") { }
                LocTable("InfoPlist") {
                    "en" => [ "CFBundleDisplayName" : "localized_en" ]
                }
            }
        }.test { bundle in
            #expect(bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String == "localized_en")
        }
    }

    @Test(.swiftBundleImplementation)
    func loctable_filteredLocalizedInfoPlist() throws {
        try BundleBuilder {
            InfoPlist {
                "CFBundleDisplayName" => "unlocalized"
            }
            Resources {
                LProj("en") { }
                LocTable("InfoPlist") {
                    "en" => [ "CFBundleDisplayName" : "localized_en" ]
                }
            }
        }.testPath { path in
            let result = try filteredLocalizedInfoPlist(at: path, keyPaths: ["CFBundleDisplayName"])
            #expect(result as? [String : String] == ["CFBundleDisplayName" : "localized_en"])
        }
    }

    @Test
    func loctable_nestedValues() throws {
        // A loctable can have values that are not strings. They are kept as they are.
        try BundleBuilder {
            InfoPlist {
                "CFBundleDisplayName" => "unlocalized"
            }
            Resources {
                LProj("en") { }
                LocTable("InfoPlist") {
                    "en" => [
                        "CFBundleDisplayName" : "localized_en",
                        "NestedKeys" : [ "A" : "B" ],
                    ]
                }
            }
        }.test { bundle in
            #expect(bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String == "localized_en")
            #expect(bundle.object(forInfoDictionaryKey: "NestedKeys") as? [String : String] == ["A" : "B"])
        }
    }

    @Test(.swiftBundleImplementation)
    func loctable_nestedValues_filteredLocalizedInfoPlist() throws {
        try BundleBuilder {
            InfoPlist {
                "CFBundleDisplayName" => "unlocalized"
            }
            Resources {
                LProj("en") { }
                LocTable("InfoPlist") {
                    "en" => [
                        "CFBundleDisplayName" : "localized_en",
                        "NestedKeys" : [ "A" : "B" ],
                    ]
                }
            }
        }.testPath { path in
            let result = try filteredLocalizedInfoPlist(at: path, keyPaths: ["CFBundleDisplayName", "NestedKeys"])
            #expect(Set(result.keys) == ["CFBundleDisplayName", "NestedKeys"])
            #expect(result["CFBundleDisplayName"] as? String == "localized_en")
            #expect(result["NestedKeys"] as? [String : String] == ["A" : "B"])
        }
    }

    @Test
    func loctable_stringsDictOnly() throws {
        // A table with only stringsdict content does not give plain Info.plist values. The test shows that reading it does not crash.
        try BundleBuilder {
            Resources {
                LocTable("InfoPlist") {
                    "en" => [ "test_key" : [ "NSStringLocalizedFormatKey" : "test_value.en" ] ]
                }
            }
        }.testPath { path in
            let bundle = try #require(Bundle(path: path))
            _ = bundle.object(forInfoDictionaryKey: "test_key")
        }
    }

    @Test
    func specializedKeys() throws {
        // The "#OV" suffix is always active and replaces the key with the same base name
        let info: [String : Any] = ["CFBundleDisplayName" : "A", "CFBundleDisplayName#OV" : "B", "#tooShortKey" : "C"]
        let strings: [String : Any] = ["CFBundleDisplayName" : "L", "CFBundleDisplayName#OV" : "M"]
        try BundleBuilder {
            InfoPlist(style: .flat, contents: info)
            Resources(style: .flat) {
                DataFile("InfoPlist.strings", propertyList: strings)
            }
        }.testURL { url in
            // The Info.plist
            let unfiltered = infoPlist(at: url, keyPaths: nil)
            #expect(unfiltered["CFBundleDisplayName"] as? String == "B")
            #expect(unfiltered["#tooShortKey"] as? String == "C")

            let filtered = infoPlist(at: url, keyPaths: ["CFBundleDisplayName"])
            #expect(filtered["CFBundleDisplayName"] as? String == "B")

            // The localized Info.plist
            let bundle = try #require(Bundle(url: url))
            #expect(bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String == "M")
        }
    }

    @Test(.swiftBundleImplementation)
    func specializedKeys_filteredLocalizedInfoPlist() throws {
        let info: [String : Any] = ["CFBundleDisplayName" : "A", "CFBundleDisplayName#OV" : "B"]
        let strings: [String : Any] = ["CFBundleDisplayName" : "L", "CFBundleDisplayName#OV" : "M"]
        try BundleBuilder {
            InfoPlist(style: .flat, contents: info)
            Resources(style: .flat) {
                DataFile("InfoPlist.strings", propertyList: strings)
            }
        }.testPath { path in
            let result = try filteredLocalizedInfoPlist(at: path, keyPaths: ["CFBundleDisplayName"])
            #expect(result["CFBundleDisplayName"] as? String == "M")
        }
    }

    @Test
    func filteredInfoPlist_readsOnlyRequestedKeys() throws {
        try BundleBuilder {
            InfoPlist {
                "CFBundleIdentifier" => "com.example.filtered-info"
                "Kept" => "kept value"
                "Dropped" => "dropped value"
            }
        }.testURL { url in
            let info = infoPlist(at: url, keyPaths: ["Kept"])
            #expect(info["Kept"] as? String == "kept value")
            #expect(info["Dropped"] == nil)
        }
    }
}

@Suite("Bundle Info Dictionary Invalid Info.plist")
private struct BundleInfoDictionaryInvalidTests {
    @Test
    func malformedPropertyList() throws {
        try BundleBuilder {
            Resources(style: .directory("Contents")) { }
        }.testURL { url in
            try malformedBinaryPropertyList.write(to: url.appending(path: "Contents/Info.plist", directoryHint: .notDirectory))

            let filtered = infoPlist(at: url, keyPaths: ["FontFamilyName"])
            #expect(filtered["FontFamilyName"] == nil)

            let bundle = try #require(Bundle(url: url))
            #expect(bundle.object(forInfoDictionaryKey: "CFBundleName") == nil)
            #expect(bundle.bundleIdentifier == nil)
        }
    }

    @Test
    func notAPropertyList() throws {
        try BundleBuilder {
            Resources(style: .directory("Contents")) { }
        }.testURL { url in
            try Data("not a property list".utf8).write(to: url.appending(path: "Contents/Info.plist", directoryHint: .notDirectory))

            #expect(infoPlist(at: url, keyPaths: ["Key"])["Key"] == nil)
            #expect(infoPlist(at: url, keyPaths: nil)["Key"] == nil)

            let bundle = try #require(Bundle(url: url))
            #expect(bundle.object(forInfoDictionaryKey: "Key") == nil)
        }
    }

    @Test
    func infoPlistIsADirectory() throws {
        // Reading a directory as the Info.plist must not hang or crash. The bundle has no Info dictionary.
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        let bundleURL = root.appending(path: "foo.bundle", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: bundleURL.appending(path: "Contents/MacOS", directoryHint: .isDirectory), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: bundleURL.appending(path: "Contents/Info.plist", directoryHint: .isDirectory), withIntermediateDirectories: true)

        let bundle = try #require(Bundle(url: bundleURL))
        #expect(bundle.object(forInfoDictionaryKey: "CFBundleIdentifier") == nil)
        #expect(bundle.bundleIdentifier == nil)
    }
}

@Suite("Bundle Swift version number")
private struct BundleSwiftVersionNumberTests {
    /// The packed form is `major1 << 28 | major2 << 24 | minor1 << 20 | minor2 << 16 | stage << 8 | build`, with the stages `d` = 0x20, `a` = 0x40, `b` = 0x60 and `f` = 0x80, which is the default.
    @Test(arguments: [
        // Versions with a different number of parts
        ("0", 0x0000_8000 as UInt32),
        ("1", 0x0100_8000),
        ("1.2", 0x0120_8000),
        ("1.2.3", 0x0123_8000),
        ("99", 0x9900_8000),
        ("10.0b5", 0x1000_6005),
        ("12.3.4", 0x1234_8000),
        (".5", 0x0050_8000),
        (".", 0x0000_8000),
        // A trailing dot is accepted
        ("1.", 0x0100_8000),
        ("1.2.", 0x0120_8000),
        // Stages and builds
        ("1.0b2", 0x0100_6002),
        ("1.0d1", 0x0100_2001),
        ("1.0a10", 0x0100_400A),
        ("1.2.3f4", 0x0123_8004),
        ("1.2.3d", 0x0123_2000),
        ("1.0b", 0x0100_6000),
        ("1.0f000", 0x0100_8000),
        ("1.0f255", 0x0100_80FF),
        ("1.2.3b255", 0x0123_60FF),
        ("12.3.4b123", 0x1234_607B),
        // A stage letter can come first
        ("d", 0x0000_2000),
        ("a", 0x0000_4000),
        ("b1", 0x0000_6001),
        ("f", 0x0000_8000),
        // Not valid
        ("", 0),
        ("x", 0),
        ("-1", 0),
        (" 1", 0),
        ("1 ", 0),
        ("..", 0),
        ("1..2", 0),
        ("1.0x", 0),
        ("1.0bb", 0),
        ("1.2.3.4", 0),
        ("123", 0),
        ("1234567890", 0),
        // The build number has to be 255 or less, and have three digits at most
        ("1.0f256", 0),
        ("1.0f1000", 0),
        ("1.2.3b4567", 0),
        // Longer than ten characters
        ("12.3.4b1234", 0),
        ("12345678901", 0),
        // A character that is not ASCII makes the version not valid, including a digit of another script
        ("\u{E9}", 0),
        ("1.0\u{E9}", 0),
        ("1.\u{FF11}", 0),
        ("1.0b\u{1F600}", 0),
        ("\u{E9}\u{E9}\u{E9}\u{E9}\u{E9}\u{E9}", 0),
    ])
    func versionNumber(string: String, expected: UInt32) {
        #expect(InfoDictionary.versionNumber(from: string) == expected)
    }

    @Test func processInfoDictionary_numericVersionTypes() {
        func process(_ input: [String : any Sendable]) -> [String : any Sendable] {
            InfoDictionary.processInfoDictionary(input, treatAsCompatibleApp: false)
        }

        // A string is converted
        #expect(process(["CFBundleNumericVersion": "1.2"])["CFBundleNumericVersion"] as? UInt32 == 0x0120_8000)
        #expect(process(["CFBundleVersion": "1.2"])["CFBundleNumericVersion"] as? UInt32 == 0x0120_8000)
        // A number is kept
        #expect(process(["CFBundleNumericVersion": 5 as Int])["CFBundleNumericVersion"] as? Int == 5)
        // A Boolean is not a number, so the key is removed
        #expect(process(["CFBundleNumericVersion": true])["CFBundleNumericVersion"] == nil)
        #expect(process(["CFBundleNumericVersion": false])["CFBundleNumericVersion"] == nil)
        // Other types are removed as well
        #expect(process(["CFBundleNumericVersion": [1, 2] as [Int]])["CFBundleNumericVersion"] == nil)
    }
}
