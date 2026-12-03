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

#if FOUNDATION_FRAMEWORK

/*
 This file is for Foundation.framework only parts of Bundle.
*/
internal import _ForSwiftFoundation

internal func _isValidSpecialCase(_ value: Substring) -> Bool {
    // NOTE: Adding any special case to this check must be paired with adding the suffix in InfoDictionary's special case key handling
#if os(macOS) || targetEnvironment(exclaveKit)
#else
    // This special case key overrides the base key when the region on the device is set to China
    if value == "CH" {
        return _NSBundleSpecialCaseCheck()
    }
#endif
    return false
}

#endif // FOUNDATION_FRAMEWORK
