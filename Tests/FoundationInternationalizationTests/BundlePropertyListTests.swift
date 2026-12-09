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

#if canImport(TestSupport)
import TestSupport
#endif

#if FOUNDATION_FRAMEWORK
@testable import Foundation
#elseif canImport(FoundationInternationalization)
@testable import FoundationEssentials
@testable import FoundationInternationalization
#endif // FOUNDATION_FRAMEWORK

@Suite("Bundle Property Lists")
private struct BundlePropertyListTests {
    // MARK: - Booleans

    @Test func generousBooleans() {
        #expect(_generouslyInterpretedInfoDictionaryBoolean(true))
        #expect(!_generouslyInterpretedInfoDictionaryBoolean(false))
        #expect(_generouslyInterpretedInfoDictionaryBoolean("YES"))
        #expect(_generouslyInterpretedInfoDictionaryBoolean("yes"))
        #expect(_generouslyInterpretedInfoDictionaryBoolean("True"))
        #expect(!_generouslyInterpretedInfoDictionaryBoolean("NO"))
        #expect(!_generouslyInterpretedInfoDictionaryBoolean("1"))
        #expect(_generouslyInterpretedInfoDictionaryBoolean(1))
        #expect(!_generouslyInterpretedInfoDictionaryBoolean(0))
        #expect(_generouslyInterpretedInfoDictionaryBoolean(0.5))
        #expect(!_generouslyInterpretedInfoDictionaryBoolean(0.0))
        #expect(!_generouslyInterpretedInfoDictionaryBoolean(nil))
        #expect(!_generouslyInterpretedInfoDictionaryBoolean([1, 2]))
    }
}
