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

// MARK: - Helpers

private let supportedLayouts = BundleTestLayout.supported

/// The path of `url` with symbolic links resolved and without a trailing slash, to compare locations.
private func resolvedPath(_ url: URL) -> String {
    var path = url.absoluteURL.resolvingSymlinksInPath().fileSystemPath()
    while path.count > 1 && path.hasSuffix("/") {
        path.removeLast()
    }
    return path
}

/// The sorted paths of `urls`, relative to the directory `base`.
private func relativePaths(_ urls: [URL], in base: URL) -> [String] {
    let prefix = resolvedPath(base) + "/"
    return urls.map { url in
        let path = resolvedPath(url)
        return path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : path
    }.sorted()
}

/// The resources of `bundle` of one type, with one localization or without localizations if `localization` is `nil`.
private func urlsOfType(_ bundle: Bundle, type: String?, subdirectory: String?, localization: String?) -> [URL] {
    bundle.urls(forResourcesWithExtension: type, subdirectory: subdirectory, localization: localization) ?? []
}

private func files(_ directory: String, _ names: [String]) -> [String] {
    names.map { directory + "/" + $0 }
}

/// Files in three localizations, to look up by localization and subdirectory.
private func localizedResources() -> [BundleResourcesBuilder.ResourcesComponent] {
    [.emptyFiles(EmptyFiles([
        "en_GB.lproj/foo.txt",
        "en_GB.lproj/only_en_GB.txt",
        "en_IN.lproj/foo.txt",
        "en.lproj/ASubDir/bar.strings",
        "en.lproj/ASubDir/baz.strings",
        "en.lproj/ASubDir/foo.strings",
        "en.lproj/foo.txt",
        "en.lproj/only_en_GB.txt",
        "es.lproj/foo.txt",
    ]))]
}

// MARK: - Layout With Many Files

private let rootFileNames = [
    "“x”的副本 4.xiff", "“x”的副本 5.xiff", "createFiles.pl", "ii.jjeg", "k", "oo.jjeg",
    "p.txt", "p~appletv.txt", "p~applevision.txt", "p~applewatch.txt", "p~ipad.txt", "p~iphone.txt", "p~ipod.txt", "qq",
    "s-iphoneos.txt", "s-linux.txt", "s-macos.txt", "s-windows.txt", "s.txt", "sx.txt",
    "t-iphoneos.jjeg", "t-macos.jjeg", "t-windows.jjeg", "t.jjeg", "t.png.txt.jjeg", "t.txt.jjeg",
    "u", "u-iphoneos", "u-linux", "u-macos", "u-macos~iphone", "u-windows",
    "z.png-iphoneos.txt.jjeg", "z.png-linux.txt.jjeg", "z.png-macos.txt.jjeg", "z.png-windows.txt.jjeg", "z.png.txt.jjeg",
    "不好.jjeg",
]

private let rootDirectoryNames = [
    "English.lproj", "formerlyEmDash", "fr.lproj", "German.lproj", "newType",
    "Skändi ☃ pröjecti", "Skandi projecti", "Skändi pröjecti",
    "Spanish.lproj", "textFiles", "zh_Hans.lproj", "zh_TW.lproj",
]

private let englishFileNames = [
    "“xx”的副本 2.ppg", "“xx”的副本 3.ppg", "“xx”的副本 4.ppg", "“xx”的副本.ppg",
    "formerlyEmDash.ppg", "qq",
    "s-iphoneos.txt", "s-linux.txt", "s-macos.txt", "s-windows.txt", "s.txt", "sx.txt",
    "t.jjeg", "xx.ppg", "你好.ppg",
]

private let englishNewTypeNames = [
    "newtype_en.mp3", "o.png.txt.jpeg.mp3", "b.png.txt.jpeg.mp3", "a.png.txt.jpeg.mp3",
    "“o.png.txt.jpeg”  p.mp3", "“o.png.txt.jpeg” x.mp3", "“o.png.txt.jpeg”.mp3",
    "“o.png.txt.jpeg”的副本 3.mp3", "“o.png.txt.jpeg”的副本 4.mp3", "“o.png.txt.jpeg”的副本 5.mp3",
    "“o.png.txt.jpeg”的副本 6.mp3", "“o.png.txt.jpeg”的副本 7.mp3", "“o.png.txt.jpeg”的副本 8.mp3",
    "“o.png.txt.jpeg”的副本 9.mp3", "“o.png.txt.jpeg”的副本 10.mp3", "“o.png.txt.jpeg”的副本 11.mp3",
]

private let rootNewTypeNames = [
    "o.png.txt.jpeg.mp3", "b.png.txt.jpeg.mp3", "a.png.txt.jpeg.mp3",
    "“o.png.txt.jpeg”  p.mp3", "“o.png.txt.jpeg” x.mp3", "“o.png.txt.jpeg”.mp3",
    "“o.png.txt.jpeg”的副本 3.mp3", "“o.png.txt.jpeg”的副本 4.mp3", "“o.png.txt.jpeg”的副本 5.mp3",
    "“o.png.txt.jpeg”的副本 6.mp3", "“o.png.txt.jpeg”的副本 7.mp3", "“o.png.txt.jpeg”的副本 8.mp3",
    "“o.png.txt.jpeg”的副本 9.mp3", "“o.png.txt.jpeg”的副本 10.mp3", "“o.png.txt.jpeg”的副本 11.mp3",
]

private let formerlyEmDashNames = ["formerlyEmDash.ppg", "你好.ppg", "“xx”的副本 2.ppg", "“xx”的副本 3.ppg"]

private let frenchFileNames = [
    "s-iphoneos.txt", "s-linux.txt", "s-windows.txt", "s-macos.txt", "s-macos~ipad.txt", "s-solaris.txt",
    "s.txt", "sx.txt", "t.jjeg", "type.fr",
    "uu-linux.txt", "uu-windows.txt", "uu.txt", "uu-macos.txt", "uu-iphoneos.txt",
]

private let germanFileNames = [
    "“x”的副本 2.xiff", "“x”的副本 3.xiff", "“x”的副本.xiff",
    "s-iphones.txt", "s-linux.txt", "s-windows.txt", "s-macos.txt", "s.txt", "sx.txt",
    "t.jjeg", "x.xiff", "ger.txt",
]

private let skandiFileNames = ["Skändi ☃ pröjecti.txt", "Skandi projecti.txt", "Skändi pröjecti.txt"]

private let spanishFileNames = ["s-iphoneos.txt", "s-linux.txt", "s-macos.txt", "s-windows.txt", "s.txt", "sx.txt"]

private let textFilesNames = ["1.txt", "2.txt", "3.txt", "4.txt", "5.txt"]

private let zhHansFileNames = [
    "“xx”的副本 2.ppg", "“xx”的副本 3.ppg", "“xx”的副本 4.ppg", "“xx”的副本.ppg",
    "s-iphoneos.txt", "s-linux.txt", "s-macos.txt", "s-windows.txt", "s.txt", "sx.txt", "t.jjeg",
    "xx-macos.ppg", "xx-windows.ppg", "xx-iphoneos.ppg", "xx-linux.ppg", "xx.ppg",
    "formerlyEmDash.ppg", "你好.ppg",
]

private let zhTWFileNames = [
    "s-iphoneos.txt", "s-linux.txt", "s-macos.txt", "s-windows.txt", "s.txt", "sx.txt", "t.jjeg", "zh_TW.jjeg",
]

/// Every file of the layout with many files, with the directories that hold them.
private let playgroundFilePaths: [String] = {
    var paths = rootFileNames
    paths += files("English.lproj", englishFileNames)
    paths += files("English.lproj/newType", englishNewTypeNames)
    paths += files("formerlyEmDash", formerlyEmDashNames)
    paths += files("fr.lproj", frenchFileNames)
    paths += files("German.lproj", germanFileNames)
    paths += files("newType", rootNewTypeNames)
    paths += files("Skändi ☃ pröjecti", ["Skändi ☃ pröjecti.txt"])
    paths += files("Skandi projecti", skandiFileNames)
    paths += files("Skändi pröjecti", skandiFileNames)
    paths += files("Spanish.lproj", spanishFileNames)
    paths += files("textFiles", textFilesNames)
    paths += files("textFiles/Spanish.lproj", spanishFileNames)
    paths += files("textFiles/Spanish.lproj/formerlyEmDash", formerlyEmDashNames)
    paths += files("zh_Hans.lproj", zhHansFileNames)
    paths += files("zh_TW.lproj", zhTWFileNames)
    return paths
}()

// MARK: - Expected Lists

private let rootTextNames = ["p.txt", "p~appletv.txt", "p~applevision.txt", "p~applewatch.txt", "p~ipad.txt", "p~iphone.txt", "p~ipod.txt", "s-iphoneos.txt", "s-linux.txt", "s-macos.txt", "s-windows.txt", "s.txt", "sx.txt"]

private let rootJjegNames = [
    "ii.jjeg", "oo.jjeg", "t-iphoneos.jjeg", "t-macos.jjeg", "t-windows.jjeg", "t.jjeg", "t.png.txt.jjeg", "t.txt.jjeg",
    "z.png-iphoneos.txt.jjeg", "z.png-linux.txt.jjeg", "z.png-macos.txt.jjeg", "z.png-windows.txt.jjeg", "z.png.txt.jjeg",
    "不好.jjeg",
]

private let englishPpgNames = ["“xx”的副本 2.ppg", "“xx”的副本 3.ppg", "“xx”的副本 4.ppg", "“xx”的副本.ppg", "formerlyEmDash.ppg", "xx.ppg", "你好.ppg"]

private let zhHansPpgNames = [
    "“xx”的副本 2.ppg", "“xx”的副本 3.ppg", "“xx”的副本 4.ppg", "“xx”的副本.ppg",
    "xx-macos.ppg", "xx-windows.ppg", "xx-iphoneos.ppg", "xx-linux.ppg", "xx.ppg", "formerlyEmDash.ppg", "你好.ppg",
]

private let frenchTextNames = [
    "s-iphoneos.txt", "s-linux.txt", "s-windows.txt", "s-macos.txt", "s-macos~ipad.txt", "s-solaris.txt",
    "s.txt", "sx.txt", "uu-linux.txt", "uu-windows.txt", "uu.txt", "uu-macos.txt", "uu-iphoneos.txt",
]

private let lprojDirectoryNames = ["English.lproj", "fr.lproj", "German.lproj", "Spanish.lproj", "zh_Hans.lproj", "zh_TW.lproj"]

private struct ListCase : Sendable {
    var type: String?
    var subdirectory: String?
    var localization: String?
    var expected: [String]

    init(type: String?, subdirectory: String?, localization: String? = nil, expected: [String]) {
        self.type = type
        self.subdirectory = subdirectory
        self.localization = localization
        self.expected = expected
    }
}

/// Lookups that use the localizations of the bundle. The bundle prefers English, so the first lookup in a localization looks in `English.lproj`.
private let resourcesOfTypeCases: [ListCase] = [
    // Everything: the resources directory, and then the directory of the preferred localization
    ListCase(type: nil, subdirectory: nil, expected: rootFileNames + rootDirectoryNames + files("English.lproj", englishFileNames + ["newType"])),
    ListCase(type: "...", subdirectory: "", expected: []),
    ListCase(type: "txt", subdirectory: "textFiles", expected: files("textFiles", textFilesNames)),
    ListCase(type: "lproj", subdirectory: nil, expected: lprojDirectoryNames),
    ListCase(type: "txt", subdirectory: nil, expected: rootTextNames + files("English.lproj", spanishFileNames)),
    ListCase(type: "txt", subdirectory: "English.lproj", expected: files("English.lproj", spanishFileNames)),
    ListCase(type: "txt", subdirectory: "English.lproj", expected: files("English.lproj", spanishFileNames)),
    ListCase(type: "txt", subdirectory: nil, expected: rootTextNames + files("English.lproj", spanishFileNames)),
    ListCase(type: "jjeg", subdirectory: "English.lproj", expected: ["English.lproj/t.jjeg"]),
    // A type has to be a whole extension, or the extensions after the first dot in the name
    ListCase(type: "txt.jjeg", subdirectory: "English.lproj", expected: []),
    ListCase(type: "png.txt.jjeg", subdirectory: "English.lproj", expected: []),
    ListCase(type: "nosuchtype", subdirectory: "", expected: []),
    ListCase(type: "txt", subdirectory: "nosuchdir", expected: []),
    ListCase(type: "nosuchtype", subdirectory: "nosuchdir", expected: []),
    ListCase(type: "ppg", subdirectory: "", expected: files("English.lproj", englishPpgNames)),
    ListCase(type: "jjeg", subdirectory: "", expected: rootJjegNames + ["English.lproj/t.jjeg"]),
    ListCase(type: nil, subdirectory: "formerlyEmDash", expected: files("formerlyEmDash", formerlyEmDashNames)),
    // A leading dot of the type is ignored
    ListCase(type: ".jjeg", subdirectory: "", expected: rootJjegNames + ["English.lproj/t.jjeg"]),
]

/// Lookups that name the localization, or no localization.
private let resourcesOfTypeForLocalizationCases: [ListCase] = [
    ListCase(type: nil, subdirectory: nil, localization: nil, expected: rootFileNames + rootDirectoryNames),
    ListCase(type: "...", subdirectory: "", localization: nil, expected: []),
    ListCase(type: "txt", subdirectory: "textFiles", localization: nil, expected: files("textFiles", textFilesNames)),
    ListCase(type: "lproj", subdirectory: nil, localization: nil, expected: lprojDirectoryNames),
    ListCase(type: "txt", subdirectory: nil, localization: nil, expected: rootTextNames),
    ListCase(type: "txt", subdirectory: "English.lproj", localization: nil, expected: files("English.lproj", spanishFileNames)),
    ListCase(type: "txt", subdirectory: "English.lproj", localization: nil, expected: files("English.lproj", spanishFileNames)),
    ListCase(type: "txt", subdirectory: nil, localization: nil, expected: rootTextNames),
    ListCase(type: "jjeg", subdirectory: "English.lproj", localization: nil, expected: ["English.lproj/t.jjeg"]),
    ListCase(type: "txt.jjeg", subdirectory: "English.lproj", localization: nil, expected: []),
    ListCase(type: "png.txt.jjeg", subdirectory: "English.lproj", localization: nil, expected: []),
    ListCase(type: "nosuchtype", subdirectory: "", localization: nil, expected: []),
    ListCase(type: "txt", subdirectory: "nosuchdir", localization: nil, expected: []),
    ListCase(type: "nosuchtype", subdirectory: "nosuchdir", localization: nil, expected: []),
    // There are no .ppg files outside of the localizations
    ListCase(type: "ppg", subdirectory: "", localization: nil, expected: []),
    ListCase(type: "jjeg", subdirectory: "", localization: nil, expected: rootJjegNames),
    ListCase(type: "ppg", subdirectory: "zh_Hans.lproj", localization: nil, expected: files("zh_Hans.lproj", zhHansPpgNames)),
    ListCase(type: "ppg", subdirectory: "", localization: "zh_Hans", expected: files("zh_Hans.lproj", zhHansPpgNames)),
    // A localization has to match the name of the directory
    ListCase(type: "ppg", subdirectory: "", localization: "zh_Hans__", expected: []),
    ListCase(type: "ppg", subdirectory: "", localization: "__zh_Hans", expected: []),
    ListCase(type: "txt", subdirectory: "", localization: "fr", expected: rootTextNames + files("fr.lproj", frenchTextNames)),
    ListCase(type: "ppg", subdirectory: "", localization: "nosuchlproj", expected: []),
    ListCase(type: "fr", subdirectory: "", localization: "fr", expected: ["fr.lproj/type.fr"]),
    ListCase(type: "xiff", subdirectory: "", localization: "German", expected: ["“x”的副本 4.xiff", "“x”的副本 5.xiff"] + files("German.lproj", ["“x”的副本 2.xiff", "“x”的副本 3.xiff", "“x”的副本.xiff", "x.xiff"])),
    ListCase(type: "mp3", subdirectory: "newType", localization: nil, expected: files("newType", rootNewTypeNames)),
    ListCase(type: "jpeg.mp3", subdirectory: "newType", localization: nil, expected: []),
    ListCase(type: "txt.jpeg.mp3", subdirectory: "newType", localization: nil, expected: []),
    ListCase(type: "png.txt.jpeg.mp3", subdirectory: "newType", localization: nil, expected: files("newType", ["o.png.txt.jpeg.mp3", "b.png.txt.jpeg.mp3", "a.png.txt.jpeg.mp3"])),
    ListCase(type: nil, subdirectory: "formerlyEmDash", localization: nil, expected: files("formerlyEmDash", formerlyEmDashNames)),
]

// MARK: - Layout Tests

private let multipleOfTypeLayouts: [BundleTestLayout] = supportedLayouts.filter { layout in
    layout == .flat || layout == .contentsResources || layout == .flatWrapper || layout == .contentsResourcesWrapper
}

@Suite("Bundle Layouts")
private struct BundleLayoutsTests {
    @Test(arguments: supportedLayouts)
    func resourceURLsOfType(layout: BundleTestLayout) throws {
        try BundleBuilder(layout: layout, resources: [.emptyFiles(EmptyFiles(playgroundFilePaths))]).test(folderName: layout.bundleName) { bundle in
            let resources = try #require(bundle.resourceURL)
            for testCase in resourcesOfTypeCases {
                let urls = bundle.urls(forResourcesWithExtension: testCase.type, subdirectory: testCase.subdirectory) ?? []
                #expect(relativePaths(urls, in: resources) == testCase.expected.sorted(), "type \(testCase.type ?? "nil") subdirectory \(testCase.subdirectory ?? "nil")")
            }
        }
    }

    @Test(arguments: supportedLayouts)
    func resourceURLsOfTypeForLocalization(layout: BundleTestLayout) throws {
        try BundleBuilder(layout: layout, resources: [.emptyFiles(EmptyFiles(playgroundFilePaths))]).test(folderName: layout.bundleName) { bundle in
            let resources = try #require(bundle.resourceURL)
            for testCase in resourcesOfTypeForLocalizationCases {
                let urls = urlsOfType(bundle, type: testCase.type, subdirectory: testCase.subdirectory, localization: testCase.localization)
                #expect(relativePaths(urls, in: resources) == testCase.expected.sorted(), "type \(testCase.type ?? "nil") subdirectory \(testCase.subdirectory ?? "nil") localization \(testCase.localization ?? "nil")")
            }
        }
    }

    @Test(arguments: multipleOfTypeLayouts)
    func multipleOfTypeInLocalization(layout: BundleTestLayout) throws {
        try BundleBuilder(layout: layout, resources: localizedResources()).test(folderName: layout.bundleName) { bundle in
            let resources = try #require(bundle.resourceURL)
            let urls = urlsOfType(bundle, type: "strings", subdirectory: "ASubDir", localization: "en")
            #expect(relativePaths(urls, in: resources) == ["en.lproj/ASubDir/bar.strings", "en.lproj/ASubDir/baz.strings", "en.lproj/ASubDir/foo.strings"])
        }
    }
}

// MARK: - Single Resource Lookups

/// A placeholder in an expected result for the platform suffix of the file name, for example `-macos`.
private let platformPlaceholder = "-platform"

/// The expected result for `p~<product>.txt`, which is `p.txt` on a platform without product names.
private let productSpecificFile = "<p~product.txt>"

private let playgroundPathSet = Set(playgroundFilePaths)

private struct LookupRow : Sendable, CustomTestStringConvertible {
    var name: String
    var type: String?
    var subdirectory: String?
    var localization: String?
    /// The path of the expected file relative to the resources directory, or `nil` if there is none. A directory has a trailing slash.
    var expected: String?
    /// The expected path in a bundle with old-style resources, where "Resources" is a valid subdirectory. The same as `expected` unless stated.
    var expectedInOldStyleResources: String?

    init(_ name: String, _ type: String?, in subdirectory: String?, localization: String? = nil, expecting expected: String?, oldStyle: String?? = .none) {
        self.name = name
        self.type = type
        self.subdirectory = subdirectory
        self.localization = localization
        self.expected = expected
        if let oldStyle {
            self.expectedInOldStyleResources = oldStyle
        } else {
            self.expectedInOldStyleResources = expected
        }
    }

    var testDescription: String {
        "name \(name) type \(type ?? "nil") subdirectory \(subdirectory ?? "nil") localization \(localization ?? "nil")"
    }

    func expectedPath(oldStyle: Bool) -> String? {
        guard let path = oldStyle ? expectedInOldStyleResources : expected else { return nil }
        if path == productSpecificFile {
            return ProductAndPlatform.productName.isEmpty ? "p.txt" : "p~\(ProductAndPlatform.productName).txt"
        }
        guard path.contains(platformPlaceholder) else { return path }
        // The playground has no file for some platforms, for example t-linux.jjeg. The lookup then finds the file without a suffix.
        let withPlatform = path.replacing(platformPlaceholder, with: "-" + ProductAndPlatform.platformName)
        return playgroundPathSet.contains(withPlatform) ? withPlatform : path.replacing(platformPlaceholder, with: "")
    }
}

/// The first four rows name the resources directory itself as the subdirectory, which only a bundle with old-style resources has. A lookup with no name and no type finds nothing: a lookup needs at least one of them.
private let urlForResourceRows: [LookupRow] = [
    LookupRow("createFiles.pl", "", in: "Resources", expecting: nil, oldStyle: "createFiles.pl"),
    LookupRow("createFiles", "pl", in: "Resources", expecting: nil, oldStyle: "createFiles.pl"),
    LookupRow("“x”的副本 4", "xiff", in: "Resources", expecting: nil, oldStyle: "“x”的副本 4.xiff"),
    LookupRow("a.png.txt.jpeg", "mp3", in: "Resources/newType", expecting: nil, oldStyle: "newType/a.png.txt.jpeg.mp3"),
    LookupRow("", "", in: "", expecting: nil),
    LookupRow("", "mp3", in: "", expecting: nil),
    LookupRow("", nil, in: "newType", expecting: nil),
    LookupRow("qq", nil, in: nil, expecting: "qq"),
    LookupRow("u", nil, in: nil, expecting: "u-platform"),
    LookupRow("k", nil, in: nil, expecting: "k"),
    LookupRow("s", "txt", in: "", expecting: "s-platform.txt"),
    LookupRow("t.png", "txt.jjeg", in: "", expecting: "t.png.txt.jjeg"),
    LookupRow("t.png.txt", "jjeg", in: "", expecting: "t.png.txt.jjeg"),
    LookupRow("z.png", "txt.jjeg", in: "", expecting: "z.png-platform.txt.jjeg"),
    LookupRow("sx", "txt", in: "", expecting: "sx.txt"),
    LookupRow("formerlyEmDash", "ppg", in: "", expecting: "English.lproj/formerlyEmDash.ppg"),
    LookupRow("“x”的副本 3", "xiff", in: "German.lproj", expecting: "German.lproj/“x”的副本 3.xiff"),
    LookupRow("oo.jjeg", nil, in: nil, expecting: "oo.jjeg"),
    LookupRow("zh_TW.jjeg", nil, in: "zh_TW.lproj", expecting: "zh_TW.lproj/zh_TW.jjeg"),
    LookupRow("zh_TW.jpeg", "txt", in: "zh_TW.lproj", expecting: nil),
    LookupRow("s", "nosuchtype", in: "", expecting: nil),
    LookupRow("nosuchfile", "txt", in: "", expecting: nil),
    LookupRow("nosuchfile", "nosuchtype", in: "", expecting: nil),
    LookupRow("newType", "", in: "", expecting: "newType/"),
    LookupRow("formerlyEmDash", nil, in: nil, expecting: "formerlyEmDash"),
    LookupRow("formerlyEmDash", "ppg", in: "formerlyEmDash", expecting: "formerlyEmDash/formerlyEmDash.ppg"),
    LookupRow("formerlyEmDash/formerlyEmDash.ppg", nil, in: "", expecting: "formerlyEmDash/formerlyEmDash.ppg"),
    LookupRow("formerlyEmDash/formerlyEmDash", "ppg", in: nil, expecting: "formerlyEmDash/formerlyEmDash.ppg"),
    LookupRow("s", ".txt", in: "", expecting: "s-platform.txt"),
]

private let urlForResourceForLocalizationRows: [LookupRow] = [
    LookupRow("createFiles.pl", "", in: "Resources", expecting: nil, oldStyle: "createFiles.pl"),
    LookupRow("createFiles", "pl", in: "Resources", expecting: nil, oldStyle: "createFiles.pl"),
    LookupRow("“x”的副本 4", "xiff", in: "Resources", expecting: nil, oldStyle: "“x”的副本 4.xiff"),
    LookupRow("a.png.txt.jpeg", "mp3", in: "Resources/newType", expecting: nil, oldStyle: "newType/a.png.txt.jpeg.mp3"),
    LookupRow("", "", in: "", expecting: nil),
    LookupRow("", "mp3", in: "", expecting: nil),
    LookupRow("", nil, in: "newType", expecting: nil),
    LookupRow("qq", nil, in: nil, expecting: "qq"),
    LookupRow("u", nil, in: nil, expecting: "u-platform"),
    LookupRow("k", nil, in: nil, expecting: "k"),
    LookupRow("s", "txt", in: "", expecting: "s-platform.txt"),
    LookupRow("t.png", "txt.jjeg", in: "", expecting: "t.png.txt.jjeg"),
    LookupRow("t.png.txt", "jjeg", in: "", expecting: "t.png.txt.jjeg"),
    LookupRow("z.png", "txt.jjeg", in: "", expecting: "z.png-platform.txt.jjeg"),
    LookupRow("sx", "txt", in: "", expecting: "sx.txt"),
    LookupRow("formerlyEmDash", "ppg", in: "", expecting: nil),
    LookupRow("“x”的副本 3", "xiff", in: "German.lproj", expecting: "German.lproj/“x”的副本 3.xiff"),
    LookupRow("oo.jjeg", nil, in: nil, expecting: "oo.jjeg"),
    LookupRow("zh_TW.jjeg", nil, in: "zh_TW.lproj", expecting: "zh_TW.lproj/zh_TW.jjeg"),
    LookupRow("zh_TW.jpeg", "txt", in: "zh_TW.lproj", expecting: nil),
    LookupRow("s", "nosuchtype", in: "", expecting: nil),
    LookupRow("nosuchfile", "txt", in: "", expecting: nil),
    LookupRow("nosuchfile", "nosuchtype", in: "", expecting: nil),
    LookupRow("newType", "", in: "", expecting: "newType/"),
    LookupRow("formerlyEmDash", "ppg", in: "", localization: "English", expecting: "English.lproj/formerlyEmDash.ppg"),
    LookupRow("t", "jjeg", in: "", localization: "fr", expecting: "t-platform.jjeg"),
    LookupRow("uu", "txt", in: "", localization: "fr", expecting: "fr.lproj/uu-platform.txt"),
    LookupRow("p", "txt", in: "", localization: "", expecting: productSpecificFile),
    LookupRow("“o.png.txt.jpeg”  p", "mp3", in: "newType", expecting: "newType/“o.png.txt.jpeg”  p.mp3"),
    LookupRow("“o.png.txt.jpeg”", "mp3", in: "newType", localization: "fr", expecting: "newType/“o.png.txt.jpeg”.mp3"),
    LookupRow("“o.png.txt.jpeg”的副本 3", "mp3", in: "newType", localization: "English", expecting: "newType/“o.png.txt.jpeg”的副本 3.mp3"),
    LookupRow("ger", "txt", in: nil, expecting: nil),
    LookupRow("ger", "txt", in: nil, localization: "German", expecting: "German.lproj/ger.txt"),
    LookupRow("", "", in: nil, localization: "zh_TW", expecting: nil),
    LookupRow("s", "txt", in: "", localization: "zh_Hans", expecting: "s-platform.txt"),
    LookupRow("xx", "ppg", in: "", localization: "zh_Hans", expecting: "zh_Hans.lproj/xx-platform.ppg"),
    LookupRow("newtype_en", "mp3", in: "newType", localization: "English", expecting: "English.lproj/newType/newtype_en.mp3"),
    LookupRow("formerlyEmDash/formerlyEmDash.ppg", nil, in: "", expecting: "formerlyEmDash/formerlyEmDash.ppg"),
    LookupRow("formerlyEmDash", nil, in: nil, localization: "", expecting: "formerlyEmDash/"),
    LookupRow("formerlyEmDash", "ppg", in: "formerlyEmDash", expecting: "formerlyEmDash/formerlyEmDash.ppg"),
]

@Suite("Bundle Single Resource Lookups", .swiftBundleImplementation)
private struct BundleSingleResourceLookupTests {
    private func check(_ rows: [LookupRow], layout: BundleTestLayout, lookup: (Bundle, LookupRow) -> URL?) throws {
        try BundleBuilder(layout: layout, resources: [.emptyFiles(EmptyFiles(playgroundFilePaths))]).test(folderName: layout.bundleName) { bundle in
            let resources = try #require(bundle.resourceURL)
            let oldStyle = layout == .oldStyleResources
            for row in rows {
                let expectedPath = row.expectedPath(oldStyle: oldStyle).map { resolvedPath(resources.appending(path: $0)) }
                let actualPath = lookup(bundle, row).map(resolvedPath)
                #expect(actualPath == expectedPath, "\(row.testDescription)")
            }
        }
    }

    @Test(arguments: supportedLayouts)
    func urlForResource(layout: BundleTestLayout) throws {
        try check(urlForResourceRows, layout: layout) { bundle, row in
            bundle.url(forResource: row.name, withExtension: row.type, subdirectory: row.subdirectory)
        }
    }

    @Test(arguments: supportedLayouts)
    func urlForResourceForLocalization(layout: BundleTestLayout) throws {
        try check(urlForResourceForLocalizationRows, layout: layout) { bundle, row in
            bundle.url(forResource: row.name, withExtension: row.type, subdirectory: row.subdirectory, localization: row.localization)
        }
    }
}

// MARK: - Wrapper Bundles

#if !os(Windows)
@Suite("Bundle Wrapper")
private struct BundleWrapperTests {
    @Test func mismatchedExtension() throws {
        try BundleBuilder {
            // The extension of the wrapped bundle is not the extension of the wrapper, so the wrapper is a flat bundle
            BundleWrapper("testBundle.bundle") {
                Resources {
                    PlainTextFile("file.txt", contents: "")
                }
            }
            Resources(style: .flat) {
                PlainTextFile("unwrappedFile.txt", contents: "")
            }
        }.test(folderName: "testBundle.app") { bundle in
            #expect(bundle.url(forResource: "file", withExtension: "txt") == nil)
            #expect(bundle.url(forResource: "unwrappedFile", withExtension: "txt") != nil)
        }
    }

    @Test func symlinkPointingOutside() throws {
        try BundleBuilder {
            BundleWrapper("testBundle.app", linkTo: "../testBundleOutside.app") {
                Resources {
                    PlainTextFile("file.txt", contents: "")
                }
            }
            Resources(style: .flat) {
                PlainTextFile("unwrappedFile.txt", contents: "")
            }
        }.testURL(folderName: "testBundle.app") { wrapperURL in
            // The outside bundle exists, so that the link is rejected because of where it points
            let outsideURL = wrapperURL.deletingLastPathComponent().appending(path: "testBundleOutside.app", directoryHint: .isDirectory)
            try BundleBuilder {
                Resources(style: .flat) {
                    PlainTextFile("outsideFile.txt", contents: "")
                }
            }.build(at: outsideURL)

            let bundle = try #require(Bundle(url: wrapperURL))
            // Neither the files of the wrapped bundle nor the files of the outside bundle are resources
            #expect(bundle.url(forResource: "file", withExtension: "txt") == nil)
            #expect(bundle.url(forResource: "outsideFile", withExtension: "txt") == nil)
            #expect(bundle.url(forResource: "unwrappedFile", withExtension: "txt") != nil)
        }
    }

    @Test func symlinkPointingOutsideToExistingBundle() throws {
        try BundleBuilder {
            // A bundle is only a wrapper if it has a Wrapper directory as well as the WrappedBundle link
            BundleWrapper(linkTo: "../outsideBundle.app")
            Resources(style: .flat) {
                PlainTextFile("unwrappedFile.txt", contents: "")
            }
        }.testURL(folderName: "testBundle.app") { wrapperURL in
            // The link points to a bundle that exists, with the same extension, but outside the wrapper bundle
            let outsideURL = wrapperURL.deletingLastPathComponent().appending(path: "outsideBundle.app", directoryHint: .isDirectory)
            try BundleBuilder {
                Resources {
                    PlainTextFile("outsideFile.txt", contents: "")
                }
            }.build(at: outsideURL)

            let bundle = try #require(Bundle(url: wrapperURL))
#if !FOUNDATION_FRAMEWORK
            // The link is not used, so the bundle is flat
            #expect(bundle.inner.wrappedBundleURL == nil)
#endif
            #expect(bundle.url(forResource: "outsideFile", withExtension: "txt") == nil)
            #expect(bundle.url(forResource: "unwrappedFile", withExtension: "txt") != nil)
        }
    }

    // The legacy implementation treats a sibling whose name starts with the wrapper's name as inside the wrapper.
    @Test(.swiftBundleImplementation) func symlinkPointingToSiblingWithLongerName() throws {
        try BundleBuilder {
            BundleWrapper(linkTo: "../testBundle.app.app")
            Resources(style: .flat) {
                PlainTextFile("unwrappedFile.txt", contents: "")
            }
        }.testURL(folderName: "testBundle.app") { wrapperURL in
            // The path of the outside bundle starts with the path of the wrapper bundle, but it is not inside it
            let outsideURL = wrapperURL.deletingLastPathComponent().appending(path: "testBundle.app.app", directoryHint: .isDirectory)
            try BundleBuilder {
                Resources {
                    PlainTextFile("outsideFile.txt", contents: "")
                }
            }.build(at: outsideURL)

            let bundle = try #require(Bundle(url: wrapperURL))
#if !FOUNDATION_FRAMEWORK
            #expect(bundle.inner.wrappedBundleURL == nil)
#endif
            #expect(bundle.url(forResource: "outsideFile", withExtension: "txt") == nil)
            #expect(bundle.url(forResource: "unwrappedFile", withExtension: "txt") != nil)
        }
    }

    @Test func symlinkWithoutExtension() throws {
        try BundleBuilder {
            BundleWrapper("testBundleWithAnotherName") {
                Resources {
                    PlainTextFile("file.txt", contents: "")
                }
            }
        }.test(folderName: "testBundle") { bundle in
            #expect(bundle.url(forResource: "file", withExtension: "txt") != nil)
        }
    }

    @Test func wrapperSPI() throws {
        try BundleBuilder {
            BundleWrapper("testBundleWithAnotherName") {
                Resources { }
            }
        }.test(folderName: "testBundle") { bundle in
            let resources = try #require(bundle.resourceURL)
            #expect(resolvedPath(resources).hasSuffix("/Wrapper/testBundleWithAnotherName/Contents/Resources"))
#if !FOUNDATION_FRAMEWORK
            let wrappedBundleURL = try #require(bundle.inner.wrappedBundleURL)
            #expect(wrappedBundleURL.resolvingSymlinksInPath().lastPathComponent == "testBundleWithAnotherName")
            let containerURL = try #require(bundle.inner.wrapperContainerURL)
            #expect(containerURL.lastPathComponent == "Wrapper")
#endif
        }
    }
}
#endif // !os(Windows)

// MARK: - Parent Directory Components

private struct PathEscapeCase : Sendable, CustomStringConvertible {
    var layout: BundleTestLayout
    /// The directory in the bundle that holds the resource inside the bundle, relative to the bundle directory
    var insideDirectory: String
    /// The name that finds the resource inside the bundle
    var insideName: String
    /// The directory next to the bundle that holds the resource outside the bundle
    var outsideDirectory: String = "res"
    /// The names that reach the resource outside the bundle. No lookup finds it.
    var outsideNames: [String] = []

    var description: String {
        layout.rawValue
    }
}

private let pathEscapeCases: [PathEscapeCase] = [
    // Contents/Resources/../res is Contents/res
    PathEscapeCase(layout: .contentsResources, insideDirectory: "Contents/res", insideName: "../res/Metal"),
    // Resources/../res is res
    PathEscapeCase(layout: .oldStyleResources, insideDirectory: "res", insideName: "../res/Metal"),
    // en.lproj/../res is res
    PathEscapeCase(layout: .flat, insideDirectory: "res", insideName: "en.lproj/../res/Metal"),
    // Support Files/Resources/../../res is res, and three levels up is next to the bundle
    PathEscapeCase(layout: .supportFiles, insideDirectory: "res", insideName: "../../res/Metal", outsideDirectory: "outside", outsideNames: ["../../../outside/Metal"]),
    // The wrapped bundle is Wrapper/Wrapped.bundle, and one level up from there is still inside the wrapper bundle
    PathEscapeCase(layout: .flatWrapper, insideDirectory: "Wrapper/res", insideName: "../res/Metal", outsideNames: ["../../res/Metal"]),
    PathEscapeCase(layout: .contentsResourcesWrapper, insideDirectory: "Wrapper/\(BundleTestLayout.wrappedBundleName)/res", insideName: "../../res/Metal", outsideNames: ["../../../../res/Metal"]),
].filter { supportedLayouts.contains($0.layout) }

#if FOUNDATION_FRAMEWORK
/// The URL that `CFBundleCopyResourceURL` finds. The framework has the CF API as well as the Bundle API, and both must agree.
private func cfResourceURL(_ bundle: CFBundle, _ name: String, type: String?, subdirectory: String? = nil) -> URL? {
    CFBundleCopyResourceURL(bundle, name as CFString, type as CFString?, subdirectory as CFString?) as URL?
}
#endif

@Suite("Bundle Path Escapes")
private struct BundlePathEscapeTests {
    @Test(arguments: pathEscapeCases)
    func parentDirectoryComponents(_ testCase: PathEscapeCase) throws {
        try BundleBuilder(layout: testCase.layout, resources: localizedResources()).testURL(folderName: testCase.layout.bundleName) { bundleURL in
            let root = bundleURL.deletingLastPathComponent()

            // The files are made before the bundle looks at the directories
            func makeFile(in directory: URL) throws -> URL {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let file = directory.appending(path: "Metal.metallib", directoryHint: .notDirectory)
                try Data().write(to: file)
                return file
            }
            let insideFile = try makeFile(in: bundleURL.appending(path: testCase.insideDirectory, directoryHint: .isDirectory))
            if !testCase.outsideNames.isEmpty {
                _ = try makeFile(in: root.appending(path: testCase.outsideDirectory, directoryHint: .isDirectory))
            }

            let bundle = try #require(Bundle(url: bundleURL))
            let found = try #require(bundle.url(forResource: testCase.insideName, withExtension: "metallib"))
            #expect(resolvedPath(found) == resolvedPath(insideFile))

            for name in testCase.outsideNames {
                #expect(bundle.url(forResource: name, withExtension: "metallib") == nil, "name \(name)")
            }

#if FOUNDATION_FRAMEWORK
            // The same lookups with the CF API
            let cfBundle = try #require(CFBundleCreate(nil, bundleURL as CFURL))
            let cfFound = try #require(cfResourceURL(cfBundle, testCase.insideName, type: "metallib"))
            #expect(resolvedPath(cfFound) == resolvedPath(insideFile))
            for name in testCase.outsideNames {
                #expect(cfResourceURL(cfBundle, name, type: "metallib") == nil, "CF name \(name)")
            }
#endif
        }
    }

    @Test func outsideOldStyleResourcesBundle() throws {
        try BundleBuilder(layout: .oldStyleResources, resources: localizedResources()).testURL(folderName: BundleTestLayout.oldStyleResources.bundleName) { bundleURL in
            // The file is next to the bundle, outside it
            let outsideDirectory = bundleURL.deletingLastPathComponent().appending(path: "res", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: outsideDirectory, withIntermediateDirectories: true)
            try Data().write(to: outsideDirectory.appending(path: "Metal.metallib", directoryHint: .notDirectory))

            let bundle = try #require(Bundle(url: bundleURL))
            // Resources/../../res is outside the bundle
            #expect(bundle.url(forResource: "../../res/Metal", withExtension: "metallib") == nil)
            // Resources/../res does not exist, so the lookup continues in the bundle directory without Resources, and ../res there is outside the bundle
            #expect(bundle.url(forResource: "../res/Metal", withExtension: "metallib") == nil)

#if FOUNDATION_FRAMEWORK
            let cfBundle = try #require(CFBundleCreate(nil, bundleURL as CFURL))
            #expect(cfResourceURL(cfBundle, "../../res/Metal", type: "metallib") == nil)
            #expect(cfResourceURL(cfBundle, "../res/Metal", type: "metallib") == nil)
#endif
        }
    }

    /// A name or a subdirectory cannot go out of the bundle, even when there is a file at the place it reaches in another bundle.
    @Test func staysInsideBundle() throws {
        try BundleBuilder(layout: .flat, resources: localizedResources()).testURL(folderName: BundleTestLayout.flat.bundleName) { flatURL in
            let contentsURL = flatURL.deletingLastPathComponent().appending(path: BundleTestLayout.contentsResources.bundleName, directoryHint: .isDirectory)
            try BundleBuilder(layout: .contentsResources, resources: localizedResources()).build(at: contentsURL)
            // The target of the names below is a file in a different bundle
            #expect(FileManager.default.fileExists(atPath: contentsURL.appending(path: "Contents/Resources/en.lproj/foo.txt").path))

            let bundle = try #require(Bundle(url: flatURL))
            #expect(bundle.url(forResource: "en.lproj/foo", withExtension: "txt") != nil)

            // Names in the form that the bundle itself has
            #expect(bundle.url(forResource: "foo", withExtension: "txt", subdirectory: "../flat.bundle/en.lproj") == nil)
            #expect(bundle.url(forResource: "../flat.bundle/en.lproj/foo", withExtension: "txt") == nil)
            #expect(bundle.url(forResource: "../flat.bundle/en.lproj/foo.txt", withExtension: nil) == nil)
            #expect(bundle.url(forResource: "../../flat.bundle/en.lproj/foo", withExtension: "txt", subdirectory: "x") == nil)

            // Names that go to the other bundle. Empty path components from repeated slashes do not count as directory levels.
            #expect(bundle.url(forResource: "../contents.bundle/Contents/Resources/en.lproj/foo", withExtension: "txt") == nil)
            #expect(bundle.url(forResource: "en.lproj//////../../contents.bundle/Contents/Resources/en.lproj/foo", withExtension: "txt") == nil)
            #expect(bundle.url(forResource: "foo", withExtension: "txt", subdirectory: "en.lproj//////../../contents.bundle/Contents/Resources/en.lproj") == nil)

#if FOUNDATION_FRAMEWORK
            // The same lookups with the CF API
            let cfBundle = try #require(CFBundleCreate(nil, flatURL as CFURL))
            #expect(cfResourceURL(cfBundle, "en.lproj/foo", type: "txt") != nil)
            #expect(cfResourceURL(cfBundle, "foo", type: "txt", subdirectory: "../flat.bundle/en.lproj") == nil)
            #expect(cfResourceURL(cfBundle, "../flat.bundle/en.lproj/foo", type: "txt") == nil)
            #expect(cfResourceURL(cfBundle, "../flat.bundle/en.lproj/foo.txt", type: nil) == nil)
            #expect(cfResourceURL(cfBundle, "../../flat.bundle/en.lproj/foo", type: "txt", subdirectory: "x") == nil)
            #expect(cfResourceURL(cfBundle, "../contents.bundle/Contents/Resources/en.lproj/foo", type: "txt") == nil)
            #expect(cfResourceURL(cfBundle, "en.lproj//////../../contents.bundle/Contents/Resources/en.lproj/foo", type: "txt") == nil)
            #expect(cfResourceURL(cfBundle, "foo", type: "txt", subdirectory: "en.lproj//////../../contents.bundle/Contents/Resources/en.lproj") == nil)
#endif
        }
    }
}
