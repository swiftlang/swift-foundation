//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2025 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//

#if canImport(FoundationEssentials)
import FoundationEssentials
#endif

#if canImport(os)
internal import os
#endif
#if targetEnvironment(exclaveKit)
// The dirent types are in an explicit submodule on ExclaveKit
internal import C.dirent
// On ExclaveKit, the non-variadic open and fcntl functions are SPI
@_spi(ENABLE_EXCLAVE_STORAGE) import C
#endif
#if canImport(System)
import System
#endif
enum BundleVersion : Equatable, CustomDebugStringConvertible {
    case oldStyleResources // old-style resources, version 0
    case oldStyleSupportFiles // obsolete, version 1
    case oldStyleSupportFilesNonLocalizedResources // alternate of version 1
    case contentsResources // modern, version 2
    case flat // modern, version 3
    case notABundle // main bundle only, version 4. Basically something that appears unbundled. Sometimes this is used to return `nil` from "looks like a bundle" API. Otherwise treated as `flat`.
    case contentsResourcesWrapper // wrapper bundle of `.contents`, version 12
    case flatWrapper // wrapper bundle of `.flat`, version 13
    
    // Most paths for 'wrapper' types have their symlinks resolved, and force-unwrapped. This matches the behavior of the previous CFBundle code.
    
    var debugDescription: String {
        switch self {
        case .oldStyleResources: "oldStyleResources"
        case .oldStyleSupportFiles: "oldStyleSupportFiles"
        case .oldStyleSupportFilesNonLocalizedResources: "oldStyleSupportFilesNonLocalizedResources"
        case .contentsResources: "contentsResources"
        case .flat: "flat"
        case .notABundle: "notABundle"
        case .contentsResourcesWrapper: "contentsResourcesWrapper"
        case .flatWrapper: "flatWrapper"
        }
    }
    
    // TODO: PERF: Would like these to be singletons, but using a span of that results in a lifetime error
    
    static var resourcesUTF8: [UInt8] {
        [82, 101, 115, 111, 117, 114, 99, 101, 115] // "Resources"
    }
    
    static var resourcesSlashUTF8: [UInt8] {
        [82, 101, 115, 111, 117, 114, 99, 101, 115, 47] // "Resources/"
    }
    
    static var contentsUTF8: [UInt8] {
        [67, 111, 110, 116, 101, 110, 116, 115] // "Contents"
    }
    
    static var supportFilesUTF8: [UInt8] {
        [83, 117, 112, 112, 111, 114, 116, 32, 70, 105, 108, 101, 115] // "Support Files"
    }
    
    static var wrapperUTF8: [UInt8] {
        [87, 114, 97, 112, 112, 101, 114] // "Wrapper"
    }
    
    static var wrappedBundleUTF8: [UInt8] {
        [87, 114, 97, 112, 112, 101, 100, 66, 117, 110, 100, 108, 101] // "WrappedBundle"
    }
    
    init(url: URL, basePathEntries: borrowing UniqueArray<BundleQueryTable.FileEntry>) {
        let hasFrameworkSuffix = url.pathExtension == "framework"
        
        var foundResources = false
        var foundSupportFiles2 = false
        var foundSupportFiles1 = false
        var foundAppWrapperLink = false
        var foundAppWrapperDirectory = false
        var foundUnknown = false
        
        // Fetch these once, use the span every time
        let resourcesUTF8 = Self.resourcesUTF8
        let contentsUTF8 = Self.contentsUTF8
        let supportFilesUTF8 = Self.supportFilesUTF8
        let wrapperUTF8 = Self.wrapperUTF8
        let wrappedBundleUTF8 = Self.wrappedBundleUTF8
        
        for i in 0..<basePathEntries.count {
            let entryIsDirectory = basePathEntries[i].isDirectory
            let entryIsLink = basePathEntries[i].isLink
            let entryIsUnknown = basePathEntries[i].isUnknown
            
            func fasterCompare(_ fileName: Span<UInt8>, to span: Span<UInt8>, caseInsensitive: String? = nil) -> Bool {
                guard fileName.count == span.count else {
                    // Not it
                    return false
                }
                
                if fileName.contentsEqual(to: span) {
                    // Exact match
                    return true
                }
                
                guard let caseInsensitive else {
                    return false
                }
                
                // Try slow comparison; case-insensitive search for compatibility reasons
                guard let fileNameString = try? String(copying: UTF8Span(validating: fileName)) else {
                    return false
                }
                
                return fileNameString.compare(caseInsensitive, options: .caseInsensitive) == .orderedSame
            }
            
            // We're looking for a few different names, and also some info on if it's a directory or not.
            // We don't stop looking once we find one of the names. Otherwise we could run into the situation where we have both "Contents" and "Resources" in a framework, and we see Contents first but Resources is more important.
            if entryIsDirectory || entryIsLink {
                let entryFileName = basePathEntries[i].fileName
                if fasterCompare(entryFileName, to: resourcesUTF8.span, caseInsensitive: "Resources") {
                    foundResources = true
                } else if fasterCompare(entryFileName, to: contentsUTF8.span, caseInsensitive: "Contents") {
                    foundSupportFiles2 = true
                } else if fasterCompare(entryFileName, to: supportFilesUTF8.span, caseInsensitive: "Support Files") {
                    foundSupportFiles1 = true
                } else if fasterCompare(entryFileName, to: wrapperUTF8.span) {
                    // not a case-insensitive compare like the others
                    foundAppWrapperDirectory = true
                } else if entryIsLink && fasterCompare(entryFileName, to: wrappedBundleUTF8.span) {
                    // not a case-insensitive compare like the others
                    foundAppWrapperLink = true
                }
            } else if entryIsUnknown {
                // We'll have to do a more expensive check later; readdir couldn't tell us what the kind of a file was. This may mean that we are looking on a network directory.
                foundUnknown = true
            }
        }

        // If we are on a network mount (or FAT volume), we need to do an additional check to look for the symlink and directory for wrapped bundles. readdir will give us DT_UNKNOWN.
        if foundUnknown {
            // Look for wrapper directory
            if url.hasSubdirectoryWithStat("Wrapper") ?? false {
                foundAppWrapperDirectory = true
                
                // Look for wrapper link. Just verify something is there. We will verify it's linkiness later.
                let linkPath = url.appending(components: "WrappedBundle")
                
                foundAppWrapperLink = linkPath.bundleFileIsDirectory ?? false
                
                if foundAppWrapperDirectory && foundAppWrapperLink {
                    // Reset the unknown flag
                    foundUnknown = false
                }
            }
        }
        
        // Default answer is flat until proven otherwise
        var localVersion: BundleVersion = .flat
        
        if foundAppWrapperDirectory && foundAppWrapperLink {
#if !targetEnvironment(exclaveKit)
            // ExclaveKit does not support wrapped bundles (the `WrappedBundle` symbolic link), so such a bundle is treated as flat there.
            // Descend into the wrapper to find out what version it is
            let linkURL = url.appending(components: "WrappedBundle")
            
            var foundWrappedSupportFiles2 = false
            if let fsRep = FileSystemRepresentation(copying: linkURL) {
                let _ = directoryContents(at: fsRep.nullTerminatedSpan, sortBy: BundleQueryTable.FileEntry.compareByBaseName) { fsRepFileName, isDirectory, fileType, stop in
                    // Only contents and flat directories are supported as wrapped bundles
                    if fileType == BundleEntryType.directory || fileType == BundleEntryType.link {
                        if let fileName = try? UTF8Span(validating: fsRepFileName) {
                            let fileNameString = String(copying: fileName)
                            if fileNameString.compare("Contents", options: .caseInsensitive) == .orderedSame {
                                foundWrappedSupportFiles2 = true
                            }
                        }
                    }
                    
                    // We don't actually care about accumulating a result here
                    return nil
                }
            }
            
#if targetEnvironment(exclaveKit)
            // ExclaveKit has no FileManager, and does not support wrapped bundles
            let linkContents = ""
#else
            // An empty result (no link, or one that cannot be read) is handled as a link that is too short.
            let linkContents = (try? FileManager.default.destinationOfSymbolicLink(atPath: linkURL.fileSystemPath())) ?? ""
#endif
            
            if linkContents.count < 2 || linkContents.isAbsoluteBundlePath {
#if canImport(os)
                Logger(bundleResourceLog).error("`WrappedBundle` link too short or pointed outside bundle at \(url, privacy: .public)")
#endif
            } else {
                // Ensure that the extensions of the linked-to file and the bundle are the same
                let extensionOfWrapped = URL(filePath: linkContents, directoryHint: .isDirectory, relativeTo: url).pathExtension
                let extensionOfBundle = url.pathExtension
                            
                // 1. extension of bundle must match pointed-to
                let extensionCheckOk = extensionOfWrapped == extensionOfBundle
                
                if !extensionCheckOk {
#if canImport(os)
                    Logger(bundleResourceLog).error("Extensions of wrapped bundles did not match at \(url, privacy: .public)")
#endif
                }

                var subdirectoryCheckOk = false
                
                // 2. pointed-to must not traverse outside bundle
                // We check this by making sure that the path of the wrapper bundle is found at the start of the resolved symlink of the wrapped bundle. Also check for links to the same directory.
#if targetEnvironment(exclaveKit)
                // ExclaveKit cannot resolve links in a path, so it does not support wrapped bundles
                let resolvedWrappedBundlePath: String? = nil
                let resolvedBundlePath: String? = nil
#else
                let resolvedWrappedBundlePath = linkURL.fileSystemPath().resolvingSymlinksAndDotSegments
                let resolvedBundlePath = url.fileSystemPath().resolvingSymlinksAndDotSegments
#endif

                // The wrapped bundle must not be the bundle itself, and it must be inside the bundle. Compare the bytes of the paths, not the characters. The wrapped path must continue after a path separator, so that a sibling of the bundle with a longer name does not count as inside it.
                if let resolvedWrappedBundlePath, let resolvedBundlePath, !resolvedWrappedBundlePath.isEmpty && !resolvedBundlePath.isEmpty && !resolvedWrappedBundlePath.utf8.elementsEqual(resolvedBundlePath.utf8) {
                    let bundlePathWithSeparator = resolvedBundlePath.hasSuffix("/") ? resolvedBundlePath : resolvedBundlePath + "/"
                    if resolvedWrappedBundlePath.utf8.starts(with: bundlePathWithSeparator.utf8) {
                        subdirectoryCheckOk = true
                    }
                }
                
                if !subdirectoryCheckOk {
#if canImport(os)
                    Logger(bundleResourceLog).error("`WrappedBundle` link invalid or pointed outside bundle at \(url, privacy: .public)")
#endif
                }
                
                if extensionCheckOk && subdirectoryCheckOk {
                    if foundWrappedSupportFiles2 {
                        localVersion = .contentsResourcesWrapper
                    } else {
                        localVersion = .flatWrapper
                    }
                }
            }
#endif
        } else if hasFrameworkSuffix {
            // The order of these if statements is important - the Resources directory presence takes precedence over Contents, and so forth. The order for frameworks is different than other bundles for compatibility reasons.
            if foundResources {
                localVersion = .oldStyleResources
            } else if foundSupportFiles2 {
                localVersion = .contentsResources
            } else if foundSupportFiles1 {
                localVersion = .oldStyleSupportFiles
            }
        } else {
            // The order of these if statements is important - the Resources directory presence takes precedence over Contents, and so forth.
            if foundSupportFiles2 {
                localVersion = .contentsResources
            } else if foundResources {
                localVersion = .oldStyleResources;
            } else if (foundSupportFiles1) {
                localVersion = .oldStyleSupportFiles
            }
        }

#if (os(macOS) && !targetEnvironment(exclaveKit)) || os(Windows)
        // Do a more substantial check for the subdirectories that make up version 0/1/2 bundles. These are sometimes symlinks (like in Frameworks) and they would have been missed by our check above.
        // n.b. that the readdir above may return DT_UNKNOWN, for example, when the directory is on a network mount.
        if foundUnknown && localVersion == .flat {
            if hasFrameworkSuffix {
                if url.hasSubdirectoryWithStat("Resources") ?? false {
                    localVersion = .oldStyleResources
                } else if url.hasSubdirectoryWithStat("Contents") ?? false {
                    localVersion = .contentsResources
                } else if url.hasSubdirectoryWithStat("Support Files") ?? false {
                    localVersion = .oldStyleSupportFiles
                }
            } else {
                if url.hasSubdirectoryWithStat("Contents") ?? false {
                    localVersion = .contentsResources
                } else if url.hasSubdirectoryWithStat("Resources") ?? false {
                    localVersion = .oldStyleResources
                } else if url.hasSubdirectoryWithStat("Support Files") ?? false {
                    localVersion = .oldStyleSupportFiles
                }
            }
        }
#endif
        
        self = localVersion
    }
    
    func executableURL(at url: URL) -> URL? {
        switch self {
        case .oldStyleSupportFiles, .oldStyleSupportFilesNonLocalizedResources:
            URL(filePath: "Support Files/Executables", directoryHint: .isDirectory, relativeTo: url)
        case .contentsResources:
            URL(filePath: "Contents", directoryHint: .isDirectory, relativeTo: url)
        case .contentsResourcesWrapper:
            url.resolvingDirectory(withString: "WrappedBundle/Contents")
        case .flatWrapper:
            url.resolvingDirectory(withString: "WrappedBundle")
        case .oldStyleResources:
            // This is expected to be unused
            url
        case .flat, .notABundle:
#if !canImport(Darwin)
            // If the bundle URL is foo.resources, then the executable is at the same level as the .resources directory
            if url.pathExtension == "resources" {
                url.deletingLastPathComponent()
            } else {
                url
            }
#else
            url
#endif
        }
    }
    
    func supportFilesDirectoryURL(at url: URL) -> URL? {
        // prev. CFBundleCopySupportFilesDirectoryURL
        switch self {
        case .contentsResources:
            URL(filePath: "Contents", directoryHint: .isDirectory, relativeTo: url)
        case .contentsResourcesWrapper:
            url.resolvingDirectory(withString: "WrappedBundle/Contents")
        case .flat, .notABundle:
            url
        case .flatWrapper:
            url.resolvingDirectory(withString: "WrappedBundle")
        case .oldStyleResources:
            url
        case .oldStyleSupportFiles, .oldStyleSupportFilesNonLocalizedResources:
            URL(filePath: "Support Files", directoryHint: .isDirectory, relativeTo: url)
        }
    }
    
    func resourcesDirectoryURL(at url: URL) -> URL? {
        // prev. CFBundleCopyResourcesDirectoryURL
        let standAlonePart = relativeResourcesDirectory
        return switch self {
        case .contentsResourcesWrapper, .flatWrapper:
            // Resolve symlinks
            url.resolvingDirectory(withString: standAlonePart)
        default:
            if standAlonePart.isEmpty {
                url
            } else {
                // Relative to the bundle URL, for example "Contents/Resources/" with the bundle URL as its base. The resources directory URL must end in a slash, so that URLs made relative to it resolve inside it.
                URL(filePath: standAlonePart, directoryHint: .isDirectory, relativeTo: url)
            }
        }
    }
    
    /// Stand-alone part of the resources directory (does not include base path)
    var relativeResourcesDirectory: String {
        // prev. CFBundleCopyResourcesDirectoryURL
        switch self {
        case .oldStyleResources:
            "Resources"
        case .oldStyleSupportFiles:
            "Support Files/Resources"
        case .oldStyleSupportFilesNonLocalizedResources:
            "Support Files/Resources/Non-localized Resources"
        case .contentsResources:
            "Contents/Resources"
        case .contentsResourcesWrapper:
            "WrappedBundle/Contents/Resources"
        case .flatWrapper:
            "WrappedBundle"
        case .flat, .notABundle:
            ""
        }
    }
    
    /// The number of directories between the bundle and the resources directory. A resource name with ".." can go up this many levels from the resources directory and still be inside the bundle.
    var resourcesDirectoryDepth: Int {
        switch self {
        case .oldStyleResources: 1 // "Resources"
        case .oldStyleSupportFiles: 2 // "Support Files/Resources"
        case .oldStyleSupportFilesNonLocalizedResources: 3 // "Support Files/Resources/Non-localized Resources"
        case .contentsResources: 2 // "Contents/Resources"
        case .contentsResourcesWrapper: 3 // "WrappedBundle/Contents/Resources"
        case .flatWrapper: 1 // "WrappedBundle"
        case .flat, .notABundle: 0
        }
    }
    
    func infoPlistDirectoryURL(at url: URL) -> URL? {
        guard let relativeString = relativeInfoPlistDirectory(at: url) else {
            return nil
        }
        
        if relativeString.isEmpty {
            return url
        }
        
        return URL(filePath: relativeString, directoryHint: .isDirectory, relativeTo: url)
    }
    
    func relativeInfoPlistDirectory(at url: URL) -> String? {
        switch self {
        case .oldStyleResources:
            return "Resources"
        case .oldStyleSupportFiles, .oldStyleSupportFilesNonLocalizedResources:
            return "Support Files"
        case .contentsResources:
            return "Contents"
        case .contentsResourcesWrapper:
            return "WrappedBundle/Contents"
        case .flatWrapper:
            return "WrappedBundle"
        case .flat, .notABundle:
            // this test is necessary to exclude the case where a bundle is spuriously created from the innards of another bundle
            let last = url.lastPathComponent
            if last != "Support Files" || last == "Contents" || last == "Resources" {
                return ""
            } else {
                return nil
            }
        }

    }
        
    /// The receipt is a file, so the URL has no trailing slash. A main bundle that is not a bundle, such as a command-line tool, has no receipt.
    func appStoreReceiptURL(at url: URL) -> URL? {
        // prev. _CFBundleCopyAppStoreReceiptURLInDirectory
        switch self {
        case .oldStyleResources, .flat:
            URL(fileURLWithPath: "_MASReceipt/receipt", isDirectory: false, relativeTo: url)
        case .oldStyleSupportFiles, .oldStyleSupportFilesNonLocalizedResources:
            URL(fileURLWithPath: "Support Files/_MASReceipt/receipt", isDirectory: false, relativeTo: url)
        case .contentsResources:
            URL(fileURLWithPath: "Contents/_MASReceipt/receipt", isDirectory: false, relativeTo: url)
        case .contentsResourcesWrapper:
            URL(fileURLWithPath: "WrappedBundle/Contents/_MASReceipt/receipt", isDirectory: false, relativeTo: url)
        case .flatWrapper:
            URL(fileURLWithPath: "WrappedBundle/_MASReceipt/receipt", isDirectory: false, relativeTo: url)
        case .notABundle:
            nil
        }
    }
    
    func wrappedBundleURL(at url: URL) -> URL? {
        switch self {
        case .contentsResourcesWrapper, .flatWrapper:
            url.resolvingDirectory(withString: "WrappedBundle")
        case .oldStyleResources, .oldStyleSupportFiles, .oldStyleSupportFilesNonLocalizedResources, .contentsResources, .flat, .notABundle:
            nil
        }
    }
    
    func wrapperContainerURL(at url: URL) -> URL? {
        switch self {
        case .contentsResourcesWrapper, .flatWrapper:
            // This is a directory, not a symlink. Do not resolve the symlink.
            url.appending(components: "Wrapper")
        case .oldStyleResources, .oldStyleSupportFiles, .oldStyleSupportFilesNonLocalizedResources, .contentsResources, .flat, .notABundle:
            nil
        }
    }
    
    func privateFrameworksURL(at url: URL) -> URL? {
        // prev. CFBundleCopyPrivateFrameworksURL
        switch self {
        case .oldStyleSupportFiles, .oldStyleSupportFilesNonLocalizedResources:
            URL(fileURLWithPath: "Support Files/Frameworks", isDirectory: true, relativeTo: url)
        case .contentsResources:
            URL(fileURLWithPath: "Contents/Frameworks", isDirectory: true, relativeTo: url)
        case .contentsResourcesWrapper:
            url.resolvingDirectory(withString: "WrappedBundle/Contents/Frameworks")
        case .flatWrapper:
            url.resolvingDirectory(withString: "WrappedBundle/Frameworks")
        case .oldStyleResources, .flat, .notABundle:
            URL(fileURLWithPath: "Frameworks", isDirectory: true, relativeTo: url)
        }
    }
    
    func sharedFrameworksURL(at url: URL) -> URL? {
        // prev. CFBundleCopySharedFrameworksURL
        switch self {
        case .oldStyleSupportFiles, .oldStyleSupportFilesNonLocalizedResources:
            URL(fileURLWithPath: "Support Files/SharedFrameworks", isDirectory: true, relativeTo: url)
        case .contentsResources:
            URL(fileURLWithPath: "Contents/SharedFrameworks", isDirectory: true, relativeTo: url)
        case .contentsResourcesWrapper:
            url.resolvingDirectory(withString: "WrappedBundle/Contents/SharedFrameworks")
        case .flatWrapper:
            url.resolvingDirectory(withString: "WrappedBundle/SharedFrameworks")
        case .oldStyleResources, .flat, .notABundle:
            URL(fileURLWithPath: "SharedFrameworks", isDirectory: true, relativeTo: url)
        }
    }
    
    func sharedSupportURL(at url: URL) -> URL? {
        // prev. CFBundleCopySharedSupportURL
        switch self {
        case .oldStyleSupportFiles, .oldStyleSupportFilesNonLocalizedResources:
            URL(fileURLWithPath: "Support Files/SharedSupport", isDirectory: true, relativeTo: url)
        case .contentsResources:
            URL(fileURLWithPath: "Contents/SharedSupport", isDirectory: true, relativeTo: url)
        case .contentsResourcesWrapper:
            url.resolvingDirectory(withString: "WrappedBundle/Contents/SharedSupport")
        case .flatWrapper:
            url.resolvingDirectory(withString: "WrappedBundle/SharedSupport")
        case .oldStyleResources, .flat, .notABundle:
            URL(fileURLWithPath: "SharedSupport", isDirectory: true, relativeTo: url)
        }
    }
    
    func builtInPlugInsURL(at url: URL) -> URL? {
        // prev. CFBundleCopyBuiltInPlugInsURL
        let result = switch self {
        case .oldStyleSupportFiles, .oldStyleSupportFilesNonLocalizedResources:
            URL(fileURLWithPath: "Support Files/PlugIns", isDirectory: true, relativeTo: url)
        case .contentsResources:
            URL(fileURLWithPath: "Contents/PlugIns", isDirectory: true, relativeTo: url)
        case .contentsResourcesWrapper:
            url.resolvingDirectory(withString: "WrappedBundle/Contents/PlugIns")
        case .flatWrapper:
            url.resolvingDirectory(withString: "WrappedBundle/PlugIns")
        case .oldStyleResources, .flat, .notABundle:
            URL(fileURLWithPath: "PlugIns", isDirectory: true, relativeTo: url)
        }
        
        // Sort of unfortunate that this does I/O, but it is the existing behavior.
        if result?.exists ?? false {
            return result
        }
        
        // Fall back to alternate
        let alternateResult = switch self {
        case .oldStyleSupportFiles, .oldStyleSupportFilesNonLocalizedResources:
            URL(fileURLWithPath: "Support Files/PlugIns", isDirectory: true, relativeTo: url)
        case .contentsResources:
            URL(fileURLWithPath: "Contents/PlugIns", isDirectory: true, relativeTo: url)
        case .contentsResourcesWrapper:
            url.resolvingDirectory(withString: "WrappedBundle/Contents/Plug-ins")
        case .flatWrapper:
            url.resolvingDirectory(withString: "WrappedBundle/Plug-ins")
        case .oldStyleResources, .flat, .notABundle:
            URL(fileURLWithPath: "Plug-ins", isDirectory: true, relativeTo: url)
        }
        
        if alternateResult?.exists ?? false {
            return alternateResult
        }

        // Otherwise, return the result even though it doesn't exist (compatibility behavior)
        return result
    }
}
