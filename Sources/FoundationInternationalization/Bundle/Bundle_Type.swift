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

/// The Swift implementation of a bundle, for platforms without NSBundle.
///
/// Foundation.framework implements `Bundle` as the ObjC class `NSBundle` (see `Bundle_ObjC.swift`). Everywhere else this class stands in for it inside swift-foundation, and a client such as swift-corelibs-foundation builds its public `Bundle` on top of it.
///
/// The members follow the public API of `Bundle` on Apple platforms: the same names, argument labels, types and optionality. Only the access level differs. `BundleCache` uniques the bundles by path, so a `Bundle` is a handle to the one `BundleInner` of its path. Two handles of the same bundle are equal, but they are not the same object.
package final class Bundle : Hashable, Sendable {
    let inner: BundleInner

    init(inner: BundleInner) {
        self.inner = inner
    }

    // MARK: - Hashable

    package static func == (lhs: Bundle, rhs: Bundle) -> Bool {
        lhs.inner === rhs.inner
    }

    package func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(inner))
    }

    // MARK: - Initializers

    /// Returns `nil` if there is no bundle at `path`. Bundles are uniqued by path, so a bundle that exists already is shared.
    package init?(path: String) {
        guard let bundle = try? BundleCache.cache.bundle(at: path, mode: .normal, options: [.resolvingSymlinks], filteredInfoKeyPaths: nil) else {
            return nil
        }
        inner = bundle.inner
    }

    package convenience init?(url: URL) {
        self.init(path: url.fileSystemPath())
    }

    /// Returns `nil` if no bundle with `identifier` has been created yet.
    package init?(identifier: String) {
        guard let bundle = BundleCache.cache.bundle(forIdentifier: identifier, hint: nil) else {
            return nil
        }
        inner = bundle.inner
    }

    /// A new bundle that is not shared with any other caller and is not in the cache. For tests.
    static func uniqueBundle(url: URL) -> Bundle? {
        try? BundleCache.cache.bundle(at: url.fileSystemPath(), mode: .unique, options: [], filteredInfoKeyPaths: nil)
    }

    // MARK: - Main and Other Bundles

    package static var main: Bundle {
        guard let main = BundleCache.cache.main else {
            // We cannot tolerate a nil main bundle. This happens only if even the fallback main bundle at / cannot be created; the log has the reason.
            fatalError("Unable to create main bundle or the fallback main bundle at /")
        }
        return main
    }

    /// The main bundle and the bundles that are not frameworks
    package static var allBundles: [Bundle] {
        BundleCache.cache.allBundles
    }

    package static var allFrameworks: [Bundle] {
        BundleCache.cache.allFrameworks
    }

    // MARK: - Loading

    package func load() -> Bool {
        do {
            try loadAndReturnError()
            return true
        } catch {
            return false
        }
    }

    package var isLoaded: Bool {
        inner.executableIsLoaded
    }

    package func unload() -> Bool {
        // Returns false when this bundle did not load the code, which stays loaded
        inner.unload(currentlyUnloadingPlugins: false)
    }

    package func preflight() throws {
        try inner.preflight()
    }

    package func loadAndReturnError() throws {
        try inner.load(global: true, blocking: true, setUpClasses: true)
    }

    // MARK: - Info Dictionary

#if !hasFeature(Embedded)
    // Embedded Swift cannot convert the `any Sendable` values of the Info.plist to `Any`
    package var infoDictionary: [String : Any]? {
        inner.infoDictionaryContents
    }

    package var localizedInfoDictionary: [String : Any]? {
        inner.localizedInfoDictionaryContents
    }
#endif

    package var bundleIdentifier: String? {
        inner.bundleIdentifier
    }

    package func object(forInfoDictionaryKey key: String) -> Any? {
        inner.object(forInfoDictionaryKey: key)
    }

    // MARK: - Interior URLs

    package var bundleURL: URL {
        inner.url
    }

    package var resourceURL: URL? {
        inner.resourcesDirectoryURL
    }

    package var executableURL: URL? {
        inner.executableURL
    }

    package func url(forAuxiliaryExecutable executableName: String) -> URL? {
        inner.url(forAuxiliaryExecutable: executableName)
    }

    package var privateFrameworksURL: URL? {
        inner.privateFrameworksURL
    }

    package var sharedFrameworksURL: URL? {
        inner.sharedFrameworksURL
    }

    package var sharedSupportURL: URL? {
        inner.sharedSupportURL
    }

    package var builtInPlugInsURL: URL? {
        inner.builtInPlugInsURL
    }

    // MARK: - Interior Paths

    package var bundlePath: String {
        inner.path
    }

    package var resourcePath: String? {
        inner.resourcesDirectoryURL?.fileSystemPath()
    }

    package var executablePath: String? {
        inner.executableURL?.fileSystemPath()
    }

    package func path(forAuxiliaryExecutable executableName: String) -> String? {
        inner.url(forAuxiliaryExecutable: executableName)?.fileSystemPath()
    }

    package var privateFrameworksPath: String? {
        inner.privateFrameworksURL?.fileSystemPath()
    }

    package var sharedFrameworksPath: String? {
        inner.sharedFrameworksURL?.fileSystemPath()
    }

    package var sharedSupportPath: String? {
        inner.sharedSupportURL?.fileSystemPath()
    }

    package var builtInPlugInsPath: String? {
        inner.builtInPlugInsURL?.fileSystemPath()
    }

    // MARK: - URL Based Resources

    // The lookup of a nil or empty name with a type gives the first resource of that type. A lookup with neither a name nor a type finds nothing.

    package static func url(forResource name: String?, withExtension ext: String?, subdirectory subpath: String?, in bundleURL: URL) -> URL? {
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

    package static func urls(forResourcesWithExtension ext: String?, subdirectory subpath: String?, in bundleURL: URL) -> [URL]? {
        BundleInner.urls(forResourcesOfType: ext, subdirectory: subpath, at: bundleURL)
    }

    package func url(forResource name: String?, withExtension ext: String?) -> URL? {
        url(forResource: name, withExtension: ext, subdirectory: nil)
    }

    package func url(forResource name: String?, withExtension ext: String?, subdirectory subpath: String?) -> URL? {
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
    package func url(forResource name: String?, withExtension ext: String?, subdirectory subpath: String?, localization localizationName: String?) -> URL? {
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
    package func urls(forResourcesWithExtension ext: String?, subdirectory subpath: String?) -> [URL]? {
        inner.urls(forResourcesOfType: ext, subdirectory: subpath, languageSearchList: .inBundle)
    }

    package func urls(forResourcesWithExtension ext: String?, subdirectory subpath: String?, localization localizationName: String?) -> [URL]? {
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

    package static func path(forResource name: String?, ofType ext: String?, inDirectory bundlePath: String) -> String? {
        if name?.isEmpty ?? true && ext?.isEmpty ?? true {
            return nil
        }

        let bundleURL = URL(filePath: bundlePath, directoryHint: .isDirectory)
        // A path has no trailing slash, even for a directory resource
        return url(forResource: name, withExtension: ext, subdirectory: nil, in: bundleURL)?.fileSystemPath()
    }

    package static func paths(forResourcesOfType ext: String?, inDirectory bundlePath: String) -> [String] {
        let bundleURL = URL(filePath: bundlePath, directoryHint: .isDirectory)
        guard let urls = BundleInner.urls(forResourcesOfType: ext, subdirectory: nil, at: bundleURL) else {
            return []
        }
        // A path has no trailing slash, even for a directory resource
        return urls.map { $0.fileSystemPath() }
    }

    package func path(forResource name: String?, ofType ext: String?) -> String? {
        path(forResource: name, ofType: ext, inDirectory: nil)
    }

    package func path(forResource name: String?, ofType ext: String?, inDirectory subpath: String?) -> String? {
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

    package func path(forResource name: String?, ofType ext: String?, inDirectory subpath: String?, forLocalization localizationName: String?) -> String? {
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

    package func paths(forResourcesOfType ext: String?, inDirectory subpath: String?) -> [String] {
        inner.paths(forResourcesOfType: ext, subdirectory: subpath, languageSearchList: .inBundle)
    }

    package func paths(forResourcesOfType ext: String?, inDirectory subpath: String?, forLocalization localizationName: String?) -> [String] {
        inner.paths(forResourcesOfType: ext, subdirectory: subpath, languageSearchList: languageSearchList(forLocalization: localizationName))
    }

    // MARK: - Localized Strings

    package func localizedString(forKey key: String, value: String?, table tableName: String?) -> String {
        // This does not perform bundle matching on the argument
        inner.localizedString(forKey: key, defaultValue: value, tableName: tableName, localization: nil)
    }

    /// Looks up a localized string for the best match of `localizations` among the localizations of the bundle.
    package func localizedString(forKey key: String, value: String?, table tableName: String?, localizations: [Locale.Language]) -> String {
#if ICU
        let localizationStrings = localizations.map { $0.minimalIdentifier }
#else
        // Without ICU, use each language's identifier as it is, without minimizing it
        let localizationStrings = localizations.map { $0.components.identifier }
#endif
        return inner.localizedString(forKey: key, defaultValue: value, tableName: tableName, localizations: localizationStrings)
    }

    /// Looks up a localized string in exactly `localization`, with no bundle localization matching. A `nil` localization uses the bundle's default lookup.
    package func localizedString(forKey key: String, value: String?, table tableName: String?, localization: String?) -> String {
        inner.localizedString(forKey: key, defaultValue: value, tableName: tableName, localization: localization)
    }

    /// All the strings of a table in exactly `localization`, with no bundle localization matching.
    package func localizedStrings(forTable tableName: String?, localization: String?) -> [String : String] {
        inner.localizedStrings(forTable: tableName, localization: localization)
    }

    // MARK: - Localizations

    package var localizations: [String] {
        inner.bundleLocalizations
    }

    package var developmentLocalization: String? {
        inner.developmentRegion
    }

    /// A subset of this bundle's localizations, re-ordered into the preferred order for this process's current execution environment.
    package var preferredLocalizations: [String] {
        Self.preferredLocalizations(from: inner.bundleLocalizations)
    }

    package static func preferredLocalizations(from localizationsArray: [String]) -> [String] {
        BundleLocale.preferredLocalizations(from: localizationsArray)
    }

    package static func preferredLocalizations(from localizationsArray: [String], forPreferences preferencesArray: [String]?) -> [String] {
        BundleLocale.localizationsForPreferences(localizationsArray, preferredLocalizations: preferencesArray)
    }

    // MARK: - Compatibility

    // These are the checks of what an app was linked against. Apps are always new here.

    static var compatibility1: Bool { false }
    static var compatibility2: Bool { false }
}

#endif // !FOUNDATION_FRAMEWORK
