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

// MARK: - Info Dictionary Values

/// Interpret some value from an `Info.dict` as a `Bool`. For compatibility reasons, we allow all kinds of things to be treated as boolean values.
internal func _generouslyInterpretedInfoDictionaryBoolean(_ value: (any Sendable)?) -> Bool {
    // If the value is missing, interpret as false
    guard let value else {
        return false
    }
    
    if let v = value as? Bool {
        // Use the boolean value
        return v
    } else if let v = value as? String {
        let lowercased = v.lowercased()
        return lowercased == "true" || lowercased == "yes"
    } else if let v = value as? Int {
        // 0 is false, anything else is true
        return v != 0
    } else if let v = value as? Double {
        // 0 is false, anything else is true
        return v != 0.0
    } else {
        // Don't know what this is, default to false
        return false
    }
}
