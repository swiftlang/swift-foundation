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

#if FOUNDATION_FRAMEWORK

#if canImport(FoundationEssentials)
import FoundationEssentials
#endif

#if canImport(os)
internal import os
#endif

// Adds more help from the compiler around a bare UUID for factory IDs, especially to distinguish them from type IDs.
struct PlugInFactoryID : Sendable, Hashable, RawRepresentable, CustomStringConvertible {
    var rawValue: UUID
    
    var description: String {
        rawValue.description
    }

    init(rawValue: UUID) {
        self.rawValue = rawValue
    }
    
    init?(uuidString: String, debugIdentifier: String?) {
        guard let uuid = UUID(uuidString: uuidString) else {
#if canImport(os)
            Logger(plugInLog).error("Bundle \(debugIdentifier ?? "<unknown>", privacy: .public) contains a factory ID which is not a valid UUID. Not registering.")
#endif
            return nil
        }
        self.rawValue = uuid
    }
    
    init?(plistEntry: Any, debugIdentifier: String?) {
        guard let str = plistEntry as? String else {
#if canImport(os)
            Logger(plugInLog).error("Bundle \(debugIdentifier ?? "<unknown>", privacy: .public) contains a factory ID which is not a string. Not registering.")
#endif
            return nil
        }
        self.init(uuidString: str, debugIdentifier: debugIdentifier)
    }
}

struct PlugInTypeID : Sendable, Hashable, RawRepresentable, CustomStringConvertible {
    var rawValue: UUID
    
    var description: String {
        rawValue.description
    }
    
    init(rawValue: UUID) {
        self.rawValue = rawValue
    }
    
    init?(uuidString: String, debugIdentifier: String?) {
        guard let uuid = UUID(uuidString: uuidString) else {
#if canImport(os)
            Logger(plugInLog).error("Bundle \(debugIdentifier ?? "<unknown>", privacy: .public) contains a type ID which is not a valid UUID. Not registering.")
#endif
            return nil
        }
        self.rawValue = uuid
    }
    
    init?(plistEntry: Any, debugIdentifier: String?) {
        guard let str = plistEntry as? String else {
#if canImport(os)
            Logger(plugInLog).error("Bundle \(debugIdentifier ?? "<unknown>", privacy: .public) contains a type ID which is not a string. Not registering.")
#endif
            return nil
        }
        self.init(uuidString: str, debugIdentifier: debugIdentifier)
    }
}

#endif // FOUNDATION_FRAMEWORK
