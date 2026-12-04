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

enum StringsDictValue : CustomDebugStringConvertible {
    case string(String)
    case number(Int)
    case array([StringsDictValue])
    case dictionary([String : StringsDictValue])
    // Other plist values are not supported in stringsdict; data, date
    
#if FOUNDATION_FRAMEWORK
    /// Passed into the NSString formatting API, which interprets the values as an NSDictionary of metadata.
    var configDictionary: NSObject {
        switch self {
            case .string(let string): return string as NSString
            case .number(let number): return number as NSNumber
            case .array(let array):
            let all = NSMutableArray()
            for element in array {
                all.add(element.configDictionary)
            }
            return all
        case .dictionary(let dict):
            let all = NSMutableDictionary()
            for (key, element) in dict {
                all.setObject(element.configDictionary, forKey: key as NSString)
            }
            return all
        }
    }
    
#endif
    
    var configSwiftDictionary: any Sendable {
        switch self {
            case .string(let string): return string
            case .number(let number): return number
            case .array(let array):
            let all: [any Sendable] = array.map { $0.configSwiftDictionary }
            return all
        case .dictionary(let dict):
            let all : [String : any Sendable] = dict.mapValues { $0.configSwiftDictionary }
            return all
        }
    }
    
    var debugDescription: String {
#if FOUNDATION_FRAMEWORK
        configDictionary.debugDescription
#else
        "\(configSwiftDictionary)"
#endif
    }
}
