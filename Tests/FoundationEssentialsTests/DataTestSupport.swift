//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2014 - 2026 Apple Inc. and the Swift project authors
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

#if canImport(Darwin)
import Darwin
#elseif canImport(Android)
@preconcurrency import Android
#elseif canImport(Glibc)
@preconcurrency import Glibc
#elseif canImport(Musl)
@preconcurrency import Musl
#elseif canImport(ucrt)
@preconcurrency import ucrt
#endif

#if FOUNDATION_FRAMEWORK
@testable import Foundation
#else
@testable import FoundationEssentials
#endif // FOUNDATION_FRAMEWORK


// A box that holds a pointer which may no longer reference valid memory
// It cannot be dereferenced and may only be used for comparison to other pointers
struct SafePointerComparison: Equatable {
    private let pointer: UnsafeRawPointer?

    init(_ pointer: UnsafeRawPointer?) {
        self.pointer = pointer
    }
}

extension Data {
    var allocationForComparison: SafePointerComparison {
        #if DATA_LEGACY_ABI
        switch _representation {
        case .empty, .inline:
            preconditionFailure("Data does not have an allocation")
        default: break
        }
        #endif
        // It is safe to escape the pointer from this closure because SafePointerComparison guarantees it will never be dereferenced
        return self.withUnsafeBytes { SafePointerComparison($0.baseAddress) }
    }
}

#if FOUNDATION_FRAMEWORK
extension NSData {
    var allocationForComparison: SafePointerComparison {
        SafePointerComparison(self.bytes)
    }
}
#endif

func expectSliceIfLegacyABI(_ data: Data, sourceLocation: SourceLocation = #_sourceLocation) {
    #if DATA_LEGACY_ABI
    switch data._representation {
    case .empty:
        Issue.record("Expected data to be slice but was empty", sourceLocation: sourceLocation)
    case .inline:
        Issue.record("Expected data to be slice but was inline of count \(data.count)", sourceLocation: sourceLocation)
    case .large:
        Issue.record("Expected data to be slice but was large of count \(data.count)", sourceLocation: sourceLocation)
    case .slice:
        return
    }
    #endif
}

func expectInlineIfLegacyABI(_ data: Data, sourceLocation: SourceLocation = #_sourceLocation) {
    #if DATA_LEGACY_ABI
    switch data._representation {
    case .empty:
        Issue.record("Expected data to be inline but was empty", sourceLocation: sourceLocation)
    case .slice:
        Issue.record("Expected data to be inline but was slice of count \(data.count)", sourceLocation: sourceLocation)
    case .large:
        Issue.record("Expected data to be inline but was large of count \(data.count)", sourceLocation: sourceLocation)
    case .inline:
        return
    }
    #endif
}

func capacity(_ data: consuming Data) -> Int {
    #if DATA_LEGACY_ABI
    switch data._representation {
    case .empty: 0
    case .inline: Data.InlineData.maximumCapacity
    case .slice(let slice): slice.capacity
    case .large(let slice): slice.capacity
    }
    #else
    data._representation._storage.capacity
    #endif
}
