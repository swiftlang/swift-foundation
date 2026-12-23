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
@_spi(Localization) @testable import Foundation
#if os(macOS) || os(visionOS)
import CoreFoundation_Private.CFBundle
#endif
#elseif canImport(FoundationInternationalization)
@testable import FoundationEssentials
@testable import FoundationInternationalization
#endif // FOUNDATION_FRAMEWORK

// MARK: - Shared fixtures

extension BundleTestLayout {
    /// A bundle in this layout with an `Info.plist` and `resources`.
    fileprivate func bundle(@BundleResourcesBuilder _ resources: () -> [BundleResourcesBuilder.ResourcesComponent]) -> BundleBuilder {
        BundleBuilder(layout: self, infoPlist: ["CFBundleName" : "Layout"], resources: resources)
    }
}

/// Files with platform and language variants, folders with non-ASCII names, and a folder of plain files. The platform names in the file names cover every platform that has resources with a platform name.
@BundleResourcesBuilder
private func playgroundResources() -> [BundleResourcesBuilder.ResourcesComponent] {
    PlainTextFile("s-iphoneos.txt")
    PlainTextFile("s-linux.txt")
    PlainTextFile("s-windows.txt")
    PlainTextFile("s-macos.txt")
    PlainTextFile("s.txt")
    PlainTextFile("sx.txt")

    ResourceSubdirectory("Skändi pröjecti")
    PlainTextFile("Skändi pröjecti/Skändi ☃ pröjecti.txt")
    PlainTextFile("Skändi pröjecti/Skandi projecti.txt")
    PlainTextFile("Skändi pröjecti/Skändi pröjecti.txt")

    ResourceSubdirectory("Skandi projecti")
    PlainTextFile("Skandi projecti/Skändi ☃ pröjecti.txt")
    PlainTextFile("Skandi projecti/Skandi projecti.txt")
    PlainTextFile("Skandi projecti/Skändi pröjecti.txt")

    ResourceSubdirectory("Skändi ☃ pröjecti")
    PlainTextFile("Skändi ☃ pröjecti/Skändi ☃ pröjecti.txt")

    LProj("English") {
        PlainTextFile("s-iphoneos.txt")
        PlainTextFile("s-linux.txt")
        PlainTextFile("s-windows.txt")
        PlainTextFile("s-macos.txt")
        PlainTextFile("s.txt")
        PlainTextFile("sx.txt")
    }

    LProj("fr") {
        PlainTextFile("s-iphoneos.txt")
        PlainTextFile("s-linux.txt")
        PlainTextFile("s-windows.txt")
        PlainTextFile("s-macos.txt")
        PlainTextFile("s.txt")
        PlainTextFile("sx.txt")
    }

    ResourceSubdirectory("textFiles")
    PlainTextFile("textFiles/1.txt")
    PlainTextFile("textFiles/2.txt")
    PlainTextFile("textFiles/3.txt")
    PlainTextFile("textFiles/4.txt")
    PlainTextFile("textFiles/5.txt")
    ResourceSubdirectory("textFiles/Spanish.lproj")
    PlainTextFile("textFiles/Spanish.lproj/s-iphoneos.txt")
    PlainTextFile("textFiles/Spanish.lproj/s-linux.txt")
    PlainTextFile("textFiles/Spanish.lproj/s-macos.txt")
    PlainTextFile("textFiles/Spanish.lproj/s-windows.txt")
    PlainTextFile("textFiles/Spanish.lproj/s.txt")
    PlainTextFile("textFiles/Spanish.lproj/sx.txt")
}

private func expectContents(of url: URL?, is expected: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
    let url = try #require(url, "Result of search was nil", sourceLocation: sourceLocation)
    let data = try Data(contentsOf: url)
    #expect(String(data: data, encoding: .utf8) == expected, sourceLocation: sourceLocation)
}

/// The path of the URL without a trailing slash.
private func pathWithoutTrailingSlash(_ url: URL) -> String {
    var path = url.fileSystemPath()
    while path.count > 1 && path.hasSuffix("/") {
        path.removeLast()
    }
    return path
}

/// The path of the file the URL names, with symbolic links resolved, so that two spellings of one file compare as equal.
private func resolvedPath(_ url: URL) -> String {
    url.absoluteURL.resolvingSymlinksInPath().fileSystemPath()
}

private func uniqueBundleAt(path: String) -> Bundle? {
#if FOUNDATION_FRAMEWORK
    Bundle._bundle(path: path, mode: .unique)
#else
    Bundle.uniqueBundle(url: URL(filePath: path, directoryHint: .isDirectory))
#endif
}

private func layoutVersion(of bundle: Bundle) -> BundleVersion {
#if FOUNDATION_FRAMEWORK
    bundle._version
#else
    bundle.inner.version
#endif
}

// MARK: - Resource lookup

@Suite("Bundle Resource Lookup")
private struct BundleResourceLookupTests {
    // MARK: Names and types

    /// Resources at the top level, in a subdirectory, and in a localization
    private var urlFormsBundle: BundleBuilder {
        BundleBuilder {
            InfoPlist {
                "CFBundleName" => "URL Forms"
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
        }
    }

    /// The predicate of a search by file name comes from the caller, and it can ask the bundle for something while the search runs. That must not take the bundle's lock a second time.
    @Test(.swiftBundleImplementation)
    func predicateCanCallBackIntoTheBundle() throws {
        try urlFormsBundle.test { bundle in
            var names: [String] = []
            let urls = bundle.inner.urls { name, stop in
                _ = bundle.localizations
                names.append(name)
                return name.hasSuffix(".txt")
            }
            #expect(!urls.isEmpty)
            #expect(Set(urls.map(\.lastPathComponent)).isSuperset(of: ["a.txt", "loc.txt"]))
            #expect(names.contains("a.txt"))
        }
    }

    /// A nil name and an empty name, given with a type, both ask for the first resource of that type.
    @Test
    func emptyNameWithTypeIsTheSameAsNilName() throws {
        for name in [nil, ""] as [String?] {
            try urlFormsBundle.test { bundle in
                guard let allTextURLs = bundle.urls(forResourcesWithExtension: "txt", subdirectory: nil) else { Issue.record("name: \(name ?? "nil")"); return }
                let allText = Set(allTextURLs.map(\.absoluteString))
                #expect(!allText.isEmpty, "name: \(name ?? "nil")")

                guard let url = bundle.url(forResource: name, withExtension: "txt") else { Issue.record("name: \(name ?? "nil")"); return }
                #expect(allText.contains(url.absoluteString), "name: \(name ?? "nil")")
                #expect(bundle.url(forResource: name, withExtension: "txt", subdirectory: nil) != nil, "name: \(name ?? "nil")")
                #expect(bundle.url(forResource: name, withExtension: "txt", subdirectory: nil, localization: nil) != nil, "name: \(name ?? "nil")")
                #expect(Bundle.url(forResource: name, withExtension: "txt", subdirectory: nil, in: bundle.bundleURL) != nil, "name: \(name ?? "nil")")

                // A type nothing has finds nothing.
                #expect(bundle.url(forResource: name, withExtension: "nosuchtype") == nil, "name: \(name ?? "nil")")
                #expect(Bundle.url(forResource: name, withExtension: "nosuchtype", subdirectory: nil, in: bundle.bundleURL) == nil, "name: \(name ?? "nil")")
            }
        }
    }

    /// With no name and a type that starts with a dot, the lookup gives the first resource of that type.
    @Test
    func nilNameWithDottedType() throws {
        for layout in BundleTestLayout.supported {
            try layout.bundle {
                PlainTextFile("Test.plist")
            }.test(folderName: layout.bundleName) { bundle in
                // In a flat bundle the Info.plist is also a resource.
                guard let url = bundle.url(forResource: nil, withExtension: ".plist") else { Issue.record("\(layout)"); return }
                #expect(url.pathExtension == "plist", "\(layout)")
            }
        }
    }

    /// With no name and no type, or with empty ones, the lookup of one resource finds nothing, even if the bundle has resources.
    @Test
    func nilAndEmptyArguments() throws {
        for layout in BundleTestLayout.supported {
            try layout.bundle {
                PlainTextFile("Test.plist")
                PlainTextFile("Test.txt")
            }.test(folderName: layout.bundleName) { bundle in
                for name in [nil, ""] as [String?] {
                    for type in [nil, ""] as [String?] {
                        let what = "name: \(name ?? "nil"), type: \(type ?? "nil")"
                        #expect(bundle.url(forResource: name, withExtension: type) == nil, "\(what) \(layout)")
                        #expect(bundle.url(forResource: name, withExtension: type, subdirectory: nil) == nil, "\(what) \(layout)")
                        #expect(bundle.url(forResource: name, withExtension: type, subdirectory: "") == nil, "\(what) \(layout)")
                        #expect(bundle.url(forResource: name, withExtension: type, subdirectory: nil, localization: nil) == nil, "\(what) \(layout)")
                        #expect(bundle.url(forResource: name, withExtension: type, subdirectory: nil, localization: "en") == nil, "\(what) \(layout)")
                        #expect(Bundle.url(forResource: name, withExtension: type, subdirectory: nil, in: bundle.bundleURL) == nil, "\(what) \(layout)")
                    }
                }
            }
        }
    }

    @Test
    func directoryResource() throws {
        for layout in BundleTestLayout.supported {
            try layout.bundle {
                LProj("en") {
                    PlainTextFile("a.txt")
                }
            }.test(folderName: layout.bundleName) { bundle in
                guard let url = bundle.url(forResource: "en.lproj", withExtension: nil) else { Issue.record("\(layout)"); return }
                #expect(url.hasDirectoryPath, "\(layout)")
                #expect(url.lastPathComponent == "en.lproj", "\(layout)")
            }
        }
    }

    /// A name that is a directory, with or without a trailing slash, is not a resource of a type.
    @Test
    func resourceIsDirectory() throws {
        for layout in BundleTestLayout.supported {
            try layout.bundle(playgroundResources).test(folderName: layout.bundleName) { bundle in
                #expect(bundle.url(forResource: "textFiles/", withExtension: "txt") == nil, "\(layout)")
                #expect(bundle.url(forResource: "textFiles", withExtension: "txt") == nil, "\(layout)")
            }
        }
    }

    // MARK: Subdirectories and localizations

    /// Files are searched at the top level before they are searched in a localization, and a subdirectory limits the search to that directory.
    @Test
    func orderOfFilesInManyDirectories() throws {
        for layout in BundleTestLayout.supported {
            try layout.bundle(playgroundResources).test(folderName: layout.bundleName) { bundle in
                // The top level takes precedence over English.lproj.
                guard let topLevel = bundle.url(forResource: "s", withExtension: "txt") else { Issue.record("\(layout)"); return }
                #expect(!topLevel.fileSystemPath().contains("English.lproj"), "\(layout)")

                // This only exists in textFiles/Spanish.lproj, and a localization in a subdirectory is not searched.
                #expect(bundle.url(forResource: "s", withExtension: "txt", subdirectory: "textFiles") == nil, "\(layout)")

                guard let english = bundle.url(forResource: "s", withExtension: "txt", subdirectory: "English.lproj") else { Issue.record("\(layout)"); return }
                #expect(english.fileSystemPath().contains("English.lproj"), "\(layout)")
            }
        }
    }

    @Test
    func specifySubdirectoryAndLocalization() throws {
        for layout in BundleTestLayout.supported {
            try layout.bundle {
                LProj("English") {
                    PlainTextFile("foo1_outside.txt")
                    ResourceSubdirectory("subdir")
                    PlainTextFile("subdir/foo1.txt")
                    PlainTextFile("subdir/foo2.txt")
                    PlainTextFile("subdir/foo3.txt")
                }
                LProj("Spanish") {
                    PlainTextFile("foo1_outside.txt")
                    ResourceSubdirectory("subdir")
                    PlainTextFile("subdir/foo1.txt")
                    PlainTextFile("subdir/foo2.txt")
                    PlainTextFile("subdir/foo3.txt")
                }
            }.test(folderName: layout.bundleName) { bundle in
                guard let spanish = bundle.url(forResource: "foo1", withExtension: "txt", subdirectory: "subdir", localization: "Spanish") else { Issue.record("\(layout)"); return }
                #expect(spanish.fileSystemPath().hasSuffix("Spanish.lproj/subdir/foo1.txt"), "\(layout)")

                guard let english = bundle.url(forResource: "foo1", withExtension: "txt", subdirectory: "subdir", localization: "English") else { Issue.record("\(layout)"); return }
                #expect(english.fileSystemPath().hasSuffix("English.lproj/subdir/foo1.txt"), "\(layout)")
            }
        }
    }

    /// A name can have directories in front of the file name, and they continue from the subdirectory.
    @Test
    func nameWithDirectoryComponents() throws {
        for layout in BundleTestLayout.supported {
            try layout.bundle {
                ResourceSubdirectory("subdir1/subdir2/subdir3")
                PlainTextFile("subdir1/subdir2/foo.txt")
                PlainTextFile("subdir1/subdir2/subdir3/bar.txt")
            }.test(folderName: layout.bundleName) { bundle in
                guard let withExtension = bundle.url(forResource: "subdir2/foo.txt", withExtension: nil, subdirectory: "subdir1") else { Issue.record("\(layout)"); return }
                #expect(withExtension.lastPathComponent == "foo.txt", "\(layout)")

                guard let splitExtension = bundle.url(forResource: "subdir2/foo", withExtension: "txt", subdirectory: "subdir1") else { Issue.record("\(layout)"); return }
                #expect(splitExtension.lastPathComponent == "foo.txt", "\(layout)")

                guard let deeper = bundle.url(forResource: "subdir3/bar", withExtension: "txt", subdirectory: "subdir1/subdir2") else { Issue.record("\(layout)"); return }
                #expect(deeper.lastPathComponent == "bar.txt", "\(layout)")

                guard let deepName = bundle.url(forResource: "subdir2/subdir3/bar.txt", withExtension: nil, subdirectory: "subdir1") else { Issue.record("\(layout)"); return }
                #expect(deepName.lastPathComponent == "bar.txt", "\(layout)")
            }
        }
    }

    /// The leading `/` of a subdirectory is ignored.
    @Test
    func subdirectoryWithLeadingSlash() throws {
        for layout in BundleTestLayout.supported {
            try layout.bundle(playgroundResources).test(folderName: layout.bundleName) { bundle in
                guard let url = bundle.url(forResource: "s", withExtension: "txt", subdirectory: "/textFiles/Spanish.lproj") else { Issue.record("\(layout)"); return }
                #expect(url.fileSystemPath().contains("/textFiles/Spanish.lproj/s"), "\(layout)")
            }
        }
    }

    /// Non-ASCII names in the file and in the subdirectory give the whole path back.
    @Test
    func resourcePathNotTruncated() throws {
        let lookups: [(name: String, subdirectory: String, expected: String)] = [
        (name: "Skändi ☃ pröjecti", subdirectory: "Skändi ☃ pröjecti", expected: "/Skändi ☃ pröjecti/Skändi ☃ pröjecti.txt"),
        (name: "Skändi ☃ pröjecti", subdirectory: "Skändi pröjecti", expected: "/Skändi pröjecti/Skändi ☃ pröjecti.txt"),
        (name: "Skändi pröjecti", subdirectory: "Skändi pröjecti", expected: "/Skändi pröjecti/Skändi pröjecti.txt"),
        (name: "Skandi projecti", subdirectory: "Skändi pröjecti", expected: "/Skändi pröjecti/Skandi projecti.txt"),
        (name: "Skandi projecti", subdirectory: "Skandi projecti", expected: "/Skandi projecti/Skandi projecti.txt"),
        ]
        for layout in BundleTestLayout.supported {
            for lookup in lookups {
                try layout.bundle(playgroundResources).test(folderName: layout.bundleName) { bundle in
                    guard let url = bundle.url(forResource: lookup.name, withExtension: "txt", subdirectory: lookup.subdirectory) else { Issue.record("\(layout) \(lookup.name)"); return }
                    #expect(url.fileSystemPath().contains(lookup.expected), "Path is \(url.fileSystemPath()) \(layout) \(lookup.name)")
                }
            }
        }
    }

    /// A bundle whose old-style resources are in `Resources` also finds a resource when the subdirectory is spelled starting at the bundle, with or without `Resources/` in front. A subdirectory that exists only outside `Resources` is searched from the bundle itself.
    @Test func oldStyleResourcesWithSubdirectory() throws {
        try BundleBuilder {
            InfoPlist(style: .resources, contents: ["CFBundleName" : "Old Style Subdirectory"])
            Resources(style: .oldStyle) {
                PlainTextFile("y.txt")
                ResourceSubdirectory("foo")
                PlainTextFile("foo/x.txt")
            }
            Resources(style: .directory("Other")) {
                PlainTextFile("z.txt")
            }
        }.test { bundle in
            let bundleName = bundle.bundleURL.lastPathComponent + "/"
            func relativePath(_ url: URL?) -> String? {
                guard let url else { return nil }
                let path = url.fileSystemPath()
                guard let range = path.firstRange(of: bundleName) else { return path }
                return String(path[range.upperBound...])
            }

            // In the resources directory
            #expect(relativePath(bundle.url(forResource: "x", withExtension: "txt", subdirectory: "foo")) == "Resources/foo/x.txt")
            #expect(relativePath(bundle.url(forResource: "y", withExtension: "txt", subdirectory: "Resources")) == "Resources/y.txt")

            // Spelled from the bundle, with the resources directory first
            #expect(relativePath(bundle.url(forResource: "x", withExtension: "txt", subdirectory: "Resources/foo")) == "Resources/foo/x.txt")
            #expect(relativePath(bundle.url(forResource: "x", withExtension: "txt", subdirectory: "Resources/foo/")) == "Resources/foo/x.txt")
            // The rest of the subdirectory still counts: y is not in foo.
            #expect(bundle.url(forResource: "y", withExtension: "txt", subdirectory: "Resources/foo") == nil)
            #expect(bundle.url(forResource: "y", withExtension: "txt", subdirectory: "Resources/nonexistent") == nil)

            // Outside the resources directory
            #expect(relativePath(bundle.url(forResource: "z", withExtension: "txt", subdirectory: "Other")) == "Other/z.txt")
            #expect(bundle.url(forResource: "z", withExtension: "txt", subdirectory: "foo") == nil)
        }
    }

    // MARK: Lists of resources

    /// The URLs of a list of resources are relative, and each one is only the name of the file.
    @Test
    func listedURLsAreFileNames() throws {
        for layout in BundleTestLayout.supported {
            try layout.bundle(playgroundResources).test(folderName: layout.bundleName) { bundle in
                guard let urls = bundle.urls(forResourcesWithExtension: nil, subdirectory: nil) else { Issue.record("\(layout)"); return }
                #expect(!urls.isEmpty, "\(layout)")
                for url in urls {
                    // A directory has one trailing slash, which is not a separator inside the name.
                    #expect(!url.relativeString.dropLast().contains("/"), "The relative path of \(url) should be only the file name \(layout)")
                }
            }
        }
    }

    // MARK: Localizations without files

    /// Listing all resources takes the files of the first localization that has any. An empty localization for the first language does not stop the search, and neither do the files in the resources directory itself.
    @Test func listingAllResourcesSearchesPastAnEmptyLocalization() throws {
        try BundleBuilder {
            InfoPlist {
                "CFBundleName" => "Empty Localization"
                // No user has this language, so it is the first language that the bundle searches.
                "CFBundleDevelopmentRegion" => "zz"
            }
            Resources {
                PlainTextFile("top.txt")
                ResourceSubdirectory("zz.lproj")
                LProj("Base") {
                    PlainTextFile("base.txt")
                }
            }
        }.test { bundle in
            let all = Set((bundle.urls(forResourcesWithExtension: nil, subdirectory: nil) ?? []).map(\.lastPathComponent))
            #expect(all.contains("top.txt"))
            #expect(all.contains("base.txt"))

            // A lookup with a type searches the localizations the same way.
            let text = Set((bundle.urls(forResourcesWithExtension: "txt", subdirectory: nil) ?? []).map(\.lastPathComponent))
            #expect(text == ["top.txt", "base.txt"])
        }
    }

    // MARK: Paths outside the bundle

    private static let escapes = ["../", "..", "/../", "/..", "./..", "././..", "../../../../../", "../../"]

    /// A subdirectory cannot go outside of the resources directory, in any spelling.
    @Test
    func accessOutsideOfBundle() throws {
        for layout in BundleTestLayout.supported {
            for escape in Self.escapes {
                try layout.bundle {
                    PlainTextFile("s.txt")
                    ResourceSubdirectory("fr.lproj")
                    PlainTextFile("fr.lproj/s.txt")
                    ResourceSubdirectory("subdir1")
                    PlainTextFile("subdir1/s.txt")
                }.test(folderName: layout.bundleName) { bundle in
                    #expect(bundle.url(forResource: "Layout", withExtension: "bundle", subdirectory: escape) == nil, "\(layout) \(escape)")
                    #expect(bundle.url(forResource: "s", withExtension: "txt", subdirectory: escape) == nil, "\(layout) \(escape)")
                    #expect(bundle.url(forResource: nil, withExtension: "txt", subdirectory: escape) == nil, "\(layout) \(escape)")
                    #expect(bundle.url(forResource: "s", withExtension: "txt", subdirectory: escape, localization: nil) == nil, "\(layout) \(escape)")
                    #expect((bundle.urls(forResourcesWithExtension: nil, subdirectory: escape) ?? []).isEmpty, "\(layout) \(escape)")
                    #expect((bundle.urls(forResourcesWithExtension: "txt", subdirectory: escape) ?? []).isEmpty, "\(layout) \(escape)")

                    // The static forms treat the URL as the directory with the resources in it.
                    guard let resourcesURL = bundle.resourceURL else { Issue.record("\(layout) \(escape)"); return }
                    let subdirectoryURL = resourcesURL.appending(path: "subdir1", directoryHint: .isDirectory)
                    #expect(Bundle.url(forResource: "s", withExtension: "txt", subdirectory: escape, in: subdirectoryURL) == nil, "\(layout) \(escape)")
                    #expect((Bundle.urls(forResourcesWithExtension: nil, subdirectory: escape, in: subdirectoryURL) ?? []).isEmpty, "\(layout) \(escape)")
                    #expect(Bundle.url(forResource: "s", withExtension: "txt", subdirectory: escape, in: bundle.bundleURL) == nil, "\(layout) \(escape)")
                    #expect((Bundle.urls(forResourcesWithExtension: "txt", subdirectory: escape, in: bundle.bundleURL) ?? []).isEmpty, "\(layout) \(escape)")

                    // A subdirectory that stays inside the resources directory still works.
                    guard let inLocalization = bundle.urls(forResourcesWithExtension: nil, subdirectory: "fr.lproj") else { Issue.record("\(layout) \(escape)"); return }
                    #expect(!inLocalization.isEmpty, "\(layout) \(escape)")
                }
            }
        }
    }

    /// The `Info.plist` of a bundle with a `Contents` directory is in the parent of the resources directory, and a path with `..` cannot reach it. Names that only contain two dots are ordinary names.
    @Test func relativePathsAndTheInfoPlist() throws {
        try BundleBuilder {
            InfoPlist {
                "CFBundleName" => "Relative Paths"
            }
            Resources {
                PlainTextFile("Test.plist")
                PlainTextFile("Test.txt")
                PlainTextFile("foo..bar")
                ResourceSubdirectory("foodir..bar")
                PlainTextFile("foodir..bar/foo")
            }
        }.test { bundle in
            // Info.plist is in Contents, which is the parent of the resources directory.
            #expect(bundle.url(forResource: "Info", withExtension: "plist", subdirectory: "../") == nil)
            #expect(bundle.url(forResource: "Info", withExtension: "plist", subdirectory: "../", localization: nil) == nil)
            #expect(Bundle.url(forResource: "Info", withExtension: "plist", subdirectory: "../", in: bundle.bundleURL) == nil)
            #expect((bundle.urls(forResourcesWithExtension: "plist", subdirectory: "../") ?? []).isEmpty)
            #expect(bundle.url(forResource: "passwd", withExtension: nil, subdirectory: "../../../../../../../../../../../../etc") == nil)

            // An empty subdirectory is the resources directory.
            let plist = try #require(bundle.url(forResource: "Test", withExtension: "plist", subdirectory: ""))
            #expect(plist.fileSystemPath().hasSuffix("/Test.plist"))
            let plistWithoutLocalization = try #require(bundle.url(forResource: "Test", withExtension: "plist", subdirectory: "", localization: nil))
            #expect(plistWithoutLocalization.fileSystemPath().hasSuffix("/Test.plist"))
            let plistFromClass = try #require(Bundle.url(forResource: "Test", withExtension: "plist", subdirectory: nil, in: bundle.bundleURL))
            #expect(plistFromClass.fileSystemPath().hasSuffix("/Test.plist"))

            let textFiles = try #require(bundle.urls(forResourcesWithExtension: "txt", subdirectory: ""))
            #expect(!textFiles.isEmpty)
            let textFilesFromClass = try #require(Bundle.urls(forResourcesWithExtension: "txt", subdirectory: nil, in: bundle.bundleURL))
            #expect(!textFilesFromClass.isEmpty)

            // Two dots in the middle of a name are not a path escape.
            let dots = try #require(bundle.url(forResource: "foo", withExtension: "..bar"))
            #expect(dots.fileSystemPath().hasSuffix("/foo..bar"))

            let dotsInDirectory = try #require(bundle.url(forResource: "foo", withExtension: nil, subdirectory: "foodir..bar"))
            #expect(dotsInDirectory.fileSystemPath().hasSuffix("/foodir..bar/foo"))
        }
    }

    /// The static lookup uses its URL as the directory with the resources in it. A `..` in the middle of that URL is part of the location of the directory, so the files that are found are those of the directory it names, and not the ones above or below it.
    @Test func staticLookupWithParentComponentInURL() throws {
        let fileManager = FileManager.default
        let tempURL = fileManager.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let middleURL = tempURL.appending(path: "Middle", directoryHint: .isDirectory)
        let innerURL = middleURL.appending(path: "Inner", directoryHint: .isDirectory)
        try fileManager.createDirectory(at: innerURL, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: tempURL) }

        try Data().write(to: tempURL.appending(path: "Outer.plist", directoryHint: .notDirectory))
        try Data().write(to: middleURL.appending(path: "Middle.plist", directoryHint: .notDirectory))
        try Data().write(to: innerURL.appending(path: "Inner.plist", directoryHint: .notDirectory))

        // The path of a directory URL ends with a slash. Two slashes before the ".." would make the ".." remove the empty component between them, as URL resolution does, and name Inner itself.
        var innerPath = innerURL.fileSystemPath()
        while innerPath.hasSuffix("/") { innerPath.removeLast() }
        let parentURL = URL(filePath: innerPath + "/../", directoryHint: .isDirectory)
        let parentURLs = try #require(Bundle.urls(forResourcesWithExtension: "plist", subdirectory: nil, in: parentURL))
        #expect(parentURLs.count == 1, "URLs: \(parentURLs)")

        let found = try #require(parentURLs.first)
        #expect(found.lastPathComponent == "Middle.plist")
        // The URL of a listed file is the directory URL with the file name. With a ".." in the directory URL it still names the file that was found.
        #expect(fileManager.fileExists(atPath: found.absoluteURL.fileSystemPath()), "URL: \(found.absoluteString)")

        let single = try #require(Bundle.url(forResource: "Middle", withExtension: "plist", subdirectory: nil, in: parentURL))
        #expect(single.lastPathComponent == "Middle.plist")
        #expect(Bundle.url(forResource: "Outer", withExtension: "plist", subdirectory: nil, in: parentURL) == nil)
        #expect(Bundle.url(forResource: "Inner", withExtension: "plist", subdirectory: nil, in: parentURL) == nil)
    }

    // MARK: Simple lookups from the Swift implementation

    @Test(.swiftBundleImplementation)
    func basicResourceLookup() throws {
        try BundleBuilder {
            Resources {
                PlainTextFile("test1.txt")
                PlainTextFile("test2.txt")
                PlainTextFile("test3.ttt")
            }
        }.testPath { path in
            let bundle = try #require(Bundle(path: path))
            let byFullName = try #require(bundle.url(forResource: "test1.txt", withExtension: nil))

            let uniqueBundle = try #require(uniqueBundleAt(path: path))
            let byNameAndExtension = try #require(uniqueBundle.url(forResource: "test1", withExtension: "txt", subdirectory: nil, localization: nil))

            #expect(resolvedPath(byFullName) == resolvedPath(byNameAndExtension))
        }
    }

    @Test(.swiftBundleImplementation)
    func resourceURLIsDirectory() throws {
        try BundleBuilder {
            InfoPlist {
                "CFBundleName" => "Resource URL"
            }
            Resources {
                PlainTextFile("test1.txt")
            }
        }.testPath { path in
            let bundle = try #require(Bundle(path: path))
            let resourceURL = try #require(bundle.resourceURL)
            #expect(resourceURL.hasDirectoryPath)

            // A URL made relative to the resources directory must resolve inside it
            let relative = try #require(URL(string: "test1.txt", relativeTo: resourceURL))
            let expected = try #require(bundle.url(forResource: "test1", withExtension: "txt"))
            #expect(relative.standardizedFileURL.fileSystemPath() == expected.standardizedFileURL.fileSystemPath())
        }
    }

    @Test(.swiftBundleImplementation)
    func directoryResourceInStaticLookups() throws {
        try BundleBuilder {
            InfoPlist {
                "CFBundleName" => "Directory Resource"
            }
            Resources {
                ResourceSubdirectory("Folder.dir")
            }
        }.testPath { path in
            let bundle = try #require(Bundle(path: path))
            let instanceURL = try #require(bundle.url(forResource: "Folder", withExtension: "dir"))
            #expect(pathWithoutTrailingSlash(instanceURL).hasSuffix("/Contents/Resources/Folder.dir"))
            #expect(instanceURL.hasDirectoryPath)

            // The static lookups give the same location as the instance lookups.
            let bundleURL = URL(filePath: path, directoryHint: .isDirectory)
            let classURL = try #require(Bundle.url(forResource: "Folder", withExtension: "dir", subdirectory: nil, in: bundleURL))
            #expect(pathWithoutTrailingSlash(classURL).hasSuffix("/Contents/Resources/Folder.dir"))
            #expect(classURL.hasDirectoryPath)

            let classURLs = try #require(Bundle.urls(forResourcesWithExtension: "dir", subdirectory: nil, in: bundleURL))
            #expect(classURLs.count == 1)
            #expect(classURLs.first?.lastPathComponent == "Folder.dir")
            #expect(classURLs.first?.hasDirectoryPath == true)
        }
    }

#if FOUNDATION_FRAMEWORK
    /// A lookup for one localization creates the cache of a table. A lookup of the default localization then adds the table in its mapped form, and another lookup after that must find the third key.
    @Test func stringsDictLookupsAfterLocalizationSpecificLookup() throws {
        try BundleBuilder {
            Resources {
                LProj("en") {
                    StringsDictTable("test") {
                        "key1" => "value1"
                        "key2" => "value2"
                        "key3" => "value3"
                    }
                }
            }
        }.test { bundle in
            #expect(String(localized: "key1", table: "test", bundle: bundle, localization: "en") == "value1")
            #expect(String(localized: "key2", table: "test", bundle: bundle) == "value2")
            #expect(String(localized: "key3", table: "test", bundle: bundle) == "value3")
        }
    }
#endif
}

// MARK: - Platform overrides

@Suite("Bundle Platform Overrides")
private struct BundlePlatformOverrideTests {
    /// The file that a lookup of `file.txt` gives in the bundle that has every variant, on each platform.
    private var expectedSimpleOverride: String {
#if os(visionOS)
        "file-visionos.txt"
#elseif os(iOS)
        // Different answers depending on the device
        "file-iphoneos~\(ProductAndPlatform.productName).txt"
#elseif os(watchOS)
        "file-watchos.txt"
#elseif os(tvOS)
        "file-tvos.txt"
#else
        // The bundle has no variant for this platform
        "file.txt"
#endif
    }

    @Test func simplePlatformOverrides() throws {
        try BundleBuilder {
            InfoPlist(style: .flat) {
                "CFBundleName" => "Simple Overrides"
            }
            Resources(style: .flat) {
                PlainTextFile("file.txt")
                PlainTextFile("file-watchos.txt")
                PlainTextFile("file-iphoneos.txt")
                PlainTextFile("file-tvos.txt")
                PlainTextFile("file-visionos.txt")
                PlainTextFile("file-iphoneos~iphone.txt")
                PlainTextFile("file-iphoneos~ipad.txt")
                PlainTextFile("file-iphoneos~ipod.txt")
            }
        }.test { bundle in
            try expectContents(of: bundle.url(forResource: "file", withExtension: "txt"), is: expectedSimpleOverride)
        }
    }

#if FOUNDATION_FRAMEWORK && (os(macOS) || os(visionOS))
    /// An app that runs as a compatible app takes the variants for the other product, and the variants for the platform come first.
    @Test func compatibleAppPlatformOverrides() throws {
        try BundleBuilder {
            Resources {
                PlainTextFile("test1")
                PlainTextFile("test1~ipad")

                // Should pick macOS or visionOS depending on platform
                PlainTextFile("test2-iphoneos~ipad")
                PlainTextFile("test2-macos~ipad")
                PlainTextFile("test2-visionos~ipad")
            }
        }.test(unique: true, options: [.asIfCompatibleApp]) { bundle in
            try expectContents(of: bundle.url(forResource: "test1", withExtension: nil), is: "test1~ipad")
#if os(macOS)
            try expectContents(of: bundle.url(forResource: "test2", withExtension: nil), is: "test2-macos~ipad")
            // Look up a file by exact file name
            try expectContents(of: bundle.url(forResource: "test1~ipad", withExtension: nil), is: "test1~ipad")
            try expectContents(of: bundle.url(forResource: "test2-macos~ipad", withExtension: nil), is: "test2-macos~ipad")
#endif
        }
    }
#endif

    /// The file for the platform wins over the plain file, in a subdirectory and in a localization. A top level file wins over a localization, and the subdirectory wins over a localization. The files with a product that this device does not have are never used, so this runs only where there are no products.
    @Test(.enabled(if: !ProductAndPlatform.platformName.isEmpty && ProductAndPlatform.productName.isEmpty, "Needs a platform name and no product name"))
    func resourceOverrideOrder() throws {
        let platform = ProductAndPlatform.platformName
        try BundleBuilder {
            Resources {
                LProj("en") {
                    PlainTextFile("a.txt", contents: "en.lproj/a.txt")
                    PlainTextFile("a-\(platform).txt", contents: "en.lproj/a-\(platform).txt")
                    PlainTextFile("a-\(platform)~ipad.txt", contents: "en.lproj/a-\(platform)~ipad.txt")

                    PlainTextFile("en-only.txt", contents: "en.lproj/en-only.txt")

                    // A more specific platform/product that exists only in an lproj
                    PlainTextFile("b-\(platform).txt", contents: "en.lproj/b-\(platform).txt")

                    ResourceSubdirectory("subdir")
                    PlainTextFile("subdir/a.txt", contents: "en.lproj/subdir/a.txt")
                    PlainTextFile("subdir/a-\(platform).txt", contents: "en.lproj/subdir/a-\(platform).txt")
                    PlainTextFile("subdir/a-\(platform)~ipad.txt", contents: "en.lproj/subdir/a-\(platform)~ipad.txt")
                }

                LProj("es") {
                    PlainTextFile("a.txt", contents: "es.lproj/a.txt")
                    PlainTextFile("a-\(platform).txt", contents: "es.lproj/a-\(platform).txt")
                    PlainTextFile("a-\(platform)~ipad.txt", contents: "es.lproj/a-\(platform)~ipad.txt")

                    PlainTextFile("es-only.txt", contents: "es.lproj/es-only.txt")

                    ResourceSubdirectory("subdir")
                    PlainTextFile("subdir/a.txt", contents: "es.lproj/subdir/a.txt")
                    PlainTextFile("subdir/a-\(platform).txt", contents: "es.lproj/subdir/a-\(platform).txt")
                    PlainTextFile("subdir/a-\(platform)~ipad.txt", contents: "es.lproj/subdir/a-\(platform)~ipad.txt")
                }

                ResourceSubdirectory("subdir")
                PlainTextFile("subdir/a.txt", contents: "subdir/a.txt")
                PlainTextFile("subdir/a-\(platform).txt", contents: "subdir/a-\(platform).txt")
                PlainTextFile("subdir/a-\(platform)~ipad.txt", contents: "subdir/a-\(platform)~ipad.txt")

                PlainTextFile("a.txt", contents: "a.txt")
                PlainTextFile("a-\(platform).txt", contents: "a-\(platform).txt")
                PlainTextFile("a-\(platform)~ipad.txt", contents: "a-\(platform)~ipad.txt")

                // A more specific platform/product exists only in an lproj
                PlainTextFile("b.txt", contents: "b.txt")
            }
        }.test(unique: true) { bundle in
            // Platform/product specific takes precedence over no-platform/no-product
            try expectContents(of: bundle.url(forResource: "a", withExtension: "txt"), is: "a-\(platform).txt")
            try expectContents(of: bundle.url(forResource: "a", withExtension: "txt", subdirectory: "subdir"), is: "subdir/a-\(platform).txt")

            // Subdir takes priority over localization
            try expectContents(of: bundle.url(forResource: "a", withExtension: "txt", subdirectory: "subdir", localization: "en"), is: "subdir/a-\(platform).txt")
            try expectContents(of: bundle.url(forResource: "a", withExtension: "txt", subdirectory: "subdir", localization: "es"), is: "subdir/a-\(platform).txt")

            try expectContents(of: bundle.url(forResource: "en-only", withExtension: "txt", subdirectory: nil, localization: "en"), is: "en.lproj/en-only.txt")
            try expectContents(of: bundle.url(forResource: "es-only", withExtension: "txt", subdirectory: nil, localization: "es"), is: "es.lproj/es-only.txt")

            // Even if we find a platform/product specific in an lproj, we still pick top level
            try expectContents(of: bundle.url(forResource: "b", withExtension: "txt"), is: "b.txt")
            try expectContents(of: bundle.url(forResource: "b", withExtension: "txt", subdirectory: nil, localization: "en"), is: "b.txt")

            // Use static lookups
            let url = bundle.bundleURL
            try expectContents(of: Bundle.url(forResource: "en-only", withExtension: "txt", subdirectory: nil, in: url), is: "en.lproj/en-only.txt")
        }
    }
}

// MARK: - Bundle creation

@Suite("Bundle Paths and Creation")
private struct BundlePathAndCreationTests {
    @Test(.swiftBundleImplementation)
    func bundleFromPath() throws {
        try BundleBuilder {
            InfoPlist {
                "Test" => "Value"
            }
        }.testPath { path in
            let bundle = try #require(uniqueBundleAt(path: path))
            #expect(layoutVersion(of: bundle) == .contentsResources)
        }

        try BundleBuilder {
            InfoPlist(style: .flat) {
                "Test" => "Value"
            }
        }.testPath { path in
            let bundle = try #require(uniqueBundleAt(path: path))
            #expect(layoutVersion(of: bundle) == .flat)
        }
    }

    /// `bundlePath` and the resource locations derived from it never carry a doubled separator, and the path has no trailing slash, however the bundle was asked for.
    @Test
    func bundlePathHasNoTrailingSlash() throws {
        for layout in BundleTestLayout.supported {
            try layout.bundle {
                PlainTextFile("myFile.txt")
            }.testPath(folderName: layout.bundleName) { path in
                // Precondition on the test fixture itself.
                #expect(!path.hasSuffix("/"), "\(layout)")

                let expectedResourcePath = layout.relativeResourceDirectory().isEmpty ? path : path + "/" + layout.relativeResourceDirectory()

                // The paths are compared with symbolic links resolved. A wrapper bundle reports its resources directory resolved, and its resource files through the WrappedBundle link, and both name the same place.
                func resolvedWithoutTrailingSlash(_ url: URL) -> String {
                    var resolved = resolvedPath(url)
                    while resolved.count > 1 && resolved.hasSuffix("/") {
                        resolved.removeLast()
                    }
                    return resolved
                }
                let expectedResolvedResourcePath = resolvedWithoutTrailingSlash(URL(filePath: expectedResourcePath, directoryHint: .isDirectory))
                let resolvedBundlePath = resolvedWithoutTrailingSlash(URL(filePath: path, directoryHint: .isDirectory))

                for (label, bundle) in [
                    ("path", Bundle(path: path)),
                    ("path with trailing slash", Bundle(path: path + "/")),
                    ("url", Bundle(url: URL(filePath: path, directoryHint: .isDirectory))),
                ] {
                    guard let bundle = bundle else { Issue.record("Could not create bundle from \(label) \(layout)"); continue }

                    #expect(!bundle.bundlePath.hasSuffix("/"), "bundlePath from \(label) must not end with a separator: \(bundle.bundlePath) \(layout)")
                    #expect(bundle.bundlePath == path, "bundlePath from \(label) does not match the requested path \(layout)")
                    #expect(pathWithoutTrailingSlash(bundle.bundleURL) == path, "bundleURL from \(label) does not match the requested path \(layout)")

                    guard let resourceURL = bundle.resourceURL else { Issue.record("No resourceURL from \(label) \(layout)"); continue }
                    let resourcePath = pathWithoutTrailingSlash(resourceURL)
                    #expect(!resourcePath.contains("//"), "The resource directory from \(label) contains a doubled separator: \(resourcePath) \(layout)")
                    #expect(resolvedWithoutTrailingSlash(resourceURL) == expectedResolvedResourcePath, "The resource directory from \(label) is somewhere else \(layout)")

                    guard let fileURL = bundle.url(forResource: "myFile", withExtension: "txt") else { Issue.record("No resource URL from \(label) \(layout)"); continue }
                    let filePath = fileURL.fileSystemPath()
                    #expect(!filePath.contains("//"), "Resource path from \(label) contains a doubled separator: \(filePath) \(layout)")
                    #expect(resolvedPath(fileURL) == expectedResolvedResourcePath + "/myFile.txt", "The resource from \(label) is somewhere else \(layout)")

                    // This directory does not exist on disk, which does not stop its location from being reported. A wrapper bundle may not report it.
                    let plugInsURL = bundle.builtInPlugInsURL
                    if !layout.isWrapper {
                        #expect(plugInsURL != nil, "No builtInPlugInsURL from \(label) \(layout)")
                    }
                    if let plugInsURL {
                        let plugInsPath = pathWithoutTrailingSlash(plugInsURL)
                        #expect(!plugInsPath.contains("//"), "builtInPlugInsURL from \(label) contains a doubled separator: \(plugInsPath) \(layout)")
                        #expect(resolvedWithoutTrailingSlash(plugInsURL).hasPrefix(resolvedBundlePath + "/"), "builtInPlugInsURL from \(label) is not inside the bundle: \(plugInsPath) \(layout)")
                    }
                }
            }
        }
    }

    /// Many tasks that ask for the bundle at one path at the same time all get the same instance.
    @Test func concurrentBundleCreation() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).bundle", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: url) }
        let path = url.fileSystemPath()

        let bundles = await withTaskGroup(of: Bundle?.self) { group in
            for _ in 0..<8 {
                group.addTask { Bundle(path: path) }
            }
            var results: [Bundle] = []
            var missing = 0
            for await bundle in group {
                if let bundle {
                    results.append(bundle)
                } else {
                    missing += 1
                }
            }
            #expect(missing == 0)
            return results
        }

        #expect(bundles.count == 8)
        let first = try #require(bundles.first)
        for bundle in bundles {
            #expect(bundle == first)
        }
        let after = try #require(Bundle(path: path))
        #expect(after == first)
    }
}
