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

/// Each line names a member of `Bundle` with the type that it has on Apple platforms. The file compiles against `NSBundle` in the framework and against the Swift implementation everywhere else, so a member with a different name, argument label, type or optionality stops one of the two builds from compiling.
@Suite("Bundle API Shape")
private struct BundleAPIShapeTests {
    @Test func initializers() {
        let _: (String) -> Bundle? = Bundle.init(path:)
        let _: (URL) -> Bundle? = Bundle.init(url:)
        let _: (String) -> Bundle? = Bundle.init(identifier:)
    }

    @Test func classMembers() {
        let _: Bundle = Bundle.main
        let _: [Bundle] = Bundle.allBundles
        let _: [Bundle] = Bundle.allFrameworks
        let _: ([String]) -> [String] = Bundle.preferredLocalizations(from:)
        let _: ([String], [String]?) -> [String] = Bundle.preferredLocalizations(from:forPreferences:)
        let _: (String?, String?, String?, URL) -> URL? = Bundle.url(forResource:withExtension:subdirectory:in:)
        let _: (String?, String?, URL) -> [URL]? = Bundle.urls(forResourcesWithExtension:subdirectory:in:)
        let _: (String?, String?, String) -> String? = Bundle.path(forResource:ofType:inDirectory:)
        let _: (String?, String) -> [String] = Bundle.paths(forResourcesOfType:inDirectory:)
    }

    @Test func properties() {
        let _: KeyPath<Bundle, [String : Any]?> = \Bundle.infoDictionary
        let _: KeyPath<Bundle, [String : Any]?> = \Bundle.localizedInfoDictionary
        let _: KeyPath<Bundle, String?> = \Bundle.bundleIdentifier
        let _: KeyPath<Bundle, Bool> = \Bundle.isLoaded
        let _: KeyPath<Bundle, URL> = \Bundle.bundleURL
        let _: KeyPath<Bundle, URL?> = \Bundle.resourceURL
        let _: KeyPath<Bundle, URL?> = \Bundle.executableURL
        let _: KeyPath<Bundle, URL?> = \Bundle.privateFrameworksURL
        let _: KeyPath<Bundle, URL?> = \Bundle.sharedFrameworksURL
        let _: KeyPath<Bundle, URL?> = \Bundle.sharedSupportURL
        let _: KeyPath<Bundle, URL?> = \Bundle.builtInPlugInsURL
        let _: KeyPath<Bundle, String> = \Bundle.bundlePath
        let _: KeyPath<Bundle, String?> = \Bundle.resourcePath
        let _: KeyPath<Bundle, String?> = \Bundle.executablePath
        let _: KeyPath<Bundle, String?> = \Bundle.privateFrameworksPath
        let _: KeyPath<Bundle, String?> = \Bundle.sharedFrameworksPath
        let _: KeyPath<Bundle, String?> = \Bundle.sharedSupportPath
        let _: KeyPath<Bundle, String?> = \Bundle.builtInPlugInsPath
        let _: KeyPath<Bundle, [String]> = \Bundle.localizations
        let _: KeyPath<Bundle, [String]> = \Bundle.preferredLocalizations
        let _: KeyPath<Bundle, String?> = \Bundle.developmentLocalization
    }

    @Test func loading() {
        let _: (Bundle) -> () -> Bool = Bundle.load
        let _: (Bundle) -> () -> Bool = Bundle.unload
        let _: (Bundle) -> () throws -> Void = Bundle.preflight
        let _: (Bundle) -> () throws -> Void = Bundle.loadAndReturnError
    }

    @Test func urlsAndPaths() {
        let _: (Bundle) -> (String) -> URL? = Bundle.url(forAuxiliaryExecutable:)
        let _: (Bundle) -> (String) -> String? = Bundle.path(forAuxiliaryExecutable:)
        let _: (Bundle) -> (String?, String?) -> URL? = Bundle.url(forResource:withExtension:)
        let _: (Bundle) -> (String?, String?, String?) -> URL? = Bundle.url(forResource:withExtension:subdirectory:)
        let _: (Bundle) -> (String?, String?, String?, String?) -> URL? = Bundle.url(forResource:withExtension:subdirectory:localization:)
        let _: (Bundle) -> (String?, String?) -> [URL]? = Bundle.urls(forResourcesWithExtension:subdirectory:)
        let _: (Bundle) -> (String?, String?, String?) -> [URL]? = Bundle.urls(forResourcesWithExtension:subdirectory:localization:)
        let _: (Bundle) -> (String?, String?) -> String? = Bundle.path(forResource:ofType:)
        let _: (Bundle) -> (String?, String?, String?) -> String? = Bundle.path(forResource:ofType:inDirectory:)
        let _: (Bundle) -> (String?, String?, String?, String?) -> String? = Bundle.path(forResource:ofType:inDirectory:forLocalization:)
        let _: (Bundle) -> (String?, String?) -> [String] = Bundle.paths(forResourcesOfType:inDirectory:)
        let _: (Bundle) -> (String?, String?, String?) -> [String] = Bundle.paths(forResourcesOfType:inDirectory:forLocalization:)
    }

    @Test func classesAndImages() {
        let _: (AnyClass) -> Bundle = Bundle.init(for:)
        let _: (UnsafeRawPointer) -> Bundle? = Bundle.init(_dsoHandle:)
        let _: (Bundle) -> (String) -> AnyClass? = Bundle.classNamed
        let _: KeyPath<Bundle, AnyClass?> = \Bundle.principalClass
#if canImport(Darwin)
        let _: KeyPath<Bundle, URL?> = \Bundle.appStoreReceiptURL
#endif
        let _: KeyPath<Bundle, String> = \Bundle.description
    }

    @Test func strings() {
        let _: (Bundle) -> (String) -> Any? = Bundle.object(forInfoDictionaryKey:)
        let _: (Bundle) -> (String, String?, String?) -> String = Bundle.localizedString(forKey:value:table:)
        let _: (Bundle) -> (String, String?, String?, [Locale.Language]) -> String = Bundle.localizedString(forKey:value:table:localizations:)
    }
}
