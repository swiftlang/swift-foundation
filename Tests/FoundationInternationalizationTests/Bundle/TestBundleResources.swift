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

@Suite("Bundle Resources")
private struct BundleResourcesTests {
    @Test func allFiles() throws {
        try BundleBuilder {
            Resources {
                LProj("en") {
                    PlainTextFile("myFile.txt")
                    PlainTextFile("myFile2.txt")
                }
                LProj("fr") {
                    PlainTextFile("myFile.txt")
                }
                LProj("en_GB") {
                    PlainTextFile("myFile.txt")
                }
                PlainTextFile("myFile.txt")
                PlainTextFile("myFile3.txt")
            }
        }.test { bundle in
            let urlsOfTypeTxt = try #require(bundle.urls(forResourcesWithExtension: "txt", subdirectory: nil))
            // en.lproj/myFile.txt, en.lproj/myFile2.txt, myFile.txt, myFile3.txt
            #expect(urlsOfTypeTxt.count == 4)

            let allURLs = try #require(bundle.urls(forResourcesWithExtension: nil, subdirectory: nil))
            // en.lproj, fr.lproj, en_GB.lproj, myFile3.txt, myFile.txt, en.lproj/myFile.txt, en.lproj/myFile2.txt
            #expect(allURLs.count == 7)
        }
    }

    @Test func simpleBundleLayoutWithClassFunctions() throws {
        try BundleBuilder {
            Resources {
                PlainTextFile("myFile.txt")
                ResourceSubdirectory("sub")
                PlainTextFile("sub/myFile2.txt")
            }
        }.test { bundle in
            let myFile = try #require(bundle.url(forResource: "myFile", withExtension: "txt"))
            _ = try Data(contentsOf: myFile)

            let myFile2 = try #require(bundle.url(forResource: "myFile2", withExtension: "txt", subdirectory: "sub"))
            _ = try Data(contentsOf: myFile2)

            let bundleURL = bundle.bundleURL

            let myFileClass = try #require(Bundle.url(forResource: "myFile", withExtension: "txt", subdirectory: nil, in: bundleURL))
            _ = try Data(contentsOf: myFileClass)

            let myFile2Class = try #require(Bundle.url(forResource: "myFile2", withExtension: "txt", subdirectory: "sub", in: bundleURL))
            _ = try Data(contentsOf: myFile2Class)

            let allInSub = try #require(Bundle.urls(forResourcesWithExtension: "txt", subdirectory: "sub", in: bundleURL))
            #expect(allInSub.count == 1)

            let all = try #require(Bundle.urls(forResourcesWithExtension: "txt", subdirectory: nil, in: bundleURL))
            #expect(all.count == 1)
        }
    }

    // MARK: - Odd Bundle Layouts

    // In this case the directory has a "Contents" directory but it's not a contents/resources style. The directory "Resources" also exists and is where the resources actually are.
    // Yes, this pattern exists in real life. The expected result is an "old style Resources" bundle. (For a Framework)
    @Test func oldStyleResourcesWithContentsDir() throws {
        try BundleBuilder {
            // Called 'contents'
            Resources(style: .directory("Contents")) {
                ResourceSubdirectory("sub")
            }
            Resources(style: .directory("Resources")) {
                PlainTextFile("test1A")
            }
        }.test(unique: true, folderName: "test.framework") { bundle in
            let url = try #require(bundle.url(forResource: "test1A", withExtension: nil))
            let data = try Data(contentsOf: url)
            #expect(String(data: data, encoding: .utf8) == "test1A")
        }
    }

    // This API needs to return a value even if the directory isn't present on disk. It is unlike the others, in that it does actually stat the first choice and see if it's there.
    @Test func plugInURLEvenIfItIsntThere() throws {
        try BundleBuilder {
            Resources(style: .directory("Resources")) {
                PlainTextFile("test1A")
            }
        }.test(unique: true, folderName: "test.framework") { bundle in
            #expect(bundle.builtInPlugInsURL != nil)
        }
    }

    @Test func specificLocalizationResource() throws {
        try BundleBuilder {
            Resources {
                LProj("en") {
                    PlainTextFile("foo.txt")
                }
                LProj("uk") {
                    PlainTextFile("foo.txt")
                }
                LProj("other") {
                    PlainTextFile("bar.txt")
                }
                PlainTextFile("toplevelonly.txt")
            }
        }.test(unique: true) { bundle in
            // Usual lookup
            #expect(bundle.url(forResource: "foo", withExtension: "txt") != nil)

            // Looking for a localized resource but using no localization. Even if it exists in our normal path (see previous line), we will fail to find it because we do not look in en.lproj.
            #expect(bundle.url(forResource: "foo", withExtension: "txt", subdirectory: nil, localization: nil) == nil)

            // Looking for a unlocalized resource using a 'nil' localization.
            #expect(bundle.url(forResource: "toplevelonly", withExtension: "txt", subdirectory: nil, localization: nil) != nil)

            // Looking for a localized resource using a 'nil' localization but specifying the subdirectory manually.
            #expect(bundle.url(forResource: "foo", withExtension: "txt", subdirectory: "uk.lproj", localization: nil) != nil)

            // Looking for a localized resource using a 'nil' localization but specifying the subdirectory manually - default language.
            #expect(bundle.url(forResource: "foo", withExtension: "txt", subdirectory: "en.lproj", localization: nil) != nil)

            // Find a resource in a specific localization, one that is not in our normal search list
            #expect(bundle.url(forResource: "bar", withExtension: "txt", subdirectory: nil, localization: "other") != nil)

            // Ensure we do not find resources that have non-existent names
            #expect(bundle.url(forResource: "dne", withExtension: "txt", subdirectory: nil, localization: "other") == nil)

            // Ensure we do not find resources in lproj directories which we do not include in the default search
            #expect(bundle.url(forResource: "bar", withExtension: "txt") == nil)
        }
    }

    @Test func nonexistentLocalizations() throws {
        try BundleBuilder {
            Resources {
                LProj("en") {
                    PlainTextFile("a.txt", contents: "en.lproj/a.txt")
                }

                LProj("Base") {
                    PlainTextFile("b.txt", contents: "Base.lproj/b.txt")
                }

                // only exists at top level
                PlainTextFile("c.txt")
            }
        }.test(unique: true) { bundle in
            // Localization-specific lookups for a localization that does not exist - still returns the top level value
            let c = try #require(bundle.url(forResource: "c", withExtension: "txt", subdirectory: nil, localization: "doesnotexist"))
            #expect(try String(contentsOf: c, encoding: .utf8) == "c.txt")

            // Localization-specific lookups for a localization that does not exist - skips the base.lproj and returns nil
            #expect(bundle.url(forResource: "b", withExtension: "txt", subdirectory: nil, localization: "doesnotexist") == nil)
        }
    }

    // MARK: - URL forms

    /// Resources at the top level, in a subdirectory, and in a localization
    private var urlFormsBundle: BundleBuilder {
        BundleBuilder {
            InfoPlist {
                "CFBundleIdentifier" => "com.apple.foundation.test.urlForms"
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

    /// Checks the form that the lists of resources return: the file name, relative to the absolute URL of the directory that has the file in it.
    private func expectRelativeToItsDirectory(_ url: URL, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let base = try #require(url.baseURL, "\(url) has no base URL", sourceLocation: sourceLocation)
        #expect(base.baseURL == nil, "The base URL of \(url) is not absolute", sourceLocation: sourceLocation)
        #expect(url.relativeString == url.lastPathComponent, sourceLocation: sourceLocation)
        #expect(base.standardizedFileURL.path == url.deletingLastPathComponent().standardizedFileURL.path, sourceLocation: sourceLocation)
    }

    /// A lookup of one resource gives an absolute URL.
    @Test func urlForResourceIsAbsolute() throws {
        try urlFormsBundle.test { bundle in
            let url = try #require(bundle.url(forResource: "a", withExtension: "txt"))
            #expect(url.baseURL == nil)
            #expect(url.path.hasSuffix("/Contents/Resources/a.txt"))

            let inSubdirectory = try #require(bundle.url(forResource: "c", withExtension: "txt", subdirectory: "Sub"))
            #expect(inSubdirectory.baseURL == nil)
        }
    }

    /// A lookup of a list of resources gives each URL relative to the directory that has the file in it, including files in subdirectories and localizations.
    @Test func resourceListURLsAreRelativeToTheirDirectories() throws {
        try urlFormsBundle.test { bundle in
            let urls = try #require(bundle.urls(forResourcesWithExtension: "txt", subdirectory: nil))
            #expect(Set(urls.map(\.relativeString)) == ["a.txt", "loc.txt"])
            for url in urls {
                try expectRelativeToItsDirectory(url)
            }

            let inSubdirectory = try #require(bundle.urls(forResourcesWithExtension: "txt", subdirectory: "Sub"))
            #expect(inSubdirectory.map(\.relativeString) == ["c.txt"])
            try expectRelativeToItsDirectory(try #require(inSubdirectory.first))

            // The class method, which takes the location of a bundle
            let fromClass = try #require(Bundle.urls(forResourcesWithExtension: "txt", subdirectory: nil, in: bundle.bundleURL))
            #expect(Set(fromClass.map(\.relativeString)) == ["a.txt", "loc.txt"])
            for url in fromClass {
                try expectRelativeToItsDirectory(url)
            }

            // With no name, a lookup of one resource takes the first resource of the list, in the form of the list
            let first = try #require(bundle.url(forResource: nil, withExtension: "txt"))
            try expectRelativeToItsDirectory(first)
        }
    }

    /// The resources directory is relative to the bundle URL.
    @Test func resourceURLIsRelativeToBundleURL() throws {
        try urlFormsBundle.test { bundle in
            let resourceURL = try #require(bundle.resourceURL)
            #expect(resourceURL.relativeString == "Contents/Resources/")
            #expect(resourceURL.baseURL == bundle.bundleURL)
        }
    }

    /// An empty extension is the same as no extension: a list has every resource.
    @Test func emptyExtensionIsTheSameAsNone() throws {
        try urlFormsBundle.test { bundle in
            let all = try #require(bundle.urls(forResourcesWithExtension: nil, subdirectory: nil))
            let empty = try #require(bundle.urls(forResourcesWithExtension: "", subdirectory: nil))
            #expect(!all.isEmpty)
            #expect(Set(empty.map(\.absoluteString)) == Set(all.map(\.absoluteString)))
        }
    }

    // MARK: - Uniquing

    /// A bundle is uniqued by path, and the presence or absence of a trailing slash must not change which instance you get.
    @Test(arguments: BundleTestLayout.supported)
    func bundleUniquingIgnoresTrailingSlash(layout: BundleTestLayout) throws {
        try BundleBuilder(layout: layout, infoPlist: ["CFBundleIdentifier" : "com.apple.foundation.tests.pathnormalization.\(UUID().uuidString)"]) {
            PlainTextFile("myFile.txt")
        }.testPath(folderName: layout.bundleName) { path in
            let byPath = try #require(Bundle(path: path))
            let byPathWithSlash = try #require(Bundle(path: path + "/"))
            let byURL = try #require(Bundle(url: URL(filePath: path, directoryHint: .isDirectory)))
            let byURLWithoutDirectoryHint = try #require(Bundle(url: URL(filePath: path, directoryHint: .notDirectory)))

            #expect(byPath == byPathWithSlash, "Bundle(path:) is not uniqued across a trailing slash")
            #expect(byPath == byURL, "Bundle(path:) and Bundle(url:) returned different instances")
            #expect(byPath == byURLWithoutDirectoryHint, "Bundle(url:) is not uniqued across a directory hint")
        }
    }

    // MARK: - Info.plist

    @Test func infoPlistBadIdentifiers() throws {
        try BundleBuilder {
            InfoPlist {
                "CFBundleIdentifier" => 42
            }
        }.test(unique: true) { bundle in
            #expect(bundle.bundleIdentifier == nil)
        }
    }

    @Test func infoPlistBools() {
        #expect(_generouslyInterpretedInfoDictionaryBoolean(true))
        #expect(_generouslyInterpretedInfoDictionaryBoolean("true"))
        #expect(_generouslyInterpretedInfoDictionaryBoolean("tRUe"))
        #expect(_generouslyInterpretedInfoDictionaryBoolean("YES"))
        #expect(_generouslyInterpretedInfoDictionaryBoolean("YeS"))
        #expect(_generouslyInterpretedInfoDictionaryBoolean(1))
        #expect(_generouslyInterpretedInfoDictionaryBoolean(1.1))

        #expect(!_generouslyInterpretedInfoDictionaryBoolean(false))
        #expect(!_generouslyInterpretedInfoDictionaryBoolean("false"))
        #expect(!_generouslyInterpretedInfoDictionaryBoolean("fAlSe"))
        #expect(!_generouslyInterpretedInfoDictionaryBoolean("no"))
        #expect(!_generouslyInterpretedInfoDictionaryBoolean("NO"))
        #expect(!_generouslyInterpretedInfoDictionaryBoolean("NOD"))
        #expect(!_generouslyInterpretedInfoDictionaryBoolean(0))
        #expect(!_generouslyInterpretedInfoDictionaryBoolean(0.0))

        #expect(!_generouslyInterpretedInfoDictionaryBoolean(Date.now))
    }
}
