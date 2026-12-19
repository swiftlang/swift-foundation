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

#if os(Linux) && !FOUNDATION_FRAMEWORK
internal import _FoundationCShims
#endif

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

#if !FOUNDATION_FRAMEWORK
/// A class in the test image, for `Bundle(for:)` and `classNamed(_:)`. It is not private, so that it has a name that `classNamed(_:)` can look up.
final class BundleClassLookupAnchor {}

@Suite("Bundle Classes and Images")
private struct BundleClassAndImageTests {
    /// The bundle of the image that has the tests in it.
    private func expectTestImageBundle(_ bundle: Bundle) {
#if canImport(Darwin)
        // The tests are in an .xctest bundle that a test runner loads
        #expect(bundle.bundlePath.hasSuffix(".xctest"))
#else
        // SwiftPM links the tests into the test executable, and WASI has no loader to ask, so this is the main bundle
        #expect(bundle === Bundle.main)
#endif
    }

    @Test func bundleForClass() {
        expectTestImageBundle(Bundle(for: BundleClassLookupAnchor.self))
    }

    @Test func bundleForDSOHandle() throws {
        // Both find the image that has the tests in it. That image is a bundle's executable only in some test runners; if it is not, Bundle(_dsoHandle:) is nil and Bundle(for:) is the main bundle.
        #expect((Bundle(_dsoHandle: #dsohandle) ?? .main) === Bundle(for: BundleClassLookupAnchor.self))
#if os(WASI)
        // There is no loader to find the image of an address
        #expect(Bundle(_dsoHandle: #dsohandle) == nil)
#endif
    }

#if os(Linux)
    @Test func addressInTheMainProgram() throws {
        // The kernel reports where the main program's headers are mapped. For the main program, dladdr reports argv[0], which can be a relative path, so this checks that the main bundle is found anyway.
        let programHeaders = try #require(bundleMainProgramHeaders())
        #expect(Bundle(_dsoHandle: programHeaders) === Bundle.main)
    }
#endif

    @Test func bundleMacro() {
        // This target has no resource bundle, so the macro finds the bundle of the image
        #expect(#bundle === Bundle(for: BundleClassLookupAnchor.self))
    }

    @Test func classNamed() {
        let bundle = Bundle(for: BundleClassLookupAnchor.self)
        let found = bundle.classNamed(String(reflecting: BundleClassLookupAnchor.self))
        #expect(found.map { ObjectIdentifier($0) } == ObjectIdentifier(BundleClassLookupAnchor.self))
        #expect(bundle.classNamed("NoSuchModule.NoSuchClass") == nil)
        // A struct is not a class
        #expect(bundle.classNamed("Swift.Int") == nil)
    }

    @Test func classNamedInABundleWithoutCode() throws {
        try BundleBuilder {
            InfoPlist {
                "CFBundleIdentifier" => makeIdentifier("nocode")
                "NSPrincipalClass" => String(reflecting: BundleClassLookupAnchor.self)
            }
        }.test { bundle in
            // The bundle cannot be loaded, so it has no classes, even if the class exists in another image
            #expect(bundle.classNamed(String(reflecting: BundleClassLookupAnchor.self)) == nil)
            #expect(bundle.principalClass == nil)
        }
    }

    @Test func mainBundleWithoutPrincipalClass() {
        // The test executable has no Info.plist
        #expect(Bundle.main.principalClass == nil)
    }

#if os(Linux)
    @Test func executableArchitecturesOfTheTestExecutable() {
#if arch(arm64)
        let expected: [Int32] = [0x0100000c]
#elseif arch(x86_64)
        let expected: [Int32] = [0x01000007]
#else
        let expected: [Int32]? = nil
#endif
        #expect(Bundle.main.inner.executableArchitectures == expected)
    }
#endif
}

@Suite("Bundle Executables")
private struct BundleExecutableTests {
    /// Builds a flat bundle whose executable `Tool` has `contents`, and calls `body` with the paths of the bundle and the executable.
    private func withExecutableBundle(contents: [UInt8], _ body: (_ bundlePath: String, _ executablePath: String) throws -> Void) throws {
        try BundleBuilder {
            InfoPlist {
                "CFBundleIdentifier" => makeIdentifier("executable")
                "CFBundleExecutable" => "Tool"
            }
        }.testPath { path in
            let executablePath = path + "/Tool"
            #expect(FileManager.default.createFile(atPath: executablePath, contents: Data(contents)))
            try body(path, executablePath)
        }
    }

    @Test func bundleForExecutablePath() throws {
        try withExecutableBundle(contents: []) { path, executablePath in
            // BundleCache is noncopyable, so the results are bound before the expectations
            let foundByExecutable = BundleCache.cache.bundle(forExecutablePath: executablePath)
            let byExecutable = try #require(foundByExecutable)
            let byPath = try #require(Bundle(path: path))
            #expect(byExecutable === byPath)

            // Another file in the bundle is not its executable
            let otherPath = path + "/Other"
            #expect(FileManager.default.createFile(atPath: otherPath, contents: Data()))
            let foundByOtherFile = BundleCache.cache.bundle(forExecutablePath: otherPath)
            #expect(foundByOtherFile == nil)
        }
    }

#if os(Linux) || os(FreeBSD) || os(OpenBSD)
    /// The executable of a bundle installed in the FHS layout is in `<prefix>/lib`, outside the bundle, so the layout does not lead from the executable to the bundle. The lookup by executable finds the bundle that already exists.
    @Test(.enabled(if: BundlePlatformLayout.current.supportsFHSBundles))
    func bundleForExecutablePathFindsAnFHSBundle() throws {
        let fm = FileManager.default
        let prefix = fm.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory).fileSystemPath()
        defer { try? fm.removeItem(atPath: prefix) }

        let name = "FHSLookup"
        let bundlePath = prefix + "/share/\(name).resources"
        try fm.createDirectory(atPath: bundlePath, withIntermediateDirectories: true)
        try fm.createDirectory(atPath: prefix + "/lib", withIntermediateDirectories: true)
        let executablePath = prefix + "/lib/lib\(name).so"
        #expect(fm.createFile(atPath: executablePath, contents: Data()))

        let bundle = try #require(Bundle(path: bundlePath))
        // Precondition on the test fixture: the bundle finds its executable in the FHS layout
        let executableURL = try #require(bundle.executableURL)
        #expect(executableURL.fileSystemPath() == executablePath)

        // BundleCache is noncopyable, so the result is bound before the expectation
        let found = BundleCache.cache.bundle(forExecutablePath: executablePath)
        #expect(found === bundle)
    }
#endif

    @Test func preflightRejectsAFileThatIsNotABinary() throws {
        try withExecutableBundle(contents: Array("#!/bin/sh\n".utf8)) { path, _ in
            let bundle = try #require(Bundle(path: path))
            #expect(throws: (any Error).self) {
                try bundle.preflight()
            }
        }
    }

#if os(Windows)
    @Test func preflightAcceptsAPEFile() throws {
        // Only the start of the file is checked; loading it would fail
        try withExecutableBundle(contents: [0x4D, 0x5A] + [UInt8](repeating: 0, count: 62)) { path, _ in
            let bundle = try #require(Bundle(path: path))
            #expect(throws: Never.self) {
                try bundle.preflight()
            }
        }
    }
#endif

#if os(Linux) || os(Android) || os(FreeBSD) || os(OpenBSD)
    @Test func preflightAcceptsAnELFFile() throws {
        // Only the start of the file is checked; loading it would fail
        try withExecutableBundle(contents: [0x7F, 0x45, 0x4C, 0x46] + [UInt8](repeating: 0, count: 60)) { path, _ in
            let bundle = try #require(Bundle(path: path))
            #expect(throws: Never.self) {
                try bundle.preflight()
            }
        }
    }
#endif
}

#if canImport(Darwin)
@Suite("Bundle App Store Receipt")
private struct BundleAppStoreReceiptTests {
    @Test(arguments: [
        (BundleTestLayout.flat, "_MASReceipt/receipt"),
        (.oldStyleResources, "_MASReceipt/receipt"),
        (.supportFiles, "Support Files/_MASReceipt/receipt"),
        (.contentsResources, "Contents/_MASReceipt/receipt"),
    ])
    func receiptURL(layout: BundleTestLayout, expected: String) throws {
        try BundleBuilder(layout: layout, resources: [.plainTextFile(PlainTextFile("a.txt"))]).test(folderName: layout.bundleName) { bundle in
            let receipt = try #require(bundle.appStoreReceiptURL)
            #expect(receipt.absoluteURL.fileSystemPath() == bundle.bundleURL.appending(path: expected).fileSystemPath())
        }
    }
}
#endif // canImport(Darwin)
#endif // !FOUNDATION_FRAMEWORK
