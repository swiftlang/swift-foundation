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
internal import _ForSwiftFoundation
#elseif canImport(FoundationInternationalization)
@testable import FoundationEssentials
@testable import FoundationInternationalization
#endif // FOUNDATION_FRAMEWORK

/// The layouts that the tests can build on this platform. A wrapper bundle needs a symbolic link.
private let directoryLayouts: [BundleTestLayout] = {
#if os(Windows)
    BundleTestLayout.allCases.filter { !$0.isWrapper }
#else
    BundleTestLayout.allCases
#endif
}()

private func withoutTrailingSlashes(_ path: String) -> String {
    var result = path
    while result.count > 1 && result.hasSuffix("/") {
        result.removeLast()
    }
    return result
}

/// The path of `url` with symbolic links resolved and without a trailing slash.
private func resolvedPath(_ url: URL) -> String {
    withoutTrailingSlashes(url.absoluteURL.resolvingSymlinksInPath().fileSystemPath())
}

/// The path of `url` relative to the bundle directory `base`, with symbolic links resolved. It is empty for the bundle directory itself.
private func relativePath(_ url: URL, to base: URL) -> String {
    let basePath = resolvedPath(base)
    let path = resolvedPath(url)
    if path == basePath {
        return ""
    }
    return path.hasPrefix(basePath + "/") ? String(path.dropFirst(basePath.count + 1)) : path
}

/// Where a bundle with a layout reports its directories, relative to the bundle directory.
/// True if `supportFilesURL(of:)` can be used. In the framework, the property is implemented by the Swift implementation of Bundle only. `cfDirectoryURLs` checks the same directory with either implementation.
private var supportFilesAccessorAvailable: Bool {
#if FOUNDATION_FRAMEWORK
    swiftBundleImplementationEnabled
#else
    true
#endif
}

/// The support files directory of `bundle`. It has no public accessor.
private func supportFilesURL(of bundle: Bundle) -> URL? {
#if FOUNDATION_FRAMEWORK
    bundle._supportFilesDirectoryURL
#else
    bundle.inner.supportFilesDirectoryURL
#endif
}

private struct ExpectedDirectories {
    /// The support files directory. An empty string is the bundle directory itself.
    var supportFiles: String
    /// The resources directory. An empty string is the bundle directory itself.
    var resources: String
    /// The directory that holds `Frameworks`, `SharedFrameworks`, `SharedSupport` and `PlugIns`, with a trailing slash if it is not the bundle directory. It is `nil` if a wrapper bundle does not report those directories.
    var prefix: String?

    init(layout: BundleTestLayout) {
        switch layout {
        case .flat:
            supportFiles = ""
            resources = ""
            prefix = ""
        case .oldStyleResources:
            supportFiles = ""
            resources = "Resources"
            prefix = ""
        case .supportFiles:
            supportFiles = "Support Files"
            resources = "Support Files/Resources"
            prefix = "Support Files/"
        case .contentsResources:
            supportFiles = "Contents"
            resources = "Contents/Resources"
            prefix = "Contents/"
        case .flatWrapper:
            supportFiles = "Wrapper/Wrapped.bundle"
            resources = "Wrapper/Wrapped.bundle"
            prefix = nil
        case .contentsResourcesWrapper:
            supportFiles = "Wrapper/Wrapped.bundle/Contents"
            resources = "Wrapper/Wrapped.bundle/Contents/Resources"
            prefix = nil
        }
    }

    func directory(_ name: String) -> String? {
        prefix.map { $0 + name }
    }
}

@Suite("Bundle Directory Accessors")
private struct BundleDirectoryAccessorTests {
    @Test(arguments: directoryLayouts)
    func directoryURLs(layout: BundleTestLayout) throws {
        let expected = ExpectedDirectories(layout: layout)
        try BundleBuilder(layout: layout, resources: [.plainTextFile(PlainTextFile("a.txt"))]).test(folderName: layout.bundleName) { bundle in
            let base = bundle.bundleURL
            #expect(bundle.bundleURL.hasDirectoryPath)
            #expect(relativePath(base, to: base) == "")

            if supportFilesAccessorAvailable {
                let supportFiles = try #require(supportFilesURL(of: bundle))
                #expect(relativePath(supportFiles, to: base) == expected.supportFiles)
            }

            let resources = try #require(bundle.resourceURL)
            #expect(relativePath(resources, to: base) == expected.resources)

            let directories: [(name: String, url: URL?)] = [
                ("Frameworks", bundle.privateFrameworksURL),
                ("SharedFrameworks", bundle.sharedFrameworksURL),
                ("SharedSupport", bundle.sharedSupportURL),
                ("PlugIns", bundle.builtInPlugInsURL),
            ]
            for (name, url) in directories {
                if let expectedPath = expected.directory(name) {
                    let url = try #require(url, "No URL for \(name)")
                    #expect(url.hasDirectoryPath, "The URL for \(name) is not a directory URL")
                    #expect(relativePath(url, to: base) == expectedPath, "Wrong URL for \(name)")
                } else {
                    #expect(url == nil, "The URL for \(name) is not nil")
                }
            }
        }
    }

    @Test(arguments: directoryLayouts)
    func directoryPaths(layout: BundleTestLayout) throws {
        let expected = ExpectedDirectories(layout: layout)
        try BundleBuilder(layout: layout, resources: [.plainTextFile(PlainTextFile("a.txt"))]).test(folderName: layout.bundleName) { bundle in
            let base = bundle.bundleURL
            #expect(bundle.bundlePath == withoutTrailingSlashes(base.fileSystemPath()))

            let resourcePath = try #require(bundle.resourcePath)
            #expect(!resourcePath.hasSuffix("/"))
            #expect(relativePath(URL(filePath: resourcePath, directoryHint: .isDirectory), to: base) == expected.resources)

            let directories: [(name: String, path: String?)] = [
                ("Frameworks", bundle.privateFrameworksPath),
                ("SharedFrameworks", bundle.sharedFrameworksPath),
                ("SharedSupport", bundle.sharedSupportPath),
                ("PlugIns", bundle.builtInPlugInsPath),
            ]
            for (name, path) in directories {
                if let expectedPath = expected.directory(name) {
                    let path = try #require(path, "No path for \(name)")
                    #expect(!path.hasSuffix("/"), "The path for \(name) ends with a separator: \(path)")
                    #expect(relativePath(URL(filePath: path, directoryHint: .isDirectory), to: base) == expectedPath, "Wrong path for \(name)")
                } else {
                    #expect(path == nil, "The path for \(name) is not nil")
                }
            }
        }
    }

#if FOUNDATION_FRAMEWORK
    /// The CoreFoundation functions give the same directories as the Foundation properties.
    @Test(arguments: directoryLayouts)
    func cfDirectoryURLs(layout: BundleTestLayout) throws {
        let expected = ExpectedDirectories(layout: layout)
        try BundleBuilder(layout: layout, resources: [.plainTextFile(PlainTextFile("a.txt"))]).test(folderName: layout.bundleName) { bundle in
            let base = bundle.bundleURL
            let cfBundle = try #require(CFBundleCreate(nil, base as CFURL))

            func url(_ copy: (CFBundle?) -> CFURL?) -> URL? {
                copy(cfBundle) as URL?
            }

            #expect(url(CFBundleCopyBundleURL).map { relativePath($0, to: base) } == "")
            #expect(url(CFBundleCopySupportFilesDirectoryURL).map { relativePath($0, to: base) } == expected.supportFiles)
            #expect(url(CFBundleCopyResourcesDirectoryURL).map { relativePath($0, to: base) } == expected.resources)

            let directories: [(name: String, url: URL?)] = [
                ("Frameworks", url(CFBundleCopyPrivateFrameworksURL)),
                ("SharedFrameworks", url(CFBundleCopySharedFrameworksURL)),
                ("SharedSupport", url(CFBundleCopySharedSupportURL)),
                ("PlugIns", url(CFBundleCopyBuiltInPlugInsURL)),
            ]
            for (name, url) in directories {
                if let expectedPath = expected.directory(name) {
                    let url = try #require(url, "No URL for \(name)")
                    #expect(relativePath(url, to: base) == expectedPath, "Wrong URL for \(name)")
                } else {
                    #expect(url == nil, "The URL for \(name) is not nil")
                }
            }
        }
    }
#endif // FOUNDATION_FRAMEWORK
}
