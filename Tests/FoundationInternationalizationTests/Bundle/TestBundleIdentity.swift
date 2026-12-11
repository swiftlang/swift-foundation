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
    "com.example.bundleidentity.\(name).\(UUID().uuidString)"
}

/// The path without trailing slashes, which is how a bundle reports its own path.
private func withoutTrailingSlashes(_ path: String) -> String {
    var result = path
    while result.count > 1 && result.hasSuffix("/") {
        result.removeLast()
    }
    return result
}

/// The path of `url` with symbolic links resolved and without a trailing slash.
private func resolvedBundlePath(_ url: URL) -> String {
    withoutTrailingSlashes(url.resolvingSymlinksInPath().fileSystemPath())
}

/// Builds a bundle in the Contents layout at `<temporary directory>/real/My.bundle`, with `<temporary directory>/link` as a symbolic link to `<temporary directory>/real`, and calls `body` with both spellings of the bundle path.
private func withSymlinkedBundle(identifier: String, _ body: (_ real: String, _ link: String) throws -> Void) throws {
    let fm = FileManager.default
    let temp = fm.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    let realDirectory = temp.appending(path: "real", directoryHint: .isDirectory)
    try fm.createDirectory(at: realDirectory, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: temp) }

    let bundleURL = realDirectory.appending(path: "My.bundle", directoryHint: .isDirectory)
    try BundleBuilder {
        InfoPlist {
            "CFBundleIdentifier" => identifier
        }
        Resources {
            PlainTextFile("myFile.txt")
        }
    }.build(at: bundleURL)

    let linkDirectory = temp.appending(path: "link", directoryHint: .isDirectory)
    try fm.createSymbolicLink(atPath: withoutTrailingSlashes(linkDirectory.fileSystemPath()), withDestinationPath: withoutTrailingSlashes(realDirectory.fileSystemPath()))

    let real = resolvedBundlePath(bundleURL)
    let link = withoutTrailingSlashes(linkDirectory.appending(path: "My.bundle", directoryHint: .isDirectory).fileSystemPath())
    // Precondition on the test fixture: the two paths really are different spellings.
    #expect(real != link)
    try body(real, link)
}

// MARK: - Identity

#if FOUNDATION_FRAMEWORK
/// A class that lives in this test bundle, for the lookups of a bundle by class.
private final class BundleIdentityClassAnchor {}
#endif

@Suite("Bundle Identity")
private struct BundleIdentityTests {
    /// `bundlePath` and the paths derived from it never carry a trailing slash, and never contain a doubled separator.
    @Test
    func bundlePathHasNoTrailingSlash() {
        for layout in BundleTestLayout.supported {
            do {
                try BundleBuilder(layout: layout, infoPlist: ["CFBundleIdentifier" : makeIdentifier("trailingslash")]) {
                    PlainTextFile("myFile.txt")
                }.testPath(folderName: layout.bundleName) { path in
                    // Precondition on the test fixture itself.
                    #expect(!path.hasSuffix("/"), "\(layout)")

                    let expectedResourcePath = layout.relativeResourceDirectory().isEmpty ? path : path + "/" + layout.relativeResourceDirectory()

                    // A wrapper bundle reports its resources directory with symbolic links resolved, its resource files through the WrappedBundle link, and has no framework, support or plug-in directories. The lookup tests cover those locations. The checks for trailing and doubled separators apply to every layout.
                    let checksLocation = !layout.isWrapper
                    func expectLocation(_ expectation: () throws -> Void) rethrows {
                        if checksLocation {
                            try expectation()
                        }
                    }

                    for (label, bundle) in [
                        ("path", Bundle(path: path)),
                        ("path with trailing slash", Bundle(path: path + "/")),
                        ("url", Bundle(url: URL(filePath: path, directoryHint: .isDirectory))),
                    ] {
                        let bundle = try #require(bundle, "Could not create bundle from \(label)")

                        #expect(!bundle.bundlePath.hasSuffix("/"), "bundlePath from \(label) must not end with a separator: \(bundle.bundlePath) (\(layout))")
                        #expect(bundle.bundlePath == path, "bundlePath from \(label) does not match the requested path (\(layout))")

                        let resourcePath = try #require(bundle.resourcePath, "No resourcePath from \(label)")
                        #expect(!resourcePath.hasSuffix("/"), "resourcePath from \(label) must not end with a separator: \(resourcePath) (\(layout))")
                        #expect(!resourcePath.contains("//"), "resourcePath from \(label) contains a doubled separator: \(resourcePath) (\(layout))")
                        expectLocation {
                            #expect(resourcePath == expectedResourcePath, "\(layout)")
                        }

                        let filePath = try #require(bundle.path(forResource: "myFile", ofType: "txt"), "No resource path from \(label)")
                        #expect(!filePath.contains("//"), "Resource path from \(label) contains a doubled separator: \(filePath) (\(layout))")
                        expectLocation {
                            #expect(filePath == expectedResourcePath + "/myFile.txt", "\(layout)")
                        }

                        // The remaining directory properties are built from directory URLs too, so they must be reported the same way. These directories do not exist on disk, which does not stop the paths from being reported.
                        for (property, directoryPath) in [
                            ("privateFrameworksPath", bundle.privateFrameworksPath),
                            ("sharedFrameworksPath", bundle.sharedFrameworksPath),
                            ("sharedSupportPath", bundle.sharedSupportPath),
                            ("builtInPlugInsPath", bundle.builtInPlugInsPath),
                        ] {
                            // A wrapper bundle has none of these
                            guard let directoryPath else {
                                expectLocation {
                                    #expect(Bool(false), "No \(property) from \(label) (\(layout))")
                                }
                                continue
                            }
                            #expect(!directoryPath.hasSuffix("/"), "\(property) from \(label) must not end with a separator: \(directoryPath) (\(layout))")
                            #expect(!directoryPath.contains("//"), "\(property) from \(label) contains a doubled separator: \(directoryPath) (\(layout))")
                            expectLocation {
                                #expect(directoryPath.hasPrefix(path + "/"), "\(property) from \(label) is not inside the bundle: \(directoryPath) (\(layout))")
                            }
                        }
                    }
                }
            } catch {
                Issue.record(error, "\(layout)")
            }
        }
    }

#if os(Windows)
    /// Windows accepts both `\` and `/` as separators. Every spelling of a bundle directory gives the same bundle, and `bundlePath` uses `/`, as the other path properties do.
    @Test func windowsSeparatorsGiveOneBundle() throws {
        let layout = BundleTestLayout.contentsResources
        try BundleBuilder(layout: layout, infoPlist: ["CFBundleIdentifier" : makeIdentifier("windowsseparators")]) {
            PlainTextFile("myFile.txt")
        }.testPath(folderName: layout.bundleName) { path in
            // Precondition on the test fixture: the path uses forward slashes
            #expect(!path.contains("\\"))
            let backslashes = path.replacing("/", with: "\\")

            // Create the bundle first from a spelling with backslashes, so that the stored path is made from that spelling
            let bundle = try #require(Bundle(path: backslashes + "\\"), "Could not create bundle from backslashes")
            #expect(bundle.bundlePath == path)

            for (label, spelling) in [
                ("backslashes", backslashes),
                ("forward slashes", path),
                ("trailing slash", path + "/"),
            ] {
                let other = try #require(Bundle(path: spelling), "Could not create bundle from \(label)")
                #expect(other == bundle, "Bundle from \(label) is not the same bundle")
                #expect(other.bundlePath == path, "bundlePath from \(label): \(other.bundlePath)")
            }
        }
    }
#endif

    @Test func mainBundlePathHasNoTrailingSlash() throws {
        let main = Bundle.main
        #expect(!main.bundlePath.hasSuffix("/"), "Bundle.main.bundlePath must not end with a separator: \(main.bundlePath)")

        // bundleURL is a directory URL, so it does carry a trailing slash. The two must otherwise agree.
        #expect(main.bundlePath == withoutTrailingSlashes(main.bundleURL.fileSystemPath()))

#if FOUNDATION_FRAMEWORK
        // A bundle looked up by class takes a different route through the cache, by the path of the loaded image instead of by a caller-supplied path.
        let byClass = Bundle(for: BundleIdentityClassAnchor.self)
        #expect(!byClass.bundlePath.hasSuffix("/"), "bundlePath from Bundle(for:) must not end with a separator: \(byClass.bundlePath)")
#endif
    }

    /// A bundle reached through a symlink is the same bundle as the one reached through its real path, and reports the real path.
    @Test(.enabled(if: !isWindows, "Creating a symbolic link needs a privilege on Windows"))
    func bundlePathResolvesSymlinks() throws {
        try withSymlinkedBundle(identifier: makeIdentifier("resolvesymlinks")) { real, link in
            let viaLink = try #require(Bundle(path: link))
            #expect(viaLink.bundlePath == real, "Bundle(path:) did not resolve symlinks in its argument")

            let viaRealPath = try #require(Bundle(path: real))
            #expect(viaLink == viaRealPath, "A bundle reached through a symlink is not the same bundle as the bundle reached through its real path")

            let resourceViaLink = try #require(viaLink.path(forResource: "myFile", ofType: "txt"))
            #expect(resourceViaLink == real + "/Contents/Resources/myFile.txt")
        }
    }

    @Test(.enabled(if: !isWindows, "Creating a symbolic link needs a privilege on Windows"))
    func symlinkedBundleIdentityCreatedViaLink() throws {
        let identifier = makeIdentifier("vialink")
        try withSymlinkedBundle(identifier: identifier) { real, link in
            let viaLink = try #require(Bundle(path: link))
            #expect(viaLink.bundlePath == real, "The bundle must resolve symlinks when it is created")
            #expect(viaLink.bundleIdentifier == identifier)

            let viaRealPath = try #require(Bundle(path: real))
            #expect(viaRealPath == viaLink, "A second bundle was created for the real path")
            #expect(viaRealPath.bundlePath == real)

            let viaIdentifier = try #require(Bundle(identifier: identifier))
            #expect(viaIdentifier == viaLink)
        }
    }

    @Test(.enabled(if: !isWindows, "Creating a symbolic link needs a privilege on Windows"))
    func symlinkedBundleIdentityCreatedViaRealPath() throws {
        let identifier = makeIdentifier("viarealpath")
        try withSymlinkedBundle(identifier: identifier) { real, link in
            let viaRealPath = try #require(Bundle(path: real))
            #expect(viaRealPath.bundlePath == real)
            #expect(viaRealPath.bundleIdentifier == identifier)

            let viaLink = try #require(Bundle(path: link))
            #expect(viaLink == viaRealPath, "A second bundle was created for the symlinked path")
            #expect(viaLink.bundlePath == real)

            let viaIdentifier = try #require(Bundle(identifier: identifier))
            #expect(viaIdentifier == viaRealPath)
        }
    }

    /// Two bundles can have one identifier. The one with the highest version number is the one that a lookup by identifier finds.
    @Test func loadingMultipleBundlesWithSameIdentifier() throws {
        let identifier = makeIdentifier("sameidentifier")
        try BundleBuilder {
            InfoPlist(style: .flat) {
                "CFBundleIdentifier" => identifier
                "CFBundleVersion" => "50"
                "TestKey" => 1
            }
        }.testPath { path1 in
            try BundleBuilder {
                InfoPlist(style: .flat) {
                    "CFBundleIdentifier" => identifier
                    "CFBundleVersion" => "55"
                    "TestKey" => 0
                }
            }.testPath { path2 in
                let bundle1 = try #require(Bundle(path: path1))
                let bundle2 = try #require(Bundle(path: path2))
                #expect(bundle1 != bundle2)

                let info1 = try #require(bundle1.infoDictionary)
                let info2 = try #require(bundle2.infoDictionary)
                #expect(info1["CFBundleVersion"] as? String == "50")
                #expect(info2["CFBundleVersion"] as? String == "55")

                let found = try #require(Bundle(identifier: identifier))
                #expect(found == bundle2)
            }
        }
    }
}

#if os(Windows)
private let isWindows = true
#else
private let isWindows = false
#endif

// MARK: - Lists

/// A class in the test image, for `Bundle(for:)`.
private final class BundleObjectIdentityAnchor {}

/// The initializers return the one object that the cache keeps for each bundle.
@Suite("Bundle Object Identity")
private struct BundleObjectIdentityTests {
    // The old implementation registers the identifier of a bundle only after something has read its Info.plist, so `Bundle(identifier:)` does not find a bundle that was only created by path. The Swift implementation registers it when it creates the bundle.
    @Test(.swiftBundleImplementation) func initializersReturnTheSameObject() throws {
        let identifier = makeIdentifier("sameobject")
        try BundleBuilder {
            InfoPlist {
                "CFBundleIdentifier" => identifier
            }
        }.testPath { path in
            let byPath = try #require(Bundle(path: path))
            let again = try #require(Bundle(path: path))
            let byURL = try #require(Bundle(url: URL(filePath: path, directoryHint: .isDirectory)))
            let byIdentifier = try #require(Bundle(identifier: identifier))
            #expect(again === byPath)
            #expect(byURL === byPath)
            #expect(byIdentifier === byPath)
        }
    }

    @Test func mainBundleIsOneObject() throws {
        #expect(Bundle.main === Bundle.main)
        let byPath = try #require(Bundle(path: Bundle.main.bundlePath))
        #expect(byPath === Bundle.main)
    }

    @Test func bundleForClassIsOneObject() {
        #expect(Bundle(for: BundleObjectIdentityAnchor.self) === Bundle(for: BundleObjectIdentityAnchor.self))
    }

    @Test func uniqueBundleIsANewObject() throws {
        try BundleBuilder {
            InfoPlist {
                "CFBundleIdentifier" => makeIdentifier("uniqueobject")
            }
        }.testPath { path in
            let shared = try #require(Bundle(path: path))
            let unique = try #require(makeUniqueBundle(at: URL(filePath: path, directoryHint: .isDirectory)))
            #expect(unique !== shared)
            #expect(unique != shared)
        }
    }
}

@Suite("Bundle Lists")
private struct BundleListsTests {
#if !canImport(Darwin)
#if os(Windows)
    private static let sharedLibraryCases: [(String, Bool)] = [
        ("Example.dll", true),
        ("EXAMPLE.DLL", true),
        ("Example.exe", false),
        ("Example", false),
    ]
#else
    private static let sharedLibraryCases: [(String, Bool)] = [
        ("libExample.so", true),
        ("libExample.so.2.3.4", true),
        ("Example.so", false),
        ("libExample.txt", false),
        ("Example", false),
    ]
#endif

    /// Off Apple platforms, a bundle is a framework if its executable is a shared library, and not if its executable is any other file.
    @Test(.swiftBundleImplementation, arguments: sharedLibraryCases)
    func sharedLibraryBundleIsAFramework(executableName: String, isFramework: Bool) throws {
        let identifier = "com.example.sharedLibrary.\(UUID().uuidString)"
        try BundleBuilder(layout: .flat, infoPlist: ["CFBundleIdentifier": identifier, "CFBundleExecutable": executableName], resources: [.plainTextFile(PlainTextFile(executableName))]).test { bundle in
            #expect(bundle.executableURL != nil, "The test needs a bundle with an executable")
            #expect(Bundle.allFrameworks.contains { $0 == bundle } == isFramework)
            #expect(Bundle.allBundles.contains { $0 == bundle } != isFramework)
        }
    }

#endif

    /// `allBundles` and `allFrameworks` are built from different sources than `Bundle(path:)` is, so they exercise a different creation path. Everything they contain must still be a properly formed bundle.
    @Test(.swiftBundleImplementation)
    func bundleListsAreWellFormed() throws {
#if FOUNDATION_FRAMEWORK
        // Make sure at least one framework has been discovered by class before asking for the lists.
        let foundation = Bundle(for: NSString.self)
#endif

        let allBundles = Bundle.allBundles
        let allFrameworks = Bundle.allFrameworks

        #expect(allBundles.contains { $0 == Bundle.main }, "allBundles must contain the main bundle")
        #expect(!allFrameworks.contains { $0 == Bundle.main }, "allFrameworks must not contain the main bundle")
#if FOUNDATION_FRAMEWORK
        #expect(allFrameworks.contains { $0 == foundation }, "allFrameworks must contain a framework found by Bundle(for:)")
#endif

        // The two lists are disjoint.
        for framework in allFrameworks {
            #expect(!allBundles.contains { $0 == framework }, "\(framework.bundlePath) is in both allBundles and allFrameworks")
        }

        for (label, list) in [("allBundles", allBundles), ("allFrameworks", allFrameworks)] {
            #expect(list.count == Set(list).count, "\(label) contains duplicate bundles")

            for bundle in list {
                let path = bundle.bundlePath
                #expect(!path.isEmpty, "A bundle in \(label) has an empty bundlePath")
                #expect(!path.hasSuffix("/"), "A bundle in \(label) has a trailing separator in its bundlePath: \(path)")
                #expect(!path.contains("//"), "A bundle in \(label) has a doubled separator in its bundlePath: \(path)")

                // A bundle in a list must still be the same bundle as a lookup by its own path.
                #expect(Bundle(path: path) == bundle, "A bundle in \(label) is not the same as Bundle(path:) for its own bundlePath: \(path)")
            }
        }
    }

    /// A bundle with no `CFBundleIdentifier` is still a bundle and shows up in the list of bundles.
    @Test(.swiftBundleImplementation)
    func bundleListsIncludeBundleWithoutIdentifier() throws {
        try BundleBuilder {
            InfoPlist {
                "CFBundlePackageType" => "BNDL"
            }
        }.testPath { path in
            let bundle = try #require(Bundle(path: path))
            #expect(bundle.bundleIdentifier == nil)
            #expect(Bundle.allBundles.contains { $0 == bundle }, "allBundles does not contain a bundle with no identifier")
        }
    }
}

// MARK: - Concurrency

/// A description of `bundle` for a failure message: its path and identifier, or nil.
private func describe(_ bundle: Bundle?) -> String {
    guard let bundle else { return "nil" }
    return "<\(bundle.bundlePath)> \(bundle.bundleIdentifier ?? "no identifier")"
}

@Suite("Bundle Concurrency", .swiftBundleImplementation)
private struct BundleConcurrencyTests {
    /// Creating and looking up the same bundles from several tasks must produce one bundle per path, and must not deadlock.
    @Test func concurrentBundleCreationAndLookup() async throws {
        let identifier = makeIdentifier("concurrentlookup")
        let path = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory).fileSystemPath()
        let url = URL(filePath: path, directoryHint: .isDirectory)
        try BundleBuilder {
            InfoPlist {
                "CFBundleIdentifier" => identifier
            }
        }.build(at: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let expected = try #require(Bundle(path: path))

        // Each task returns the first check that failed, or nil if all checks passed
        let results = await withTaskGroup(of: String?.self) { group in
            group.addTask {
                for i in 0..<500 {
                    let byPath = Bundle(path: path)
                    if byPath != expected {
                        return "Bundle(path:) at iteration \(i) is \(describe(byPath)), expected \(describe(expected))"
                    }
                    let byPathWithSlash = Bundle(path: path + "/")
                    if byPathWithSlash != expected {
                        return "Bundle(path:) with a trailing slash at iteration \(i) is \(describe(byPathWithSlash)), expected \(describe(expected))"
                    }
                }
                return nil
            }

            group.addTask {
                for i in 0..<500 {
                    let main = Bundle.main
                    if main.bundlePath.isEmpty {
                        return "Bundle.main has an empty path at iteration \(i)"
                    }
                    if !Bundle.allBundles.contains(where: { $0 == main }) {
                        return "Bundle.allBundles does not contain the main bundle \(describe(main)) at iteration \(i)"
                    }
#if FOUNDATION_FRAMEWORK
                    for cls in [NSString.self, NSArray.self, NSDictionary.self, NSNumber.self] as [AnyClass] {
                        if Bundle(for: cls).bundlePath.isEmpty {
                            return "Bundle(for: \(cls)) has an empty path at iteration \(i)"
                        }
                    }
#endif
                }
                return nil
            }

            group.addTask {
                for i in 0..<500 {
                    let byIdentifier = Bundle(identifier: identifier)
                    if byIdentifier != expected {
                        return "Bundle(identifier:) at iteration \(i) is \(describe(byIdentifier)), expected \(describe(expected))"
                    }
                    // A bundle with no executable cannot be loaded, which is an error and not a crash.
                    _ = try? expected.loadAndReturnError()
                }
                return nil
            }

            var all: [String?] = []
            for await result in group {
                all.append(result)
            }
            return all
        }

        #expect(results.count == 3)
        let failures = results.compactMap { $0 }
        #expect(failures.isEmpty, "\(failures)")
    }

    /// Many tasks that create the same new bundles at the same time must all get one bundle per path. Bundle creation reads the bundle's files, so several tasks can build the same bundle at once, and all of them have to return the one that was added to the tables first.
    @Test func concurrentFirstTimeBundleCreation() async throws {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try fm.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: temp) }

        // The temporary directory is reached through a symlink on some platforms, so use the resolved path.
        let root = resolvedBundlePath(temp)

        let bundleCount = 8
        var paths: [String] = []
        var linkPaths: [String] = []
        for i in 0..<bundleCount {
            let path = root + "/Concurrent\(i).bundle"
            try BundleBuilder {
                InfoPlist {
                    "CFBundleIdentifier" => "com.example.bundleidentity.concurrentcreation\(i).\(UUID().uuidString)"
                }
            }.build(at: URL(filePath: path, directoryHint: .isDirectory))
            paths.append(path)

#if !os(Windows)
            // A link to the bundle must find the same bundle as the real path.
            let linkPath = root + "/Link\(i).bundle"
            try fm.createSymbolicLink(atPath: linkPath, withDestinationPath: path)
            linkPaths.append(linkPath)
#else
            linkPaths.append(path)
#endif
        }

        // Constant copies, for the concurrently running tasks
        let bundlePaths = paths
        let bundleLinkPaths = linkPaths

        let taskCount = 16
        let created = await withTaskGroup(of: [(index: Int, bundle: Bundle?)].self) { group in
            for task in 0..<taskCount {
                group.addTask {
                    var result: [(index: Int, bundle: Bundle?)] = []
                    for offset in 0..<bundleCount {
                        // Each task starts at a different bundle, and uses a different entry point, so that the first creation of each bundle races with the others.
                        let index = (task + offset) % bundleCount
                        let bundle = switch (task + offset) % 2 {
                        case 0: Bundle(path: bundlePaths[index])
                        default: Bundle(path: bundleLinkPaths[index])
                        }
                        result.append((index, bundle))
                    }
                    return result
                }
            }

            var all: [(index: Int, bundle: Bundle?)] = []
            for await result in group {
                all.append(contentsOf: result)
            }
            return all
        }

        #expect(created.count == taskCount * bundleCount)
        for index in 0..<bundleCount {
            let forIndex = created.filter { $0.index == index }.map(\.bundle)
            #expect(forIndex.count == taskCount)
            let first = try #require(forIndex.first ?? nil, "Could not create the bundle at \(paths[index])")
            for bundle in forIndex {
                #expect(bundle == first, "More than one bundle was created for \(paths[index])")
            }

            // A lookup after the race must find the same bundle.
            let after = try #require(Bundle(path: paths[index]))
            #expect(after == first, "A later lookup found a different bundle for \(paths[index])")
        }
    }

    /// Looking up an identifier that no bundle has runs the whole miss path of the lookup. Running it on many tasks at once, next to lookups that hit and to new bundle creation, must not deadlock and must give the right answers.
    @Test func concurrentIdentifierLookupMisses() async throws {
        // A new identifier for each run, so that no bundle from another test answers the lookup
        let identifier = makeIdentifier("identifierlookup")
        let missingIdentifier = makeIdentifier("no-such-bundle")
        let path = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory).fileSystemPath()
        let url = URL(filePath: path, directoryHint: .isDirectory)
        try BundleBuilder {
            InfoPlist {
                "CFBundleIdentifier" => identifier
            }
        }.build(at: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let existing = try #require(Bundle(path: path))

        // Each task returns a description of its failed check, or nil if the check passed
        let results = await withTaskGroup(of: String?.self) { group in
            for task in 0..<16 {
                group.addTask {
                    switch task % 3 {
                    case 0:
                        let missing = Bundle(identifier: missingIdentifier)
                        return missing == nil ? nil : "Task \(task): Bundle(identifier:) for a missing identifier is \(describe(missing))"
                    case 1:
                        let byIdentifier = Bundle(identifier: identifier)
                        return byIdentifier == existing ? nil : "Task \(task): Bundle(identifier:) is \(describe(byIdentifier)), expected \(describe(existing))"
                    default:
                        let byPath = Bundle(path: path)
                        return byPath?.bundleIdentifier == identifier ? nil : "Task \(task): Bundle(path:) is \(describe(byPath)), expected the identifier \(identifier)"
                    }
                }
            }

            var all: [String?] = []
            for await result in group {
                all.append(result)
            }
            return all
        }

        #expect(results.count == 16)
        let failures = results.compactMap { $0 }
        #expect(failures.isEmpty, "\(failures)")

        // The bundle created by path is found by its identifier afterwards
        let byIdentifier = try #require(Bundle(identifier: identifier))
        #expect(byIdentifier == existing)
    }
}
