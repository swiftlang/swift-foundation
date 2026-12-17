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
    "com.example.bundleapi.\(name).\(UUID().uuidString)"
}

@Suite("Bundle Initializers")
private struct BundleInitializerTests {
    @Test func initWithPathAndURL() throws {
        try BundleBuilder {
            InfoPlist {
                "CFBundleIdentifier" => makeIdentifier("init")
            }
        }.testPath { path in
            let byPath = try #require(Bundle(path: path))
            let byURL = try #require(Bundle(url: URL(filePath: path, directoryHint: .isDirectory)))
            #expect(byPath == byURL)
            #expect(byPath.hashValue == byURL.hashValue)
            #expect(byPath.bundlePath == byURL.bundlePath)
        }
    }

    @Test func initFailsWithoutABundle() throws {
        let missing = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        #expect(Bundle(path: missing.fileSystemPath()) == nil)
        #expect(Bundle(url: missing) == nil)
    }

    @Test func initWithIdentifier() throws {
        let identifier = makeIdentifier("identifier")
        try BundleBuilder {
            InfoPlist {
                "CFBundleIdentifier" => identifier
            }
        }.testPath { path in
            // Only bundles that have been created are found by their identifier
            let bundle = try #require(Bundle(path: path))
            #expect(bundle.bundleIdentifier == identifier)
            let byIdentifier = try #require(Bundle(identifier: identifier))
            #expect(byIdentifier == bundle)
        }
        #expect(Bundle(identifier: makeIdentifier("unknown")) == nil)
    }

    @Test func bundlesAreNotEqualAcrossPaths() throws {
        try BundleBuilder {
            InfoPlist {
                "CFBundleIdentifier" => makeIdentifier("one")
            }
        }.testPath { first in
            try BundleBuilder {
                InfoPlist {
                    "CFBundleIdentifier" => makeIdentifier("two")
                }
            }.testPath { second in
                let one = try #require(Bundle(path: first))
                let two = try #require(Bundle(path: second))
                #expect(one != two)
            }
        }
    }
}

@Suite("Bundle Info Dictionary API")
private struct BundleInfoDictionaryAPITests {
    @Test func infoDictionary() throws {
        try BundleBuilder {
            InfoPlist {
                "CFBundleIdentifier" => makeIdentifier("info")
                "CFBundleName" => "Name"
                "CFBundleShortVersionString" => "1.2"
            }
        }.test { bundle in
            let info = try #require(bundle.infoDictionary)
            #expect(info["CFBundleName"] as? String == "Name")
            #expect(info["CFBundleShortVersionString"] as? String == "1.2")
            #expect(bundle.object(forInfoDictionaryKey: "CFBundleName") as? String == "Name")
            #expect(bundle.object(forInfoDictionaryKey: "NoSuchKey") == nil)
        }
    }

#if FOUNDATION_FRAMEWORK
    /// A number or a Boolean in the Info.plist is an `NSNumber`, which casts to any of the number types that can hold its value.
    @Test func infoDictionaryNumbers() throws {
        try BundleBuilder {
            InfoPlist {
                "CFBundleIdentifier" => makeIdentifier("infonumbers")
                "IntegerOne" => 1
                "IntegerZero" => 0
                "IntegerLarge" => 123456
                "BoolTrue" => true
                "BoolFalse" => false
                "Real" => 2.5
            }
        }.test { bundle in
            let info = try #require(bundle.infoDictionary)
            #expect(info["IntegerOne"] as? Int == 1)
            #expect(info["IntegerZero"] as? Int == 0)
            #expect(info["IntegerLarge"] as? Int == 123456)
            #expect(info["BoolTrue"] as? Bool == true)
            #expect(info["BoolFalse"] as? Bool == false)
            #expect(info["Real"] as? Double == 2.5)
            #expect(info["IntegerOne"] as? Bool == true)
            #expect(info["IntegerOne"] as? Double == 1)
            #expect(info["IntegerZero"] as? Bool == false)
            #expect(info["IntegerZero"] as? Double == 0)
            #expect(info["IntegerLarge"] as? Double == 123456)
            #expect(info["IntegerLarge"] as? UInt32 == 123456)
            #expect(info["BoolTrue"] as? Int == 1)
            #expect(info["BoolFalse"] as? Int == 0)
            #expect(info["BoolTrue"] as? Double == 1)
            #expect(info["Real"] as? Int == nil)
            for key in ["IntegerOne", "IntegerZero", "IntegerLarge", "BoolTrue", "BoolFalse", "Real"] {
                let value = try #require(info[key])
                #expect(type(of: value) is NSNumber.Type, "\(key) is \(type(of: value))")
            }
        }
    }
#endif // FOUNDATION_FRAMEWORK

    @Test func localizedInfoDictionary() throws {
        try BundleBuilder {
            InfoPlist {
                "CFBundleIdentifier" => makeIdentifier("localized")
                "CFBundleDevelopmentRegion" => "en"
                "CFBundleName" => "Name"
                "CFBundleDisplayName" => "Display"
            }
            Resources {
                LProj("en") {
                    StringsTable("InfoPlist") {
                        "CFBundleName" => "Localized Name"
                    }
                }
            }
        }.test { bundle in
            let localized = try #require(bundle.localizedInfoDictionary)
            #expect(localized["CFBundleName"] as? String == "Localized Name")
            // A localized value wins over the one in the Info.plist, and other keys come from the Info.plist
            #expect(bundle.object(forInfoDictionaryKey: "CFBundleName") as? String == "Localized Name")
            #expect(bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String == "Display")
        }
    }

    /// A localization that has an `InfoPlist.strings` with no entries (here only a newline) gives an empty localized info dictionary, not none.
    @Test func localizedInfoDictionaryOfEmptyStringsFile() throws {
        try BundleBuilder {
            InfoPlist {
                "CFBundleName" => "Name"
                "CFBundleDevelopmentRegion" => "zz"
            }
            Resources {
                LProj("zz") {
                    PlainTextFile("InfoPlist.strings", contents: "\n")
                }
            }
        }.test { bundle in
            let localized = try #require(bundle.localizedInfoDictionary)
            #expect(localized.isEmpty)
            #expect(bundle.object(forInfoDictionaryKey: "CFBundleName") as? String == "Name")
        }
    }

    @Test func localizedInfoDictionaryOfEmptyStringsFileInResourcesDirectory() throws {
        try BundleBuilder {
            InfoPlist {
                "CFBundleName" => "Name"
                "CFBundleDevelopmentRegion" => "zz"
            }
            Resources {
                PlainTextFile("InfoPlist.strings", contents: "\n")
            }
        }.test { bundle in
            let localized = try #require(bundle.localizedInfoDictionary)
            #expect(localized.isEmpty)
        }
    }

    /// A file of zero bytes is not a property list, so it gives no localized info dictionary.
    @Test func noLocalizedInfoDictionaryForZeroByteStringsFile() throws {
        try BundleBuilder {
            InfoPlist {
                "CFBundleName" => "Name"
                "CFBundleDevelopmentRegion" => "zz"
            }
            Resources {
                LProj("zz") {
                    PlainTextFile("InfoPlist.strings", contents: "")
                }
            }
        }.test { bundle in
            #expect(bundle.localizedInfoDictionary == nil)
        }
    }

    /// Without an `InfoPlist` table there is no localized info dictionary.
    @Test func noLocalizedInfoDictionaryWithoutInfoPlistTable() throws {
        try BundleBuilder {
            InfoPlist {
                "CFBundleName" => "Name"
                "CFBundleDevelopmentRegion" => "zz"
            }
            Resources {
                LProj("zz") {
                    PlainTextFile("Other.strings", contents: "\"k\" = \"v\";\n")
                }
            }
        }.test { bundle in
            #expect(bundle.localizedInfoDictionary == nil)
        }
    }

    @Test func bundleWithoutInfoPlist() throws {
        try BundleBuilder {
            Resources {
                PlainTextFile("a.txt")
            }
        }.test { bundle in
            #expect(bundle.bundleIdentifier == nil)
            #expect(bundle.object(forInfoDictionaryKey: "CFBundleName") == nil)
            #expect(bundle.infoDictionary?.isEmpty ?? true)
        }
    }
}

@Suite("Bundle Directories")
private struct BundleDirectoryTests {
    private var directoriesBundle: BundleBuilder {
        BundleBuilder {
            InfoPlist {
                "CFBundleIdentifier" => makeIdentifier("directories")
            }
            Resources {
                PlainTextFile("a.txt")
            }
        }
    }

    @Test func urlsOfTheContentsLayout() throws {
        try directoriesBundle.test { bundle in
            #expect(bundle.bundleURL.hasDirectoryPath)
            let resources = try #require(bundle.resourceURL)
            #expect(resources.path(percentEncoded: false).hasSuffix("/Contents/Resources/"))
            let value1 = try #require(bundle.privateFrameworksURL).path(percentEncoded: false)
            #expect(value1.hasSuffix("/Contents/Frameworks/"))
            let value2 = try #require(bundle.sharedFrameworksURL).path(percentEncoded: false)
            #expect(value2.hasSuffix("/Contents/SharedFrameworks/"))
            let value3 = try #require(bundle.sharedSupportURL).path(percentEncoded: false)
            #expect(value3.hasSuffix("/Contents/SharedSupport/"))
            let value4 = try #require(bundle.builtInPlugInsURL).path(percentEncoded: false)
            #expect(value4.hasSuffix("/Contents/PlugIns/"))
        }
    }

    @Test func pathsOfTheContentsLayoutHaveNoTrailingSlash() throws {
        try directoriesBundle.test { bundle in
            #expect(!bundle.bundlePath.hasSuffix("/"))
            let value5 = try #require(bundle.resourcePath)
            #expect(value5.hasSuffix("/Contents/Resources"))
            let value6 = try #require(bundle.privateFrameworksPath)
            #expect(value6.hasSuffix("/Contents/Frameworks"))
            let value7 = try #require(bundle.sharedFrameworksPath)
            #expect(value7.hasSuffix("/Contents/SharedFrameworks"))
            let value8 = try #require(bundle.sharedSupportPath)
            #expect(value8.hasSuffix("/Contents/SharedSupport"))
            let value9 = try #require(bundle.builtInPlugInsPath)
            #expect(value9.hasSuffix("/Contents/PlugIns"))
        }
    }

    @Test func noExecutableMeansNoExecutablePath() throws {
        try directoriesBundle.test { bundle in
            #expect(bundle.executableURL == nil)
            #expect(bundle.executablePath == nil)
            #expect(bundle.url(forAuxiliaryExecutable: "helper") == nil)
            #expect(bundle.path(forAuxiliaryExecutable: "helper") == nil)
        }
    }
}

@Suite("Bundle Path Based Resources")
private struct BundlePathResourceTests {
    private var resourcesBundle: BundleBuilder {
        BundleBuilder {
            InfoPlist {
                "CFBundleIdentifier" => makeIdentifier("paths")
                "CFBundleDevelopmentRegion" => "en"
            }
            Resources {
                PlainTextFile("a.txt")
                PlainTextFile("b.txt")
                ResourceSubdirectory("Sub")
                PlainTextFile("Sub/c.txt")
                ResourceSubdirectory("Folder.dir")
                LProj("en") {
                    PlainTextFile("loc.txt")
                }
                LProj("fr") {
                    PlainTextFile("loc.txt")
                }
            }
        }
    }

    @Test func pathForResource() throws {
        try resourcesBundle.test { bundle in
            let a = try #require(bundle.path(forResource: "a", ofType: "txt"))
            #expect(a.hasSuffix("/Contents/Resources/a.txt"))
            let value10 = try #require(bundle.path(forResource: "c", ofType: "txt", inDirectory: "Sub"))
            #expect(value10.hasSuffix("/Contents/Resources/Sub/c.txt"))
            #expect(bundle.path(forResource: "c", ofType: "txt") == nil)
            #expect(bundle.path(forResource: nil, ofType: nil) == nil)
            // A directory resource has no trailing slash in its path
            let folder = try #require(bundle.path(forResource: "Folder", ofType: "dir"))
            #expect(folder.hasSuffix("/Contents/Resources/Folder.dir"))
        }
    }

    @Test func pathForResourceInALocalization() throws {
        try resourcesBundle.test { bundle in
            let french = try #require(bundle.path(forResource: "loc", ofType: "txt", inDirectory: nil, forLocalization: "fr"))
            #expect(french.hasSuffix("/fr.lproj/loc.txt"))
            let english = try #require(bundle.path(forResource: "loc", ofType: "txt", inDirectory: nil, forLocalization: "en"))
            #expect(english.hasSuffix("/en.lproj/loc.txt"))
            // A nil or empty localization searches only the resources that are not localized
            #expect(bundle.path(forResource: "loc", ofType: "txt", inDirectory: nil, forLocalization: nil) == nil)
            #expect(bundle.path(forResource: "loc", ofType: "txt", inDirectory: nil, forLocalization: "") == nil)
            #expect(bundle.path(forResource: "a", ofType: "txt", inDirectory: nil, forLocalization: nil) != nil)
        }
    }

    @Test func pathsForResources() throws {
        try resourcesBundle.test { bundle in
            let topLevel = bundle.paths(forResourcesOfType: "txt", inDirectory: nil).map { URL(filePath: $0).lastPathComponent }
            #expect(topLevel.contains("a.txt"))
            #expect(topLevel.contains("b.txt"))
            #expect(!topLevel.contains("c.txt"))
            let sub = bundle.paths(forResourcesOfType: "txt", inDirectory: "Sub")
            #expect(sub.count == 1)
            #expect(sub.first?.hasSuffix("/Sub/c.txt") == true)
            #expect(bundle.paths(forResourcesOfType: "nosuchtype", inDirectory: nil).isEmpty)

            let unlocalized = bundle.paths(forResourcesOfType: "txt", inDirectory: nil, forLocalization: nil)
            #expect(unlocalized.allSatisfy { !$0.contains(".lproj/") })
            // A search in one localization finds the resources of that localization and the resources that are not localized
            let french = bundle.paths(forResourcesOfType: "txt", inDirectory: nil, forLocalization: "fr")
            #expect(french.map { URL(filePath: $0).lastPathComponent }.sorted() == ["a.txt", "b.txt", "loc.txt"])
            #expect(french.contains { $0.hasSuffix("/fr.lproj/loc.txt") })
            #expect(!french.contains { $0.hasSuffix("/en.lproj/loc.txt") })
        }
    }

    @Test func urlsForResourcesInALocalization() throws {
        try resourcesBundle.test { bundle in
            let french = try #require(bundle.urls(forResourcesWithExtension: "txt", subdirectory: nil, localization: "fr"))
            #expect(french.map(\.lastPathComponent).sorted() == ["a.txt", "b.txt", "loc.txt"])
            let none = try #require(bundle.urls(forResourcesWithExtension: "txt", subdirectory: nil, localization: nil))
            #expect(none.map(\.lastPathComponent).sorted() == ["a.txt", "b.txt"])
            // A localization that the bundle does not have leaves only the resources that are not localized
            let missing = try #require(bundle.urls(forResourcesWithExtension: "txt", subdirectory: nil, localization: "nosuchlproj"))
            #expect(missing.map(\.lastPathComponent).sorted() == ["a.txt", "b.txt"])
        }
    }

    @Test func staticPathLookups() throws {
        try resourcesBundle.testPath { path in
            let a = try #require(Bundle.path(forResource: "a", ofType: "txt", inDirectory: path))
            #expect(a.hasSuffix("/Contents/Resources/a.txt"))
            #expect(Bundle.path(forResource: nil, ofType: nil, inDirectory: path) == nil)
            #expect(Bundle.path(forResource: "nosuchfile", ofType: "txt", inDirectory: path) == nil)
            let all = Bundle.paths(forResourcesOfType: "txt", inDirectory: path).map { URL(filePath: $0).lastPathComponent }
            #expect(all.contains("a.txt"))
            #expect(all.contains("b.txt"))
            #expect(Bundle.paths(forResourcesOfType: "txt", inDirectory: path + "/nosuchdirectory").isEmpty)
        }
    }
}

@Suite("Bundle Localized Strings API")
private struct BundleLocalizedStringsAPITests {
    private var stringsBundle: BundleBuilder {
        BundleBuilder {
            InfoPlist {
                "CFBundleIdentifier" => makeIdentifier("strings")
                "CFBundleDevelopmentRegion" => "en"
            }
            Resources {
                LProj("en") {
                    StringsTable("Table") {
                        "key" => "english"
                    }
                }
                LProj("uk") {
                    StringsTable("Table") {
                        "key" => "ukrainian"
                    }
                }
            }
        }
    }

    @Test func localizationsPickTheBestMatch() throws {
        try stringsBundle.test { bundle in
            #expect(bundle.localizedString(forKey: "key", value: nil, table: "Table", localizations: [Locale.Language(identifier: "uk")]) == "ukrainian")
            #expect(bundle.localizedString(forKey: "key", value: nil, table: "Table", localizations: [Locale.Language(identifier: "en")]) == "english")
            // The first language that the bundle has wins
            #expect(bundle.localizedString(forKey: "key", value: nil, table: "Table", localizations: [Locale.Language(identifier: "de"), Locale.Language(identifier: "uk")]) == "ukrainian")
        }
    }

    @Test func missingKeyGivesTheDefaultValueOrTheKey() throws {
        try stringsBundle.test { bundle in
            let uk = [Locale.Language(identifier: "uk")]
            #expect(bundle.localizedString(forKey: "nosuchkey", value: "default", table: "Table", localizations: uk) == "default")
            #expect(bundle.localizedString(forKey: "nosuchkey", value: nil, table: "Table", localizations: uk) == "nosuchkey")
            #expect(bundle.localizedString(forKey: "nosuchkey", value: "default", table: "Table") == "default")
        }
    }
}
