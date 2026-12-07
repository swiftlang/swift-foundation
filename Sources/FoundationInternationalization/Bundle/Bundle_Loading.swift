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

#if FOUNDATION_FRAMEWORK
internal import _ForSwiftFoundation
internal import MachO_Private.dyld
internal import Foundation_Private
#endif
internal import _FoundationCShims

#if FOUNDATION_FRAMEWORK
private final class HeaderHolder {
    let headers: [UnsafePointer<mach_header>]
    init(_ headers: [UnsafePointer<mach_header>]) {
        self.headers = headers
    }
}

final class ImageLoadListener : Sendable {
    static let listener: ImageLoadListener = {
        ImageLoadListener()
    }()
    
    private init() {
        // Register
        _dyld_register_for_bulk_image_loads { imageCount, headers, paths in
            // The TSD value is an arbitrary one that is neither NULL nor a valid pointer
            let holder = _CFGetTSD(__NSSwiftBundleLoadedImagesKey)
            if let holder, holder == UnsafeMutableRawPointer(bitPattern: 1) {
                // Copy the image list into our holder class
                var result: [UnsafePointer<mach_header>] = []
                for c in 0..<imageCount {
                    guard let next = headers?.advanced(by: Int(c)) else {
                        break
                    }
                    
                    if let hdr = next.pointee {
                        result.append(hdr)
                    }
                }
                
                let holder = Unmanaged.passRetained(HeaderHolder(result))
                _CFSetTSD(__NSSwiftBundleLoadedImagesKey, holder.toOpaque(), nil)
            }
        }
    }
    
    func setThreadIsLoading() {
        _CFSetTSD(__NSSwiftBundleLoadedImagesKey, UnsafeMutableRawPointer(bitPattern: 1), nil)
    }
    
    func cleanupThread() {
        guard let headers = _CFGetTSD(__NSSwiftBundleLoadedImagesKey) else {
            return
        }

        // Always clear the flag. If it stays set, the next dlopen on this thread, which may not be a bundle load, records its images in a holder that nothing frees.
        _CFSetTSD(__NSSwiftBundleLoadedImagesKey, nil, nil)

        // "thread is loading"; we cleaned up but never got the loaded images. Nothing else to free.
        guard headers != UnsafeMutableRawPointer(bitPattern: 1) else {
            return
        }

        // Release the holder
        let holder = Unmanaged<HeaderHolder>.fromOpaque(headers).takeRetainedValue()
        extendLifetime(holder)
    }
    
    func loadedImages() -> [UnsafePointer<mach_header>] {
        let headers = _CFGetTSD(__NSSwiftBundleLoadedImagesKey)
        guard let headers, headers != UnsafeMutableRawPointer(bitPattern: 1) else {
            // Nothing to do
            return []
        }
        
        // Do not consume the holder
        let holder = Unmanaged<HeaderHolder>.fromOpaque(headers).takeUnretainedValue()
        return holder.headers
    }
}
#endif

extension BundleInner {
    /// Returns the framework path from a given library path.
    /// - Parameter libraryPath: The library path to examine
    /// - Returns: The framework path if found, nil otherwise
    internal static func frameworkPathFromLibraryPath(_ libraryPath: String) -> String? {
        // Resolve symlinks in the path and get the directory containing the library
        let frameworkPath = libraryPath.resolvingSymlinksInPath.deletingLastPathComponent()
        
        // Get the directory containing the library
        let ext = frameworkPath.pathExtension
        
        // Check if the path is a .framework. The comparison is case-sensitive, like the other names checked here.
        if ext == "framework" {
            if couldBeBundle(frameworkPath) {
                return frameworkPath
            }
        } else {
            // Try a versionized framework
            let versionPath = frameworkPath.deletingLastPathComponent()
            let last = versionPath.lastPathComponent
            if last == "Versions" {
                let upperFrameworkPath = versionPath.deletingLastPathComponent()
                let ext = upperFrameworkPath.pathExtension
                
                // If there is a Versions directory, then we honor it for .framework and .axbundle extensions only
                let isFrameworkOrAXBundleExtension = ext == "framework" || ext == "axbundle"
                if isFrameworkOrAXBundleExtension && couldBeBundle(upperFrameworkPath) {
                    return upperFrameworkPath
                }
            }
        }
        
        return nil
    }
    
    internal static func bundlePathFromExecutablePath(_ executablePath: String) -> String {
        // Resolve symlinks in the path, remove last path component to get the directory holding the executable
        let executableDirectoryPath = executablePath.resolvingSymlinksInPath.deletingLastPathComponent()

        // Bundles that keep their executable in a platform subdirectory have more levels to back out of. The directory above the executable's tells us which layout this is.
        let executablesPath = executableDirectoryPath.deletingLastPathComponent()
        
        let last = executablesPath.lastPathComponent
        
        if last == "Contents" {
            // Handle MyApp.app/Contents/MacOS/MyApp
            let wrapperPath = executablesPath.deletingLastPathComponent()
            if couldBeBundle(wrapperPath) {
                return wrapperPath
            }
        } else if last == "Executables" {
            // Handle MyApp.app/Support Files/Executables/MacOS/MyExecutable
            let supportPath = executablesPath.deletingLastPathComponent()
            if supportPath.lastPathComponent == "Support Files" {
                let wrapperPath = supportPath.deletingLastPathComponent()
                if couldBeBundle(wrapperPath) {
                    return wrapperPath
                }
            }
        }
        
        // Fall back to assuming the directory containing the executable is the bundle directory. That covers a flat bundle like `Foo.app/Foo` or `Unit.xctest/Unit`, and a plain executable sitting in a directory - which is also a flat bundle.
        return executableDirectoryPath
    }    
    
    internal static func couldBeBundle(_ path: String) -> Bool {
        guard path.bundleFileIsDirectory == true else {
            return false
        }
        let readable = path.bundleFileIsReadable
#if FOUNDATION_FRAMEWORK && !targetEnvironment(exclaveKit)
        // Additional check for sandboxing failures
        if !readable {
            path.withFileSystemRepresentation { ptr in
                if let ptr {
                    let _ = foundation_sandbox_check_path(ptr, true)
                }
            }
        }
#endif
        return readable
    }
}

