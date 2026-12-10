//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//

import Testing
import Synchronization

#if canImport(TestSupport)
import TestSupport
#endif

#if FOUNDATION_FRAMEWORK
@testable import Foundation
#elseif canImport(FoundationInternationalization)
@testable import FoundationEssentials
@testable import FoundationInternationalization
#endif // FOUNDATION_FRAMEWORK

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Android)
import Android
#endif

#if canImport(Darwin) || canImport(Glibc) || canImport(Musl) || canImport(Android)

#if FOUNDATION_FRAMEWORK
private final class StandInPrincipalClass {}
#endif

/// Tests for what a bundle does and remembers after its code is unloaded.
///
/// These tests set the state of the bundle directly, because the package has no executable to load. They use the `Bundle` API for everything else. A bundle in a test can hold a reference to a library that is always loaded, so the tests do not need an executable of their own: `dlclose` on that reference only lowers its count.
@Suite("Bundle Unload", .swiftBundleImplementation)
private struct BundleUnloadTests {
    /// Opens a reference to a library that is already loaded, as the bundle would hold after a `dlopen` of its own executable.
    private func openLoadedLibraryHandle() throws -> Int {
        let handle = try #require(dlopen(nil, RTLD_LAZY))
        return Int(bitPattern: handle)
    }

    private func withTestBundle(_ body: (Bundle) throws -> Void) throws {
        try BundleBuilder {
            InfoPlist(style: .flat, contents: ["CFBundleIdentifier" : "com.example.unload-test.\(UUID().uuidString)"])
        }.testURL { url in
            let bundle = try #require(Bundle(url: url))
            try body(bundle)
        }
    }

    /// A bundle that loaded its own code unloads it: the unload succeeds, and the bundle is not loaded afterward.
    @Test func unloadOfBundleThatLoadedItsCode() throws {
        try withTestBundle { bundle in
            let handle = try openLoadedLibraryHandle()
            bundle.inner.mutableState.withLock {
                $0.executableState = .opened(handle: handle)
#if FOUNDATION_FRAMEWORK
                $0.principalClass = StandInPrincipalClass.self
#endif
            }
            #expect(bundle.isLoaded)

            #expect(bundle.unload())

            #expect(!bundle.isLoaded)
#if FOUNDATION_FRAMEWORK
            // The principal class is a class in the code of the bundle. When the code is unloaded the class is gone, so the bundle must not return it.
            #expect(bundle.inner.principalClass == nil, "The bundle returned a principal class after its code was unloaded")
#endif
        }
    }

    /// When the bundle only found code that was already there, unloading it does not remove the code. The unload reports that, and the bundle still counts as loaded.
    @Test func unloadOfBundleThatFoundItsCode() throws {
        try withTestBundle { bundle in
            let handle = try openLoadedLibraryHandle()
            bundle.inner.mutableState.withLock {
                $0.executableState = .found(handle: handle)
#if FOUNDATION_FRAMEWORK
                $0.principalClass = StandInPrincipalClass.self
#endif
            }

            #expect(!bundle.unload())

            #expect(bundle.isLoaded)
#if FOUNDATION_FRAMEWORK
            // The code stays, so its classes stay valid and the bundle keeps its principal class.
            #expect(bundle.inner.principalClass == StandInPrincipalClass.self)
#endif
        }
    }

    /// Unloading a bundle that is not loaded changes nothing.
    @Test func unloadOfBundleThatIsNotLoaded() throws {
        try withTestBundle { bundle in
            #expect(!bundle.isLoaded)
            #expect(bundle.unload())
            #expect(!bundle.isLoaded)
        }
    }
}

#endif // canImport(Darwin) || canImport(Glibc) || canImport(Musl) || canImport(Android)
