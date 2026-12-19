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

#if !FOUNDATION_FRAMEWORK

/// A representation of the code and resources stored in a bundle directory on disk.
open class Bundle : Hashable, @unchecked Sendable, CustomStringConvertible {
    let inner: BundleInner

    init(inner: BundleInner) {
        self.inner = inner
    }

    private convenience init(_cached bundle: Bundle) {
#if hasFeature(Embedded)
        // Embedded Swift cannot call the protocol initializer that replaces `self`, so there every call gets a new object that shares the cached bundle's data: it is `==` to the cached bundle, but not `===`.
        self.init(inner: bundle.inner)
#else
        if Self.self == Bundle.self {
            self.init(existing: bundle as! Self)
        } else {
            self.init(inner: bundle.inner)
        }
#endif
    }

    // MARK: - Hashable

    public static func == (lhs: Bundle, rhs: Bundle) -> Bool {
        lhs.inner === rhs.inner
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(inner))
    }

    // MARK: - CustomStringConvertible

    open var description: String {
        "\(bundlePath) (\(isLoaded ? "loaded" : "not yet loaded"))"
    }

    // MARK: - Initializers

    /// Returns `nil` if there is no bundle at `path`. Bundles are uniqued by path, so a bundle that exists already is returned.
    public convenience init?(path: String) {
        guard let bundle = try? BundleCache.cache.bundle(at: path, mode: .normal, options: [.resolvingSymlinks], filteredInfoKeyPaths: nil) else {
            return nil
        }
        self.init(_cached: bundle)
    }

    public convenience init?(url: URL) {
        self.init(path: url.fileSystemPath())
    }

    /// Returns `nil` if no bundle with `identifier` has been created yet.
    public convenience init?(identifier: String) {
        guard let bundle = BundleCache.cache.bundle(forIdentifier: identifier, hint: nil) else {
            return nil
        }
        self.init(_cached: bundle)
    }

#if !hasFeature(Embedded)
    /// The bundle of the image that contains `aClass`. The main bundle if the image is not found, for example on WASI, which has no dynamic loader.
    public convenience init(for aClass: AnyClass) {
        let bundle = Self.imageAddress(of: aClass).flatMap { BundleCache.cache.bundle(forImageContaining: $0) } ?? Bundle.main
        self.init(_cached: bundle)
    }

    /// An address inside the image that defines `aClass`. The type context descriptor is always in the image, even when the class metadata is created at run time.
    private static func imageAddress(of aClass: AnyClass) -> UnsafeRawPointer? {
        _bundleTypeContextDescriptor(unsafeBitCast(aClass, to: UnsafeRawPointer.self))
    }
#endif

    /// The bundle of the image that contains `_dsoHandle`, the address of `#dsohandle` in that image. Used by the `#bundle` macro.
    public convenience init?(_dsoHandle: UnsafeRawPointer) {
        guard let bundle = BundleCache.cache.bundle(forImageContaining: _dsoHandle) else {
            return nil
        }
        self.init(_cached: bundle)
    }

    /// A new bundle that is not shared with any other caller and is not in the cache. For tests.
    convenience init?(_uniqueURL url: URL) {
        guard let bundle = try? BundleCache.cache.bundle(at: url.fileSystemPath(), mode: .unique, options: [.resolvingSymlinks], filteredInfoKeyPaths: nil) else {
            return nil
        }
        self.init(_cached: bundle)
    }

    /// The bundle that the layout puts around the executable at `_executableURL`. Unlike the lookup for a loaded image, this does not check that the bundle names the file as its executable, so it also finds a flat bundle without an Info.plist.
    @_spi(SwiftCorelibsFoundation)
    public convenience init?(_executableURL: URL) {
        guard let bundlePath = _executableURL.fileSystemPath().bundlePathForExecutablePath else {
            return nil
        }
        self.init(path: bundlePath)
    }

    // MARK: - Platform Layouts

    /// Whether bundles can be installed in the FHS layout: resources in `<prefix>/share/<name>.resources`, and the executable in the `bin`, `sbin` or `lib` directory of the prefix.
    @_spi(SwiftCorelibsFoundation)
    public static var _supportsFHSBundles: Bool {
        BundlePlatformLayout.current.supportsFHSBundles
    }

    /// Whether bundles can have a layout other than the one of a Mach-O bundle, for example an executable with a `<name>.resources` directory next to it.
    @_spi(SwiftCorelibsFoundation)
    public static var _supportsFreestandingBundles: Bool {
        BundlePlatformLayout.current.supportsFreestandingBundles
    }

    // MARK: - Main and Other Bundles

    open class var main: Bundle {
        guard let main = BundleCache.cache.main else {
            // We cannot tolerate a nil main bundle. This happens only if even the fallback main bundle at / cannot be created; the log has the reason.
            fatalError("Unable to create main bundle or the fallback main bundle at /")
        }
        return main
    }

    /// The main bundle and the bundles that are not frameworks. Off Apple platforms, a bundle whose executable is a shared library is a framework.
    open class var allBundles: [Bundle] {
        BundleCache.cache.allBundles.filter { !$0.executableIsSharedLibrary }
    }

    /// The frameworks, including every framework that is loaded in the process. Off Apple platforms, a bundle whose executable is a shared library is a framework.
    open class var allFrameworks: [Bundle] {
        // `allFrameworks` creates the bundles of the loaded images first, so it has to run before `allBundles`.
        let frameworks = BundleCache.cache.allFrameworks
        return frameworks + BundleCache.cache.allBundles.filter { $0.executableIsSharedLibrary }
    }

    // MARK: - Loading

    open func load() -> Bool {
        do {
            try loadAndReturnError()
            return true
        } catch {
            return false
        }
    }

    open var isLoaded: Bool {
        inner.executableIsLoaded
    }

    open func unload() -> Bool {
        // Returns false when this bundle did not load the code, which stays loaded
        inner.unload(currentlyUnloadingPlugins: false)
    }

    open func preflight() throws {
        try inner.preflight()
    }

    open func loadAndReturnError() throws {
        try inner.load(global: true, blocking: true, setUpClasses: true)
    }

    // MARK: - Info Dictionary

#if !hasFeature(Embedded)
    // Embedded Swift cannot convert the `any Sendable` values of the Info.plist to `Any`
    open var infoDictionary: [String : Any]? {
        inner.infoDictionaryContents
    }

    open var localizedInfoDictionary: [String : Any]? {
        inner.localizedInfoDictionaryContents
    }
#endif

    open var bundleIdentifier: String? {
        inner.bundleIdentifier
    }

    open func object(forInfoDictionaryKey key: String) -> Any? {
        inner.object(forInfoDictionaryKey: key)
    }

    // MARK: - Interior URLs

    open var bundleURL: URL {
        inner.url
    }

    open var resourceURL: URL? {
        inner.resourcesDirectoryURL
    }

    open var executableURL: URL? {
        inner.executableURL
    }

    open func url(forAuxiliaryExecutable executableName: String) -> URL? {
        inner.url(forAuxiliaryExecutable: executableName)
    }

    open var privateFrameworksURL: URL? {
        inner.privateFrameworksURL
    }

    open var sharedFrameworksURL: URL? {
        inner.sharedFrameworksURL
    }

    open var sharedSupportURL: URL? {
        inner.sharedSupportURL
    }

    open var builtInPlugInsURL: URL? {
        inner.builtInPlugInsURL
    }

    // MARK: - Interior Paths

    open var bundlePath: String {
        inner.path
    }

    open var resourcePath: String? {
        inner.resourcesDirectoryURL?.fileSystemPath()
    }

    open var executablePath: String? {
        inner.executableURL?.fileSystemPath()
    }

    open func path(forAuxiliaryExecutable executableName: String) -> String? {
        inner.url(forAuxiliaryExecutable: executableName)?.fileSystemPath()
    }

    open var privateFrameworksPath: String? {
        inner.privateFrameworksURL?.fileSystemPath()
    }

    open var sharedFrameworksPath: String? {
        inner.sharedFrameworksURL?.fileSystemPath()
    }

    open var sharedSupportPath: String? {
        inner.sharedSupportURL?.fileSystemPath()
    }

    open var builtInPlugInsPath: String? {
        inner.builtInPlugInsURL?.fileSystemPath()
    }

    // MARK: - URL Based Resources

    // The lookup of a nil or empty name with a type gives the first resource of that type. A lookup with neither a name nor a type finds nothing.

    open class func url(forResource name: String?, withExtension ext: String?, subdirectory subpath: String?, in bundleURL: URL) -> URL? {
        if name?.isEmpty ?? true && ext?.isEmpty ?? true {
            return nil
        }

        if let name, !name.isEmpty {
            return BundleInner.url(forResource: name, withExtension: ext, subdirectory: subpath, at: bundleURL)
        } else if let ext {
            return BundleInner.urls(forResourcesOfType: ext, subdirectory: subpath, at: bundleURL)?.first
        } else {
            return nil
        }
    }

    open class func urls(forResourcesWithExtension ext: String?, subdirectory subpath: String?, in bundleURL: URL) -> [URL]? {
        BundleInner.urls(forResourcesOfType: ext, subdirectory: subpath, at: bundleURL)
    }

    open func url(forResource name: String?, withExtension ext: String?) -> URL? {
        url(forResource: name, withExtension: ext, subdirectory: nil)
    }

    open func url(forResource name: String?, withExtension ext: String?, subdirectory subpath: String?) -> URL? {
        // This asks for "no localization", which is different than "empty localization list", or nil.
        if name?.isEmpty ?? true && ext?.isEmpty ?? true {
            return nil
        }

        if let name, !name.isEmpty {
            return inner.url(forResource: name, withExtension: ext, subdirectory: subpath, languageSearchList: .inBundle)
        } else if let ext {
            return inner.urls(forResourcesOfType: ext, subdirectory: subpath, languageSearchList: .inBundle).first
        } else {
            return nil
        }
    }

    /// A `nil` or empty localization searches only the resources that are not localized.
    open func url(forResource name: String?, withExtension ext: String?, subdirectory subpath: String?, localization localizationName: String?) -> URL? {
        if name?.isEmpty ?? true && ext?.isEmpty ?? true {
            return nil
        }

        let languageSearchList = languageSearchList(forLocalization: localizationName)
        if let name, !name.isEmpty {
            return inner.url(forResource: name, withExtension: ext, subdirectory: subpath, languageSearchList: languageSearchList)
        } else if let ext {
            return inner.urls(forResourcesOfType: ext, subdirectory: subpath, languageSearchList: languageSearchList).first
        } else {
            return nil
        }
    }

    /// Each URL is relative to the directory that has the file in it.
    open func urls(forResourcesWithExtension ext: String?, subdirectory subpath: String?) -> [URL]? {
        inner.urls(forResourcesOfType: ext, subdirectory: subpath, languageSearchList: .inBundle)
    }

    open func urls(forResourcesWithExtension ext: String?, subdirectory subpath: String?, localization localizationName: String?) -> [URL]? {
        inner.urls(forResourcesOfType: ext, subdirectory: subpath, languageSearchList: languageSearchList(forLocalization: localizationName))
    }

    private func languageSearchList(forLocalization localizationName: String?) -> BundleInner.LanguageSearchList {
        if let localizationName, !localizationName.isEmpty {
            .localized(localizationName)
        } else {
            .unlocalized
        }
    }

    // MARK: - Path Based Resources

    open class func path(forResource name: String?, ofType ext: String?, inDirectory bundlePath: String) -> String? {
        if name?.isEmpty ?? true && ext?.isEmpty ?? true {
            return nil
        }

        let bundleURL = URL(filePath: bundlePath, directoryHint: .isDirectory)
        // A path has no trailing slash, even for a directory resource
        return url(forResource: name, withExtension: ext, subdirectory: nil, in: bundleURL)?.fileSystemPath()
    }

    open class func paths(forResourcesOfType ext: String?, inDirectory bundlePath: String) -> [String] {
        let bundleURL = URL(filePath: bundlePath, directoryHint: .isDirectory)
        guard let urls = BundleInner.urls(forResourcesOfType: ext, subdirectory: nil, at: bundleURL) else {
            return []
        }
        // A path has no trailing slash, even for a directory resource
        return urls.map { $0.fileSystemPath() }
    }

    open func path(forResource name: String?, ofType ext: String?) -> String? {
        path(forResource: name, ofType: ext, inDirectory: nil)
    }

    open func path(forResource name: String?, ofType ext: String?, inDirectory subpath: String?) -> String? {
        if name?.isEmpty ?? true && ext?.isEmpty ?? true {
            return nil
        }

        if let name, !name.isEmpty {
            return inner.path(forResource: name, withExtension: ext, subdirectory: subpath, languageSearchList: .inBundle)
        } else if let ext {
            return inner.paths(forResourcesOfType: ext, subdirectory: subpath, languageSearchList: .inBundle).first
        } else {
            return nil
        }
    }

    open func path(forResource name: String?, ofType ext: String?, inDirectory subpath: String?, forLocalization localizationName: String?) -> String? {
        if name?.isEmpty ?? true && ext?.isEmpty ?? true {
            return nil
        }

        let languageSearchList = languageSearchList(forLocalization: localizationName)
        if let name, !name.isEmpty {
            return inner.path(forResource: name, withExtension: ext, subdirectory: subpath, languageSearchList: languageSearchList)
        } else if let ext {
            return inner.paths(forResourcesOfType: ext, subdirectory: subpath, languageSearchList: languageSearchList).first
        } else {
            return nil
        }
    }

    open func paths(forResourcesOfType ext: String?, inDirectory subpath: String?) -> [String] {
        inner.paths(forResourcesOfType: ext, subdirectory: subpath, languageSearchList: .inBundle)
    }

    open func paths(forResourcesOfType ext: String?, inDirectory subpath: String?, forLocalization localizationName: String?) -> [String] {
        inner.paths(forResourcesOfType: ext, subdirectory: subpath, languageSearchList: languageSearchList(forLocalization: localizationName))
    }

    // MARK: - Localized Strings

    open func localizedString(forKey key: String, value: String?, table tableName: String?) -> String {
        // This does not perform bundle matching on the argument
        inner.localizedString(forKey: key, defaultValue: value, tableName: tableName, localization: nil)
    }

    /// Looks up a localized string for the best match of `localizations` among the localizations of the bundle.
    @available(macOS 15.4, iOS 18.4, tvOS 18.4, watchOS 11.4, visionOS 2.4, *)
    open func localizedString(forKey key: String, value: String?, table tableName: String?, localizations: [Locale.Language]) -> String {
#if ICU
        let localizationStrings = localizations.map { $0.minimalIdentifier }
#else
        // Without ICU, use each language's identifier as it is, without minimizing it
        let localizationStrings = localizations.map { $0.components.identifier }
#endif
        return inner.localizedString(forKey: key, defaultValue: value, tableName: tableName, localizations: localizationStrings)
    }

    /// Looks up a localized string in exactly `localization`, with no bundle localization matching. A `nil` localization uses the bundle's default lookup.
    open func localizedString(forKey key: String, value: String?, table tableName: String?, localization: String?) -> String {
        inner.localizedString(forKey: key, defaultValue: value, tableName: tableName, localization: localization)
    }

    /// All the strings of a table in exactly `localization`, with no bundle localization matching.
    open func localizedStrings(forTable tableName: String?, localization: String?) -> [String : String] {
        inner.localizedStrings(forTable: tableName, localization: localization)
    }

    // MARK: - Localizations

    open var localizations: [String] {
        inner.bundleLocalizations
    }

    open var developmentLocalization: String? {
        inner.developmentRegion
    }

    /// A subset of this bundle's localizations, re-ordered into the preferred order for this process's current execution environment.
    open var preferredLocalizations: [String] {
        Self.preferredLocalizations(from: inner.bundleLocalizations)
    }

    open class func preferredLocalizations(from localizationsArray: [String]) -> [String] {
        BundleLocale.preferredLocalizations(from: localizationsArray)
    }

    open class func preferredLocalizations(from localizationsArray: [String], forPreferences preferencesArray: [String]?) -> [String] {
        BundleLocale.localizationsForPreferences(localizationsArray, preferredLocalizations: preferencesArray)
    }

    // MARK: - Classes

#if !hasFeature(Embedded)
    /// Loads the bundle, then returns the class named `className` if this bundle's image defines it. `className` is a fully qualified Swift name, such as `MyModule.MyClass`.
    open func classNamed(_ className: String) -> AnyClass? {
        // A failed load does not stop the lookup: the class can be in an image that is already loaded
        _ = load()
        guard let cls = _typeByName(className) as? AnyClass else {
            return nil
        }
        // A class with this name from another image does not belong to this bundle
        return Bundle(for: cls) == self ? cls : nil
    }

    /// Loads the bundle, then returns the class that its Info.plist names with `NSPrincipalClass`.
    open var principalClass: AnyClass? {
        // A failed load does not stop the lookup
        _ = load()
        if let principalClass = inner.principalClass {
            return principalClass
        }
        guard let name = inner.object(forInfoDictionaryKey: "NSPrincipalClass") as? String, let cls = classNamed(name) else {
            return nil
        }
        inner.setPrincipalClass(cls)
        return cls
    }
#endif

    // MARK: - Executable

    /// The CPU types the executable is built for, as `NSBundleExecutableArchitecture` values. `nil` if there is no executable or its format is not recognized.
    @_spi(SwiftCorelibsFoundation)
    public var _executableArchitectures: [Int]? {
        inner.executableArchitectures?.map { Int($0) }
    }

#if canImport(Darwin)
    /// The location of the App Store receipt for this bundle. Only Apple platforms have App Store receipts.
    open var appStoreReceiptURL: URL? {
        inner.appStoreReceiptURL
    }
#endif

    // MARK: - Compatibility

    // These are the checks of what an app was linked against. Apps are always new here.

    static var compatibility1: Bool { false }
    static var compatibility2: Bool { false }
}

#if !hasFeature(Embedded)
/// Lets an initializer of `Bundle` become an existing object.
private protocol _BundleOverwritingInit {
    init(existing: Self)
}

extension _BundleOverwritingInit {
    init(existing: Self) {
        self = existing
    }
}

extension Bundle : _BundleOverwritingInit {}

/// Returns the type context descriptor of a type, which is in the image that defines the type.
@_silgen_name("swift_getTypeContextDescriptor")
private func _bundleTypeContextDescriptor(_ metadata: UnsafeRawPointer) -> UnsafeRawPointer?
#endif

extension Bundle {
    /// Whether the executable of this bundle is a shared library, which is `lib….so` or `lib….so.2.3.4` on Linux and BSD, and `….dll` on Windows. Apple platforms use the `.framework` extension of the bundle instead.
    fileprivate var executableIsSharedLibrary: Bool {
#if canImport(Darwin)
        false
#else
        guard let name = inner.executableURL?.lastPathComponent else {
            return false
        }
#if os(Windows)
        return name.lowercased().hasSuffix(".dll")
#else
        guard name.hasPrefix("lib") else {
            return false
        }
        if name.hasSuffix(".so") {
            return true
        }
        // Look for ".so." in the UTF-8 bytes, because Embedded Swift cannot search a String for a String. This finds the versioned names, such as `libExample.so.2.3.4`.
        let utf8 = name.utf8
        let bytes = utf8.span
        var index = 0
        while index + 3 < bytes.count {
            if bytes[index] == UInt8(ascii: ".") && bytes[index + 1] == UInt8(ascii: "s") && bytes[index + 2] == UInt8(ascii: "o") && bytes[index + 3] == UInt8(ascii: ".") {
                return true
            }
            index += 1
        }
        return false
#endif
#endif
    }
}

#endif // !FOUNDATION_FRAMEWORK
