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
internal import _ForSwiftFoundation
internal import MachO_Private.dyld
#endif
#if canImport(os)
internal import os
#endif

// A localized value that is not a plain string: a list of rules, or a value that this code does not resolve. Plain strings are kept apart, in `StringsDict.strings`.
enum LocalizedStringType {
    case rules(StringsDict.Rules)
    case unresolved(StringsDictValue)
}

struct StringsDict {
    struct Rules {
        var variableWidthRule: VariableWidth?
        var localizedFormatRule: LocalizedFormat?
        var deviceSpecificRule: DeviceSpecific?
        var unresolvedRule: StringsDictValue?
        
        var resolved: String? {
            // resolve in this order.
            // 1. resolve platform-specific
            // 2. resolve localized format
            // 3. resolve variable width
            return if let deviceSpecificRule {
                deviceSpecificRule.string
            } else if let localizedFormatRule {
                localizedFormatRule.string
            } else if let variableWidthRule {
                variableWidthRule.string
            } else {
                // Unknown rules.
                nil
            }
        }
        
        init(stringsDictValue: StringsDictValue) throws {
            guard case let .dictionary(decodedRules) = stringsDictValue else {
                throw StringsDictError.invalidValue("Unsupported type of property list value in stringsdict")
            }

            // Check for all of the keys we know how to parse.
            // We do not loop through all keys, because many of them are simply arguments for things like NSStringLocalizedFormatKey. Those are not rules themselves, but are embedded in the localizedFormat rule if present.
            
            // NSStringLocalizedFormatKey
            if let localizedFormatValue = decodedRules[LocalizedFormat.stringsDictKey] {
                let rule = try LocalizedFormat(stringsDictValue: localizedFormatValue, containingStringsDictValue: stringsDictValue)
                localizedFormatRule = rule
            }
            
            // NSStringVariableWidthRuleType
            if let variableWidth = decodedRules[VariableWidth.stringsDictKey] {
                let rule = try VariableWidth(stringsDictValue: variableWidth)
                variableWidthRule = rule
            }
            
            // NSStringDeviceSpecificRuleType
            if let deviceSpecific = decodedRules[DeviceSpecific.stringsDictKey] {
                let rule = try DeviceSpecific(stringsDictValue: deviceSpecific)
                deviceSpecificRule = rule
            }
            
            if localizedFormatRule == nil && variableWidthRule == nil && deviceSpecificRule == nil {
                unresolvedRule = stringsDictValue
            }
        }
    }

    // aka NSStringVariableWidthRuleType
    struct VariableWidth {
        static let stringsDictKey = "NSStringVariableWidthRuleType"
        
        enum Kind {
            /// A variable width mapped to an unformatted `String` value.
            case string(String)

            /// A variable width mapped to an formatted `String` value.
            case localizedFormat(LocalizedFormat)
        }

        var rules: [String : Kind]?
        
        init(rules: [String : Kind]) {
            self.rules = rules
        }
        
        /// Return the `NSString` subclass for variable width strings.
        var string: String? {
#if targetEnvironment(exclaveKit) || !FOUNDATION_FRAMEWORK
            // There is no localization here, and no variable width string class
            return nil
#else
            guard let rules else {
                return nil
            }
            
            guard !rules.isEmpty else {
                return nil
            }

            let variableWidthDictionary = rules.mapValues {
                return switch $0 {
                case .string(let string): string as NSString
                case .localizedFormat(let localizedFormat): localizedFormat.formatConfiguration
                }
            }

            // TODO: Consider rewriting this helper type in Swift; but it does rely on dynamic types for the rules.
            return __NSVariableWidthString(widthVariants: variableWidthDictionary) as String
#endif
        }
        
        init(stringsDictValue: StringsDictValue) throws {
            guard case let .dictionary(widthTable) = stringsDictValue else {
                throw StringsDictError.invalidValue("Value for \(VariableWidth.stringsDictKey) is not a dictionary")
            }
            
            if widthTable.isEmpty {
                // Old code would replace with a value from the original strings table. Here, we just fail.
                rules = nil
            } else {
                rules = try widthTable.compactMapValues { v in
                    // The keys are strings which have integer values. The Foundation variable width NSString subclass expects strings.
                    if case let .string(string) = v {
                        return .string(string)
                    } else if case let .dictionary(dictionary) = v {
                        if let localizedFormatValue = dictionary[LocalizedFormat.stringsDictKey] {
                            return try .localizedFormat(.init(stringsDictValue: localizedFormatValue, containingStringsDictValue: stringsDictValue))
                        } else {
#if canImport(os)
                            Logger(bundleResourceLog).debug("Value for \(LocalizedFormat.stringsDictKey) in width table in stringsdict was not a dictionary")
#endif
                            return nil
                        }
                    } else {
#if canImport(os)
                        Logger(bundleResourceLog).debug("Value for width table in stringsdict was not a string or dictionary")
#endif
                        return nil
                    }
                }
            }
        }
    }

    struct LocalizedFormat {
        static let stringsDictKey = "NSStringLocalizedFormatKey"
        
        let localizedFormatValue: String
        
#if FOUNDATION_FRAMEWORK
        /// The whole dictionary that contains the NSLocalizedFormatKey key and value, plus all the arguments
        let formatConfiguration: NSObject
#endif
        
        var string: String? {
#if targetEnvironment(exclaveKit) || !FOUNDATION_FRAMEWORK
            // There is no localization here, and no localized format string class
            return nil
#else
            let baseString: String
            if let localizedBase = localizedFormatValue as? __NSLocalizedString {
                baseString = localizedBase.baseString()
            } else {
                baseString = localizedFormatValue
            }
            
            // TODO: Fixup this initializer so we don't need to pass a bare dictionary in
            let localizedString = __NSLocalizedString(string: baseString, withFormatConfiguration: formatConfiguration as? [AnyHashable : Any] ?? [:])
            return localizedString as String
#endif
        }
        
        init(stringsDictValue: StringsDictValue, containingStringsDictValue: StringsDictValue) throws {
            guard case let .string(localizedFormat) = stringsDictValue else {
                throw StringsDictError.invalidValue("Value for \(LocalizedFormat.stringsDictKey) is not a string")
            }

            // CFString needs the entire decoded rules dictionary to parse out the various format arguments
            localizedFormatValue = localizedFormat
#if FOUNDATION_FRAMEWORK
            formatConfiguration = containingStringsDictValue.configDictionary
#endif
        }
    }

    struct DeviceSpecific {
        static let stringsDictKey = "NSStringDeviceSpecificRuleType"
        
        enum Kind {
            /// A device name mapped to an unformatted `String` value.
            case string(String)

            /// A device name mapped to a localized, formatted `String` value.
            case localizedFormat(LocalizedFormat)
            
            /// A device name mapped to a variable-width table.
            case variableWidth(VariableWidth)
            
            var string: String? {
                switch self {
                case .string(let string): string
                case .localizedFormat(let localizedFormat): localizedFormat.string
                case .variableWidth(let variableWidth): variableWidth.string
                }
            }
        }
        
        let deviceConfiguration: [String : Kind]
        
        /// Resolve the string for the current platform.
        var string: String? {
            // We don't call ProductAndPlatform.productName on all platforms, because on non-iOS devices it has always returned an empty string. This is used for resource lookups, and changing it may cause a binary compatibility issue.

            var deviceName: String?
#if os(macOS)
            // On a Mac, the deviceName is always mac. This a device, not an OS, so it's not "macos".
            deviceName = "mac"
            if Bundle.compatibleAppFollowsiOSBehavior {
                // Follow iOS behavior (iPad apps on macOS)
                deviceName = ProductAndPlatform.productName
            }
#elseif os(visionOS)
            deviceName = "visionos"
            if Bundle.compatibleAppFollowsiOSBehavior {
                // For compatible apps, follow iOS behavior
                deviceName = ProductAndPlatform.productName
            }
#elseif os(iOS)
            // On iOS, this can be "ipod" "iphone" "ipad", etc.
            deviceName = ProductAndPlatform.productName
#elseif os(watchOS)
            deviceName = "applewatch"
#elseif os(tvOS)
            deviceName = ProductAndPlatform.productName
#endif
            
            var resolvedValue: String?
            
            // Replace result with platform-specific string, if we find one.
            if !deviceConfiguration.isEmpty {
                if let deviceName {
                    // and we have to be on a known device
                    resolvedValue = deviceConfiguration[deviceName]?.string
#if os(macOS) || os(visionOS)
                    // Compatible apps fall back to the iPad value
                    if resolvedValue == nil && Bundle.isCompatibleApp {
                        resolvedValue = deviceConfiguration["ipad"]?.string
                    }
#elseif os(iOS)
                    // Fall back to "iphone" if there is a value for "iphone" in the table.
                    if resolvedValue == nil && (deviceName == "ipod" || deviceName == "ipad") {
                        resolvedValue = deviceConfiguration["iphone"]?.string
                    }
#endif
                }
                
                if resolvedValue == nil {
                    resolvedValue = deviceConfiguration["other"]?.string
                }
            }

            return resolvedValue
        }
        
        init(stringsDictValue: StringsDictValue) throws {
            guard case let .dictionary(deviceTable) = stringsDictValue else {
                throw StringsDictError.invalidValue("Value for \(DeviceSpecific.stringsDictKey) is not a dictionary")
            }
            
            deviceConfiguration = try deviceTable.compactMapValues { oneDeviceValue in
                if case let .string(string) = oneDeviceValue {
                    return .string(string)
                } else if case let .dictionary(dictionary) = oneDeviceValue {
                    // Check for a localized format or variable width entry
                    if let localizedFormatValue = dictionary[LocalizedFormat.stringsDictKey] {
                        let rule = try LocalizedFormat(stringsDictValue: localizedFormatValue, containingStringsDictValue: stringsDictValue)
                        return .localizedFormat(rule)
                    }
                    
                    if let variableWidth = dictionary[VariableWidth.stringsDictKey] {
                        let rule = try VariableWidth(stringsDictValue: variableWidth)
                        return .variableWidth(rule)
                    }
                }
                
                // else, ignore the value
                return nil
            }
        }
    }
        
    /// The keys whose value is a plain string.
    let strings: [String : String]

    /// The keys whose value is a set of rules, or is not resolved here.
    let rules: [String : LocalizedStringType]

    init() {
        strings = [:]
        rules = [:]
    }
    
    init(key: String, localizedString: String) {
        strings = [key: localizedString]
        rules = [:]
    }

    init(strings: [String : String], rules: [String : LocalizedStringType]) {
        self.strings = strings
        self.rules = rules
    }
    
    /// Adds what this table has for `keyPaths`, or everything if that is nil, to `result` and `unresolved`. A key that `result` already has keeps its value. Returns whether this table had any of the keys.
    func ingestResult(forKeys keyPaths: Set<String>?, into result: inout [String : String], unresolved: inout [String : any Sendable]) -> Bool {
        var success = false
        
        if let keyPaths {
            for k in keyPaths {
                if let string = strings[k] {
                    if result[k] == nil {
                        result[k] = string
                    }
                    // Found at least one
                    success = true
                } else if let rule = rules[k] {
                    ingest(rule, forKey: k, into: &result, unresolved: &unresolved)
                    success = true
                }
            }
            return success
        }

        if !strings.isEmpty {
            if result.isEmpty {
                // Nothing to keep or compete with, so the table is the result. The dictionary is copied only if one of them is changed later.
                result = strings
            } else {
                result.merge(strings) { existing, _ in existing }
            }
            success = true
        }
        for (k, rule) in rules {
            ingest(rule, forKey: k, into: &result, unresolved: &unresolved)
            // Found at least one
            success = true
        }
        
        return success
    }

    private func ingest(_ rule: LocalizedStringType, forKey k: String, into result: inout [String : String], unresolved: inout [String : any Sendable]) {
        switch rule {
        case .rules(let rules):
            if result[k] == nil {
                result[k] = rules.resolved
            }
        case .unresolved(let u):
            if unresolved[k] == nil {
                unresolved[k] = u.configSwiftDictionary
            }
        }
    }
}
