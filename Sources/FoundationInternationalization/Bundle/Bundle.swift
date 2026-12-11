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
#elseif canImport(C)
import C
#endif
#if FOUNDATION_FRAMEWORK
internal import MachO_Private
internal import _ForSwiftFoundation
#endif

#if FOUNDATION_FRAMEWORK

/// A resource located at a particular file URL within a bundle.
///
/// This type is similar to ``LocalizedStringResource`` in its ability to provide access to a resource in a bundle, possibly from another process. Use the ``URL`` initializer ``URL/init(resource:)`` to resolve the resource.
@available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
public struct URLResource : Hashable, Codable, Sendable {
    /// The bundle containing the resource.
    public let bundle: Bundle
    /// The name of the resource in the bundle.
    ///
    /// The `name` property specifies both the resource name and its file extension.
    public let name: String
    /// The subdirectory, if any, of the resource.
    public let subdirectory: String?
    /// The locale of the resource.
    public var locale: Locale

    /// Creates a URL resource from the given bundle, name, and subdirectory, optionally specifying a locale.
    ///
    /// - Parameters:
    ///   - name: The name of the resource in the bundle.
    ///   - subdirectory: The subdirectory, if any, of the resource.
    ///   - locale: The locale of the resource.
    ///   - bundle: The bundle containing the resource.
    public init(name: String, subdirectory: String? = nil, locale: Locale = .current, bundle: Bundle = .main) {
        self.name = name
        self.subdirectory = subdirectory
        self.locale = locale
        self.bundle = bundle
    }
    
    private enum CodingKeys : CodingKey {
        case name
        case subdirectory
        case locale
        case bundlePath
    }
    
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(subdirectory, forKey: .subdirectory)
        try container.encode(locale, forKey: .locale)
        try container.encode(bundle.bundlePath, forKey: .bundlePath)
    }
    
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        subdirectory = try container.decodeIfPresent(String.self, forKey: .subdirectory)
        locale = try container.decode(Locale.self, forKey: .locale)
        let bundlePath = try container.decode(String.self, forKey: .bundlePath)
        guard let bundle = Bundle(path: bundlePath) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unable to open bundle at path '\(bundlePath)'"))
        }
        self.bundle = bundle
    }
}

@available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
extension URL {
    /// Creates a URL from a resource.
    ///
    /// Use this initializer to resolve `URLResource` instances, possibly received from other processes, into `URL` instances.
    ///
    /// - Parameter resource: A `URLResource` that provides a reference to a resource in a given bundle.
    public init?(resource: URLResource) {
        let filename: String
        let ext: String?
        if let splitIdx = resource.name.utf8.lastIndex(of: UInt8(ascii: ".")) {
            filename = String(resource.name[..<splitIdx])
            ext = String(resource.name[resource.name.index(after: splitIdx)...])
        } else {
            filename = resource.name
            ext = nil
        }
        let localization = Bundle.preferredLocalizations(from: resource.bundle.localizations, forPreferences: [resource.locale.identifier(.bcp47)]).first
        guard let result = resource.bundle.url(forResource: filename, withExtension: ext, subdirectory: resource.subdirectory, localization: localization) else {
            return nil
        }
        self = result
    }
}

extension Bundle {
    // We have two implementations here to being able to back-deploy to earlier
    // OS versions.
    // The public implementation calls into the internal implementation on
    // macOS16 and later, while earlier clients get the code emitted into the client.

    /// Creates an instance of `Bundle` from the current value for `#dsohandle`.
    ///
    /// - warning: Don't call this method directly, and use `#bundle` instead.
    ///
    /// In the context of a Swift Package or other static library,
    /// the result is the bundle that contains the produced binary, which may be
    /// different from where resources are stored.
    ///
    /// - Parameter dsoHandle: `dsohandle` of the current binary.
    @available(macOS 12, iOS 15, tvOS 15, watchOS 8, visionOS 1, *)
    @export(implementation)
    public convenience init?(_dsoHandle: UnsafeRawPointer) {
#if targetEnvironment(exclaveKit)
        // No client needs the back-deployment code below
        self.init(__dsoHandle: _dsoHandle)
#else
        if #available(macOS 26, iOS 26, tvOS 26, watchOS 26, visionOS 26, *) {
            // On platforms where it is available, always call the internal implementation which understands how to handle an arbitrary pointer
            self.init(__dsoHandle: _dsoHandle)
            return
        }
        
        // On older platforms, where init(__dsoHandle:) does not exist, we must use the init(path:) initializer
        // Mimic the behavior of init(forClass:) but find the executable path from the provided pointer rather than a class
        
        // Note: the following code is emitted into clients for use when running on older OS versions
        // Changes the the below implementation will not affect clients until the client is rebuilt against a newer version of the SDK
        // Take care if modifying the below implementation to note that only newer apps will contain the applied change
        
        var info = Dl_info()
        guard dladdr(_dsoHandle, &info) != 0 else {
            return nil
        }

        let binaryPath = String(cString: info.dli_fname)
        
        var binaryURL = URL(fileURLWithPath: binaryPath)
        binaryURL.resolveSymlinksInPath()
        
        let folderURL = binaryURL.deletingLastPathComponent()
        
        let couldBeBundle: (URL) -> Bool = { url in
            let resourceKeys: Set<URLResourceKey> = [
                .isReadableKey,
                .isDirectoryKey
            ]
            guard let resourceValues = try? url.resourceValues(forKeys: resourceKeys) else {
                return false
            }
            return resourceValues.isDirectory == true && resourceValues.isReadable == true
        }
        
        // This is inlined for backdeployment. See also Bundle.frameworkPathFromLibraryPath
        let frameworkPathFromLibraryPath: (URL) -> URL? = { folderURL in
            if folderURL.pathExtension == "framework" {
                // Handle MyFramework.framework/MyFramework
                if couldBeBundle(folderURL) {
                    return folderURL
                }
            } else {
                // Handle MyFramework.framework/Versions/A/MyFramework
                let versionPath = folderURL.deletingLastPathComponent()
                if versionPath.lastPathComponent == "Versions" {
                    let upperFrameworkPath = versionPath.deletingLastPathComponent()
                    let ext = upperFrameworkPath.pathExtension
                    
                    // If there is a Versions directory, then we honor it for .framework and .axbundle extensions only
                    if (ext == "framework" || ext == "axbundle") && couldBeBundle(upperFrameworkPath) {
                        return upperFrameworkPath
                    }
                }
            }
            return nil
        }
        
        // This is inlined for backdeployment. See also Bundle.bundlePathFromExecutablePath
        let bundlePathFromExecutablePath: (URL) -> URL = { folderURL in
            let executablesPath = folderURL.deletingLastPathComponent()
            let lastPathComponent = executablesPath.lastPathComponent
            if lastPathComponent == "Contents" {
                // Handle MyApp.app/Contents/MacOS/MyApp
                let wrapperPath = executablesPath.deletingLastPathComponent()
                if couldBeBundle(wrapperPath) {
                    return wrapperPath
                }
            } else if lastPathComponent == "Executables" {
                // Handle MyApp.app/Support Files/Executables/MyExecutable
                let supportPath = executablesPath.deletingLastPathComponent()
                let last = supportPath.lastPathComponent
                if last == "Support Files" {
                    let wrapperPath = supportPath.deletingLastPathComponent()
                    if couldBeBundle(wrapperPath) {
                        return wrapperPath
                    }
                }
            }
            
            // Fallback to assuming the folder containing the executable is the bundle folder
            return folderURL
        }

        let bundleURL = frameworkPathFromLibraryPath(folderURL) ?? bundlePathFromExecutablePath(folderURL)
        self.init(url: bundleURL)
#endif
    }

    /// Creates an instance of `Bundle` from the current value for `#dsohandle`.
    ///
    /// - warning: Don't call this method directly, and use `#bundle` instead.
    ///
    /// In the context of a Swift Package or other static library,
    /// the result is the bundle that contains the produced binary, which may be
    /// different from where resources are stored.
    ///
    /// - Parameter dsoHandle: `dsohandle` of the current binary.
    @available(macOS 26, iOS 26, tvOS 26, watchOS 26, visionOS 26, *)
    @usableFromInline
    internal convenience init?(__dsoHandle: UnsafeRawPointer) {
        // This implementation is roughly equivalent to +bundleForClass, but it calls dyld_image_path_containing_address directly instead of _NSLibraryPathForClass
        guard let binaryPathCString = dyld_image_path_containing_address(__dsoHandle) else {
            return nil
        }
        let binaryPath = String(cString: binaryPathCString)

        // TODO: Bundle.frameworkPathFromLibraryPath and Bundle.bundlePathFromExecutablePath
        let bundlePath = _NSFrameworkPathFromLibraryPath(binaryPath) ?? _NSBundlePathFromExecutablePath(binaryPath)
        self.init(path: bundlePath)
    }
}

/// Expands to a bundle instance that's most likely to contain resources for the calling code.
///
/// Use the `#bundle` macro when you want to load resources like localized strings, images, or other items in a bundle regardless of whether your code executes in an app, a framework, or a Swift package.
/// When invoked from an app, app extension, framework, or similar context, the expanded macro instantiates the bundle associated with that target.
/// For code in a Swift package target, the macro provides the resource bundle associated with that target.
///
/// For example, the following code sets the localized text of a UIKit `UILabel` by explicitly loading the bundle associated with one of the app's view controllers:
///
/// ```swift
/// label.text = String(localized:"Game Over.",
///                     bundle: Bundle(for: MyViewController.self),
///                     comment: "Text for game over banner.")
/// ```
/// You can simplify the `bundle:` parameter by invoking the `#bundle` macro instead, like this:
///
/// ```swift
/// label.text = String(localized:"Game Over.",
///                     bundle: #bundle,
///                     comment: "Text for game over banner.")
/// ```
///
/// The `#bundle` macro back-deploys to earlier versions of the OS, as indicated by the macro's availability.
@available(macOS 12, iOS 15, tvOS 15, watchOS 8, visionOS 1, *)
@freestanding(expression)
public macro bundle() -> Bundle = #externalMacro(module: "FoundationMacros", type: "BundleMacro")

#else

/// Returns the bundle that contains the module where the macro is used: the module's resource bundle if it has one, and otherwise the bundle of the image that contains the module.
@freestanding(expression)
public macro bundle() -> Bundle = #externalMacro(module: "FoundationMacros", type: "BundleMacro")

#endif // FOUNDATION_FRAMEWORK
