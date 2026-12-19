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

#if canImport(Darwin)
import Darwin
#elseif canImport(Android)
@preconcurrency import Android
#elseif canImport(Glibc)
@preconcurrency import Glibc
#elseif canImport(Musl)
@preconcurrency import Musl
#elseif os(Windows)
import CRT
#elseif os(WASI)
@preconcurrency import WASILibc
#endif

#if os(Windows)
internal import WinSDK
#endif

#if FOUNDATION_FRAMEWORK
internal import _ForSwiftFoundation
#endif
#if canImport(os)
internal import os
#endif
#if FOUNDATION_FRAMEWORK
internal import MachO_Private.dyld
internal import Foundation_Private
#endif
#if !canImport(Darwin) && !targetEnvironment(exclaveKit)
internal import _FoundationCShims
#endif
#if canImport(System)
import System
#endif
#if targetEnvironment(exclaveKit)
// The dirent types are in an explicit submodule on ExclaveKit
internal import C.dirent
// On ExclaveKit, the non-variadic open and fcntl functions are SPI
@_spi(ENABLE_EXCLAVE_STORAGE) import C
#endif

// Note: about platform support
/*
                                     DYLD | DLFCN | DLL
  ---------------------------------+--------------------
  TARGET_OS_OSX                    |   1  |   1   |  0
  TARGET_OS_IPHONE                 |   1  |   1   |  0
  TARGET_OS_WIN32                  |   0  |   0   |  1
  TARGET_OS_LINUX || TARGET_OS_BSD |   0  |   1   |  0
  
  No other combinations are possible due to the #error for unspecified.
  
  In summary:
     * if dyld is supported, so is dlfcn. No need for nested #ifdefs here
     * on Linux, dlfcn is there but not dlyd. So independent checks for dlfcn are ok.
  
 In Swift:
 
 dyld:  #if canImport(Darwin)
 dlfcn: #if canImport(Darwin) || canImport(Glibc) || canImport(Musl) || canImport(Android) || targetEnvironment(exclaveKit)
 DLL:   #if os(Windows)
 none:  everything else (for example WASI has no dlopen, so code cannot be loaded)
 */

/// The values of `d_type` in a directory entry. Windows directory entries have no such field, so the enumeration there makes up values.
enum BundleEntryType {
#if os(Windows)
    static let unknown: UInt8 = 0
    static let directory: UInt8 = 4
    static let regular: UInt8 = 8
    static let link: UInt8 = 10
#elseif os(WASI)
    // wasi-libc defines these as function-like macros, which Swift cannot import
    static let unknown = _platform_shims_DT_UNKNOWN()
    static let directory = _platform_shims_DT_DIR()
    static let regular = _platform_shims_DT_REG()
    static let link = _platform_shims_DT_LNK()
#else
    static let unknown = UInt8(DT_UNKNOWN)
    static let directory = UInt8(DT_DIR)
    static let regular = UInt8(DT_REG)
    static let link = UInt8(DT_LNK)
#endif
}

// MARK: -

#if canImport(os)

internal let bundleResourceLog: OSLog = {
    OSLog(subsystem: "com.apple.CFBundle", category: "resources")
}()

internal let bundleLoadingLog: OSLog = {
    OSLog(subsystem: "com.apple.CFBundle", category: "loading")
}()

#if FOUNDATION_FRAMEWORK
internal let plugInLog: OSLog = {
    OSLog(subsystem: "com.apple.CFBundle", category: "plugIn")
}()
#endif

// Disabled by default, used for profiling bundle usage
internal let analysisLog: OSLog = {
    OSLog(subsystem: "com.apple.CFBundle", category: "analysis")
}()

#endif

// MARK: -

#if os(Windows)
/// A directory enumeration helper. The names are the UTF-8 encoding of the names of the entries, in the order that `compare` gives.
func directoryContents<T: ~Copyable>(at filePath: Span<UInt8>, additionalStatOnUnknown: Bool = false, sortBy compare: (borrowing T, borrowing T) throws -> ComparisonResult, _ closure: (Span<UInt8> /* name */, Bool /* isDirectory */, UInt8 /* fileType */, inout Bool /* stop */) -> T?) rethrows -> UniqueArray<T> {
    var result = UniqueArray<T>()
    // The callers pass a null-terminated path, which `opendir` needs on the other platforms. Leave the terminator out of the String: the sequence appends its search pattern to the path, and the Windows API stops reading the path at the first null.
    let hasTerminator = !filePath.isEmpty && filePath[filePath.count - 1] == 0
    let pathBytes = hasTerminator ? filePath.extracting(0..<(filePath.count - 1)) : filePath
    guard let pathSpan = try? UTF8Span(validating: pathBytes) else {
        return result
    }

    // The sequence leaves out "." and ".."
    for element in _Win32DirectoryContentsSequence(path: String(copying: pathSpan), appendSlashForDirectory: false) {
        let attributes = element.dwFileAttributes
        // FoundationEssentials has DWORD versions of these names too, so name the WinSDK ones explicitly
        let isDirectory = attributes & DWORD(WinSDK.FILE_ATTRIBUTE_DIRECTORY) != 0
        let isLink = attributes & DWORD(WinSDK.FILE_ATTRIBUTE_REPARSE_POINT) != 0
        let fileType = isLink ? BundleEntryType.link : (isDirectory ? BundleEntryType.directory : BundleEntryType.regular)

        let fileName = element.fileName
        let utf8 = fileName.utf8
        let name = utf8.span
        // As on the other platforms, skip AppleDouble files, whose names start with "._"
        if name.count > 1 && name[0] == UInt8(ascii: ".") && name[1] == UInt8(ascii: "_") {
            continue
        }
        var stop = false
        if let oneResult = closure(name, isDirectory, fileType, &stop) {
            try result.insertSorted(oneResult, by: compare)
        }

        if stop {
            break
        }
    }

    return result
}
#else
/// Calls `body` with the bytes of the name in `dent`, without the null terminator.
private func withDirentName<R>(_ dent: UnsafeMutablePointer<dirent>, _ body: (Span<UInt8>) throws -> R) rethrows -> R {
#if canImport(Darwin) || targetEnvironment(exclaveKit)
    let count = Int(dent.pointee.d_namlen)
    return try withUnsafeBytes(of: &dent.pointee.d_name) { name in
        try body(Span<UInt8>(viewing: name.bytes.extracting(0..<count)))
    }
#elseif os(WASI)
    // On WASI d_name is not a fixed-size array
    let name = _platform_shims_dirent_d_name(dent)
    return try body(Span<UInt8>(viewing: UnsafeRawBufferPointer(start: name, count: strlen(name)).bytes))
#else
    // d_namlen does not exist here, so find the end of the name
    return try withUnsafeBytes(of: &dent.pointee.d_name) { name in
        let count = name.firstIndex(of: 0) ?? name.count
        return try body(Span<UInt8>(viewing: name.bytes.extracting(0..<count)))
    }
#endif
}

/// A directory enumeration helper that does not eagerly create copies of the file names.
func directoryContents<T: ~Copyable>(at filePath: Span<UInt8>, additionalStatOnUnknown: Bool = false, sortBy compare: (borrowing T, borrowing T) throws -> ComparisonResult, _ closure: (Span<UInt8> /* name */, Bool /* isDirectory */, UInt8 /* fileType */, inout Bool /* stop */) -> T?) rethrows -> UniqueArray<T> {
    
#if false
    // Debug each path we end up calling `dirent` on
    let s = String(copying: try! UTF8Span(validating: filePath))
    print("directoryContents: \(s)")
#endif
    
    let dirp = filePath.withUnsafeBufferPointer { path in
        opendir(path.baseAddress!)
    }

    guard let dirp else {
        return UniqueArray()
    }
    
    defer {
        closedir(dirp)
    }
    
    var result = UniqueArray<T>()
#if canImport(Darwin)
    let statsUnknownEntries = additionalStatOnUnknown
#else
    // readdir does not know the type of the entries on some file systems, for example some network and FUSE file systems. Find the type with stat, so that the directories in a bundle are found.
    let statsUnknownEntries = true
#endif
    repeat {
        guard let dent = readdir(dirp) else {
            return result
        }
        
#if os(FreeBSD) || os(OpenBSD)
        if dent.pointee.d_fileno == 0 {
            continue
        }
#else
        if dent.pointee.d_ino == 0 {
            continue
        }
#endif
        
        // Use name
        let continueIterating = try withDirentName(dent) { fileName in
            let count = fileName.count
            if count == 0 {
                return true
            }
            
            // Before attempting to do a bunch of validation, check for simple cases we can skip.
            // Skip ".", ".." and any name starting with "._" (AppleDouble files).
            if count > 0 && fileName[0] == UInt8(ascii: ".") {
                if count == 1 {
                    return true
                } else if fileName[1] == UInt8(ascii: "_") {
                    return true
                } else if count == 2 && fileName[1] == UInt8(ascii: ".") {
                    return true
                }
            }
            
            // This is an additional check only when the type is unknown
            var isDirectory = dent.pointee.d_type == BundleEntryType.directory
            if statsUnknownEntries && dent.pointee.d_type == BundleEntryType.unknown {
                // We need to do an additional stat on this to see if it's really a directory or not.
                // This path should be uncommon.
                var fsRepPath = FileSystemRepresentation(copying: filePath)
                fsRepPath.appendPathComponent(fileName)

                let fullPath = fsRepPath.nullTerminatedSpan.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
                if fullPath.bundleFileIsDirectory == true {
                    isDirectory = true
                }
            }

            var stop = false
            if let oneResult = closure(fileName, isDirectory, dent.pointee.d_type, &stop) {
                try result.insertSorted(oneResult, by: compare)
            }
            
            if stop {
                return false
            }
            
            return true
        }
        
        guard continueIterating else {
            break
        }
    } while true
    
    return result
}
#endif

// MARK: - Free Functions

#if canImport(Darwin) || canImport(Glibc) || canImport(Musl) || canImport(Android) || targetEnvironment(exclaveKit)
internal func dlerrorString() -> String {
    let dyldErrorInfo = dlerror()
    if let dyldErrorInfo {
        return String(cString: dyldErrorInfo)
    } else {
        return "(no additional dlerror info)"
    }
}
#endif

extension URL {
    /// Returns `true` if the path is a directory with the right mode.
    func isBundleResource(isDirectory: inout Bool) -> Bool {
        // _CFIsResourceAtURL
        let path = fileSystemPath()
        guard let isDir = path.bundleFileIsDirectory else {
            return false
        }
        
        isDirectory = isDir
        return path.bundleFileIsReadable
    }

    var bundleResourceIsSafeForMapping: Bool {
        // _CFBundleResourceURLIsSafeForMapping
#if targetEnvironment(exclaveKit) || !canImport(Darwin)
        // ExclaveKit does not map files. Without a way to check the volume, assume it is not safe.
        return false
#else
        return withUnsafeFileSystemRepresentation { rep in
            guard let rep else {
                return false
            }
            
            var fileSystemInfo = statfs()
            let exists = statfs(rep, &fileSystemInfo) == 0
            guard exists else {
                return false
            }
            
            // It must be a local (not network) and non-removable volume.
            return ((fileSystemInfo.f_flags & UInt32(MNT_LOCAL)) != 0 && (fileSystemInfo.f_flags & UInt32(MNT_REMOVABLE)) == 0)
        }
#endif
    }

    var exists: Bool {
        // _CFURLExists
        bundleFileIsDirectory != nil
    }

    var existsOrIsInSharedCache: Bool {
        // _binaryLoadable - renamed for better clarity
        if exists {
            return true
        }

#if FOUNDATION_FRAMEWORK
        // On platforms which support the dyld shared cache, we remove binaries from their original locations on disk, so checking whether a binary's path exists at all is no longer sufficient.
        return withUnsafeFileSystemRepresentation { ptr in
            guard let ptr else { return false }
            return _dyld_shared_cache_contains_path(ptr)
        }
#else
        return false
#endif
    }

    func resolvingDirectory(withString urlString: String) -> URL? {
        // _CFURLCreateResolvedDirectoryWithString
        let relativeURL = URL(filePath: urlString, directoryHint: .isDirectory, relativeTo: self)
        let absoluteURL = relativeURL.absoluteURL
        let absolutePath = absoluteURL.fileSystemPath()
        
#if targetEnvironment(exclaveKit)
        // ExclaveKit cannot resolve links in a path, so it does not support wrapped bundles
        return nil
#else
        // This does not standardize the path, so a /private prefix stays
        guard let resolvedPath = absolutePath.resolvingSymlinksAndDotSegments else {
#if canImport(os)
            Logger(bundleResourceLog).error("Unable to resolve directory \(absolutePath, privacy: .private)")
#endif
            return nil
        }
        return URL(filePath: resolvedPath, directoryHint: .isDirectory)
#endif
    }

    // _CFBundleCouldBeBundle
    var couldBeBundle: Bool {
        fileSystemPath().couldBeBundle
    }

    /// Returns `nil` if the path does not exist, `true` if it does and the subdirectory is a directory, `false` if it is not a directory.
    func hasSubdirectoryWithStat(_ subdirectory: String) -> Bool? {
        appending(path: subdirectory, directoryHint: .isDirectory).bundleFileIsDirectory
    }

    var bundleResolvedURLForExecutableURL: URL {
        // _CFBundleCopyResolvedURLForExecutableURL
        // This sanitizes the URL into a relative URL with just the executable as the relative part
        let url1 = deletingLastPathComponent()
        let url2 = URL(filePath: lastPathComponent, directoryHint: .notDirectory, relativeTo: url1).absoluteURL
        return url2
    }
}

#if targetEnvironment(exclaveKit)
extension String {
    /// The Swift path functions that resolve symlinks are not available on ExclaveKit, so use the Objective-C implementation.
    internal var resolvingSymlinksInPath: String {
        (self as NSString)._stringByResolvingSymlinksInPath(usingCache: false)
    }
}
#else
extension String {
    /// The path with its symbolic links resolved and its `.` and `..` components removed, or `nil` if it cannot be resolved. It is not otherwise standardized, so a /private prefix stays.
    /// Where a link has a relative destination, the resolved path can still contain `..` components. Without removing them, a path that leaves a directory would still start with the path of that directory.
    internal var resolvingSymlinksAndDotSegments: String? {
        _resolvingSymlinksInPath()?.removingDotSegments
    }
}
#endif

extension String {
    internal var bundleNormalizedPath: String {
#if os(macOS) && !targetEnvironment(exclaveKit)
        let snapshotPrefix = "/System/Volumes/Preboot/Cryptexes/OS/"
        let incomingPrefix = "/System/Volumes/Preboot/Cryptexes/Incoming/OS/"
#else
        let snapshotPrefix = "/private/preboot/Cryptexes/OS/"
#endif
        let livePrefix = "/System/Cryptexes/OS/"
        
        // If the path begins with any of the prefixes, remove it and use the resulting path.
        let hasSnapshotPrefix = hasPrefix(snapshotPrefix)
#if os(macOS) && !targetEnvironment(exclaveKit)
        let hasIncomingPrefix = hasPrefix(incomingPrefix)
#endif
        let hasLivePrefix = hasPrefix(livePrefix)
        
        // Drop the prefixes, but leave the leading / (this is the -1 on the count)
        if hasSnapshotPrefix {
            return String(dropFirst(snapshotPrefix.count - 1))
        } else if hasLivePrefix {
            return String(dropFirst(livePrefix.count - 1))
        } else {
#if os(macOS) && !targetEnvironment(exclaveKit)
            if hasIncomingPrefix {
                return String(dropFirst(incomingPrefix.count - 1))
            } else {
                return self
            }
#else
            return self
#endif
        }
    }
    
    /// Normalize an absolute path `String`, accounting for both unzippered twins and Cryptex prefixes.
    func bundleNormalized(skipCryptexNormalization: Bool) -> String {
        // _CFBundleCreateNormalizedURL
        let normalized = if skipCryptexNormalization {
            self
        } else {
            bundleNormalizedPath
        }
        
#if os(macOS) && !targetEnvironment(exclaveKit)
        // Compatibility for "unzippered twins" frameworks
        if Bundle.compatibleAppFollowsiOSBehavior {
            let slfPath = "/System/Library/Frameworks"
            // Check if this is a a system framework (S/L/F + ".framework")
            if normalized.hasPrefix(slfPath) && normalized.hasSuffix(".framework") {
                let iOSFrameworkPath = "/System/iOSSupport" + normalized
                let exists = iOSFrameworkPath.withFileSystemRepresentation { rep in
                    var buf = stat()
                    if lstat(rep, &buf) == 0 {
                        return true
                    } else {
                        return false
                    }
                }
                if exists {
                    return iOSFrameworkPath
                }
            }
        }
#endif
        return normalized
    }
    
    // __CFBundleCopyFrameworkURLForExecutablePath
    func frameworkPathForExecutablePath(permissive: Bool) -> String? {
#if os(Windows)
        // First check the "Frameworks" and "PrivateFrameworks" directories next to the directory of the executable.
        for candidate in BundlePlatformLayout.current.frameworkCandidatePaths(forExecutablePath: self) where candidate.couldBeBundle {
            return candidate
        }
#endif

        // Check for an executable inside the framework

        // If 'permissive' is set, we will maintain the historical behavior of returning frameworks with names that don't match, and frameworks for executables in Resources/
        let name: String? = permissive ? nil : lastPathComponent.deletingPathExtension()

        // This tracks the potential result URL by dropping components one at a time, just like the array of path components
        var droppingPathComponents = self

        var withoutNameComponents = pathComponents
        while let component = withoutNameComponents.popLast() {
            if !permissive && component == "Resources" {
                break
            }
            
            // "Support Files" or "Components"
            if component == "Support Files" || component == "Contents" {
                if permissive || component.deletingPathExtension() == name {
                    var possibleBundle = droppingPathComponents
                    possibleBundle = possibleBundle.deletingLastPathComponent()
                    if possibleBundle.couldBeBundle {
                        return possibleBundle
                    } else {
                        // Bail here from the search regardless
                        return nil
                    }
                }
            } else if component.pathExtension == "framework", (permissive || component.deletingPathExtension() == name) {
                if droppingPathComponents.couldBeBundle {
                    return droppingPathComponents
                } else {
                    // We still give up here, even if it could not be a bundle
                    return nil
                }
            }
            
            droppingPathComponents = droppingPathComponents.deletingLastPathComponent()
        }
        
        return nil
    }

    // _CFBundleCouldBeBundle
    var couldBeBundle: Bool {
        // See also: URL.couldBeBundle
        guard bundleFileIsDirectory == true else {
            return false
        }
        return bundleFileIsReadable
    }
    
    var bundlePathForExecutablePath: String? {
        // _CFBundleCopyBundleURLForExecutableURL
#if os(Android)
        // Android apps have a fixed home directory, which is the main bundle
        if let fixedUserHome = Platform.getEnvSecure("CFFIXED_USER_HOME"), !fixedUserHome.isEmpty {
            return fixedUserHome
        }
#endif

#if os(Windows)
        // foo.exe and foo.dll have a foo.resources bundle next to them
        if let siblingBundlePath = BundlePlatformLayout.current.siblingResourcesBundlePath(forExecutablePath: self, exists: { $0.bundleFileIsDirectory != nil }) {
            return siblingBundlePath
        }
#endif

        var result = self

        // formerly _CFBundleCopyBundleURLForExecutablePath
        result = result.deletingLastPathComponent()
        
        // Make sure there are more contents to iterate
        guard !result.isEmpty else {
            return nil
        }
        
        let lastDirName = result.lastPathComponent
        if lastDirName == _platformExecutablesSubdirectoryName {
            // This is a new bundle.  Back off a few more levels
            
            // Remove executables folder (if present)
            result = result.deletingLastPathComponent()
            let nextDirName = result.lastPathComponent
            if nextDirName == "Executables" {
                result = result.deletingLastPathComponent()
            }
            
            // Remove support files folder
            result = result.deletingLastPathComponent()
        }
        
        return result
    }
}

// MARK: - Debugging Strings

/// The transformations the user can turn on with preferences to see how an app lays out and shows its localized strings.
extension String {
    /// The accents `debugAccentuated` uses. They are hand-selected from the combining accents because they are commonly used on Latin characters, are visually obvious and all look different. There is a grave but no acute accent, because the two look too much alike.
    private static let debugAccents: [Unicode.Scalar] = [
        "\u{0300}", // Grave accent
        "\u{0327}", // Cedilla
        "\u{0303}", // Tilde
        "\u{0325}", // Ring below
        "\u{030A}", // Ring above
        "\u{0308}", // Diaeresis
    ]
    
    /// The characters `debugAccentuated` leaves as they are.
    private static let debugAccentSkippedCharacters: CharacterSet = {
        var result = CharacterSet.controlCharacters
        result.formUnion(.whitespacesAndNewlines)
        result.formUnion(.punctuationCharacters)
        result.formUnion(.symbols)
        result.formUnion(.decimalDigits)
        result.formUnion(.nonBaseCharacters)
        return result
    }()
    
    /// A tall descending Devanagari sequence ("ड्डू") followed by a tall ascending Thai one ("กึ๊").
    private static let debugTallSequence = "\u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A}"
    
    /// The string with a combining accent after each character that can take one, to see that the UI has room for accents and that all of its strings are localized. A character that is not a single UTF-16 code unit is left as it is, so no sequence of combining characters, surrogate pair or emoji is ever changed, and neither is a character in `debugAccentSkippedCharacters`.
    ///
    /// The accent depends on the character, so the same character always gets the same accent.
    var debugAccentuated: String {
        var result = ""
        result.reserveCapacity(utf8.count * 2)
        for character in self {
            result.append(character)
            guard character.utf16.count == 1, let scalar = character.unicodeScalars.first, !Self.debugAccentSkippedCharacters.contains(scalar) else {
                continue
            }
            result.unicodeScalars.append(Self.debugAccents[Int(scalar.value) % Self.debugAccents.count])
        }
        return result
    }
    
    /// The string with a tall sequence at each end and after each white space or new line character, to see that the UI has room for characters that rise above and descend below the line.
    var debugTall: String {
        var result = ""
        result.reserveCapacity(utf8.count * 4)
        result.append(Self.debugTallSequence)
        for character in self {
            result.append(character)
            // A character that is not a single code unit, or that combines with the one before it, never gets the sequence
            guard character.utf16.count == 1, let scalar = character.unicodeScalars.first, !CharacterSet.nonBaseCharacters.contains(scalar) else {
                continue
            }
            if CharacterSet.whitespacesAndNewlines.contains(scalar) {
                result.append(Self.debugTallSequence)
                result.append(" ")
            }
        }
        result.append(Self.debugTallSequence)
        return result
    }
    
    /// The string in a right-to-left override, to see how the UI lays out a language that is written from right to left. The pop directional formatting character ends the override.
    var debugRightToLeft: String {
        "\u{202E}\(self)\u{202C}"
    }
    
    /// The string between markers, to see where a localized string starts and ends, and so that a string that is cut off shows without its end marker.
    var debugSurrounded: String {
        "[# \(self) #]"
    }
    
    /// The string twice, to see that the UI has room for longer strings. The first copy has no `%` characters, so that a format string does not get twice the format specifiers.
    var debugDoubled: String {
#if hasFeature(Embedded)
        // Embedded Swift is missing the String.replacing(...) function
        let withoutFormatting = String(self.filter { $0 != "%" })
#else
        let withoutFormatting = replacing("%", with: "")
#endif
        return "\(withoutFormatting) \(self)"
    }
}

#if !FOUNDATION_FRAMEWORK
/// Whether to log information about file system access for performance analysis. There is no such logging outside of Foundation.framework.
func _foundation_swift_cfbundle_logging_enabled() -> Bool {
    false
}
#endif

// MARK: - File status

extension String {
    /// Whether this path starts at the root of a file system. A path that is not absolute is relative to the current directory.
    var isAbsoluteBundlePath: Bool {
        let bytes = utf8
        guard let first = bytes.first else {
            return false
        }
#if os(Windows)
        if first == UInt8(ascii: "/") || first == UInt8(ascii: "\\") {
            return true
        }
        // A drive letter, a colon and a separator
        let prefix = bytes.span
        let isLetter = (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(first | 0x20)
        return prefix.count >= 3 && isLetter && prefix[1] == UInt8(ascii: ":") && (prefix[2] == UInt8(ascii: "/") || prefix[2] == UInt8(ascii: "\\"))
#else
        return first == UInt8(ascii: "/")
#endif
    }
}

extension String {
    /// `nil` if there is nothing at this path, otherwise whether it is a directory. Symbolic links are followed.
    var bundleFileIsDirectory: Bool? {
#if targetEnvironment(exclaveKit)
        // There is no FileManager here
        withFileSystemRepresentation { rep in
            guard let rep else {
                return nil
            }
            var buf = stat()
            guard stat(rep, &buf) == 0 else {
                return nil
            }
            // The file type constants are Int32 here
            return (buf.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR)
        }
#else
        FileManager.default._isDirectory(atPath: self)
#endif
    }

    /// Whether the file at this path can be read.
    var bundleFileIsReadable: Bool {
#if targetEnvironment(exclaveKit)
        withFileSystemRepresentation { rep in
            guard let rep else {
                return false
            }
            // R_OK is not available here
            return access(rep, 4) == 0
        }
#else
        FileManager.default.isReadableFile(atPath: self)
#endif
    }
}

extension URL {
    /// `nil` if there is nothing at this URL, otherwise whether it is a directory. Symbolic links are followed.
    var bundleFileIsDirectory: Bool? {
        fileSystemPath().bundleFileIsDirectory
    }
}

#if canImport(Glibc) || canImport(Musl) || canImport(Android)
// RTLD_FIRST does not exist on this platform.
let RTLD_FIRST: Int32 = 0
#endif
