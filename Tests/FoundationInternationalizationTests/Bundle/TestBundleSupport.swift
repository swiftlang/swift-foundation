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

// Helpers that the Bundle tests in this directory share.

/// A new bundle at `url` that is not shared with any other caller and is not in the cache. Symlinks in `url` are resolved.
func makeUniqueBundle(at url: URL) -> Bundle? {
#if FOUNDATION_FRAMEWORK
    Bundle._uniqueBundle(with: url, options: [])
#else
    Bundle(_uniqueURL: url)
#endif
}

extension Trait where Self == ConditionTrait {
    /// Runs the test only when the Swift implementation of Bundle is the one under test. Use it on tests that check behavior that only the Swift implementation has.
    /// On other platforms the Swift implementation is the only implementation, so the test always runs.
    static var swiftBundleImplementation: Self {
#if FOUNDATION_FRAMEWORK
        .enabled(if: swiftBundleImplementationEnabled, "Swift implementation only")
#else
        .enabled(if: true)
#endif
    }
}
