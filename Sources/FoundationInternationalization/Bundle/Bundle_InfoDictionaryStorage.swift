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

internal import Synchronization

/// The contents of an Info.plist, with typed copies of the values that bundles read often.
///
/// Accessing and casting the results of `info` is fairly expensive. This keeps a cache of the typed results.
final class BundleInfoDictionaryStorage : Sendable {
    struct State : Sendable {
        var info: [String: any Sendable]
        
        var bundleIdentifier: String?
#if FOUNDATION_FRAMEWORK
        var factories: [String : any Sendable]?
        var plugInDynamicRegistration: String?
        var plugInDynamicRegisterFunction: String?
        var plugInTypes: [String : any Sendable]?
#endif
        var developmentRegion: String?
        var localizations: [String]?
        var useAppleLocalizations: Bool?
        var executable: String?
        // Legacy name for bundleExecutable
        var nsExecutable: String?
        var numericVersion: UInt32?
        var shortVersionString: String?
        var principalClass: String?
        var allowMixedLocalizations: Bool?
        var followParentLocalization: Bool?
        var nsExtension: (any Sendable)?
#if FOUNDATION_FRAMEWORK
        /// The ObjC objects that `bridgedValue(forKey:)` made, by key.
        var bridgedValues: [String : any Sendable] = [:]
        /// Every ObjC object that was returned from `bridgedValue(forKey:)` and then replaced or removed. It is only written, never read: it keeps these objects alive for the lifetime of the dictionary, because a CF "get" caller does not retain the result and can still hold it after the value changes.
        var replacedBridgedValues: [any Sendable] = []
#endif
    }
    
    let cache: Mutex<State>
    
    init(infoDictionary: [String : any Sendable]) {
        var state = State(info: infoDictionary)
        state.bundleIdentifier = infoDictionary["CFBundleIdentifier"] as? String
#if FOUNDATION_FRAMEWORK
        state.factories = infoDictionary["CFPlugInFactories"] as? [String : any Sendable]
        state.plugInDynamicRegistration = infoDictionary["CFPlugInDynamicRegistration"] as? String
        state.plugInDynamicRegisterFunction = infoDictionary["CFPlugInDynamicRegisterFunction"] as? String
        state.plugInTypes = infoDictionary["CFPlugInTypes"] as? [String : any Sendable]
#endif
        state.developmentRegion = infoDictionary["CFBundleDevelopmentRegion"] as? String
        state.localizations = infoDictionary["CFBundleLocalizations"] as? [String]
        state.useAppleLocalizations = infoDictionary["_CFBundleUseAppleLocalizations"] as? Bool
        state.executable = infoDictionary["CFBundleExecutable"] as? String
        state.nsExecutable = infoDictionary["NSExecutable"] as? String
        state.numericVersion = typedNumericVersion(infoDictionary["CFBundleNumericVersion"])
        state.shortVersionString = infoDictionary["CFBundleShortVersionString"] as? String
        state.principalClass = infoDictionary["NSPrincipalClass"] as? String // mutable!
        state.allowMixedLocalizations = infoDictionary["CFBundleAllowMixedLocalizations"] as? Bool
        state.followParentLocalization = infoDictionary["CFBundleFollowParentLocalization"] as? Bool
        state.nsExtension = infoDictionary["NSExtension"]
        self.cache = Mutex(state)
    }
    
    init() {
        cache = Mutex(State(info: [:]))
    }
    
    var count: Int {
        cache.withLock { $0.info.count }
    }
    
    // Better lookup for String keys from Swift
    subscript(key: String) -> Any? {
        // Split up the return result, so we do not cast the `any Sendable` to `Any` - that wraps a null result in NSNull
        let result = cache.withLock { $0.info[key] }
        return result
    }
    
#if FOUNDATION_FRAMEWORK
    /// The value for `key` as an ObjC object. A value is bridged once, and the same object is returned on each call.
    ///
    /// CF callers of `CFBundleGetValueForInfoDictionaryKey` and `CFBundleGetIdentifier` do not retain the result.
    func bridgedValue(forKey key: String) -> Any? {
        let result: (any Sendable)? = cache.withLock { state in
            if let existing = state.bridgedValues[key] {
                return existing
            }
            guard let value = state.info[key] else {
                return nil
            }
            let object = unsafeAssumeSendable(value as AnyObject)
            state.bridgedValues[key] = object
            return object
        }
        return result
    }
#endif
    
    var info: [String : any Sendable] {
        // Return a copy out of the lock
        cache.withLock { $0.info }
    }
    
    // MARK: - Properties
    
    var bundleIdentifier: String? {
        cache.withLock { $0.bundleIdentifier }
    }
    
#if FOUNDATION_FRAMEWORK
    var factories: [String : any Sendable]? {
        cache.withLock { $0.factories }
    }
    
    var plugInDynamicRegistration: String? {
        cache.withLock { $0.plugInDynamicRegistration }
    }
    
    var plugInDynamicRegisterFunction: String? {
        cache.withLock { $0.plugInDynamicRegisterFunction }
    }
    
    var plugInTypes: [String : any Sendable]? {
        cache.withLock { $0.plugInTypes }
    }
#endif
    
    var developmentRegion: String? {
        cache.withLock { $0.developmentRegion }
    }
    
    var localizations: [String]? {
        cache.withLock { $0.localizations }
    }
    
    var useAppleLocalizations: Bool? {
        cache.withLock { $0.useAppleLocalizations }
    }
    
    var executable: String? {
        cache.withLock { $0.executable }
    }
    
    var nsExecutable: String? {
        cache.withLock { $0.nsExecutable }
    }
    
    var numericVersion: UInt32? {
        cache.withLock { $0.numericVersion }
    }
    
    var shortVersionString: String? {
        cache.withLock { $0.shortVersionString }
    }
    
    var principalClass: String? {
        cache.withLock { $0.principalClass }
    }
    
    var allowMixedLocalizations: Bool? {
        cache.withLock { $0.allowMixedLocalizations }
    }
    
    var followParentLocalization: Bool? {
        cache.withLock { $0.followParentLocalization }
    }
    
    var nsExtension: (any Sendable)? {
        cache.withLock { $0.nsExtension }
    }
    
    // MARK: - Mutation
    
    func setValue(_ value: any Sendable, forKey key: String) {
        cache.withLock {
            $0.info[key] = value
#if FOUNDATION_FRAMEWORK
            if let replaced = $0.bridgedValues.removeValue(forKey: key) {
                $0.replacedBridgedValues.append(replaced)
            }
#endif
            
            // Update the cache.
            switch key {
            case "CFBundleIdentifier":
                $0.bundleIdentifier = $0.info["CFBundleIdentifier"] as? String
#if FOUNDATION_FRAMEWORK
            case "CFPlugInFactories":
                $0.factories = $0.info["CFPlugInFactories"] as? [String : any Sendable]
            case "CFPlugInDynamicRegistration":
                $0.plugInDynamicRegistration = $0.info["CFPlugInDynamicRegistration"] as? String
            case "CFPlugInDynamicRegisterFunction":
                $0.plugInDynamicRegisterFunction = $0.info["CFPlugInDynamicRegisterFunction"] as? String
            case "CFPlugInTypes":
                $0.plugInTypes = $0.info["CFPlugInTypes"] as? [String : any Sendable]
#endif
            case "CFBundleDevelopmentRegion":
                $0.developmentRegion = $0.info["CFBundleDevelopmentRegion"] as? String
            case "CFBundleLocalizations":
                $0.localizations = $0.info["CFBundleLocalizations"] as? [String]
            case "_CFBundleUseAppleLocalizations":
                $0.useAppleLocalizations = $0.info["_CFBundleUseAppleLocalizations"] as? Bool
            case "CFBundleExecutable":
                $0.executable = $0.info["CFBundleExecutable"] as? String
            case "NSExecutable":
                $0.nsExecutable = $0.info["NSExecutable"] as? String
            case "CFBundleNumericVersion":
                $0.numericVersion = typedNumericVersion($0.info["CFBundleNumericVersion"])
            case "CFBundleShortVersionString":
                $0.shortVersionString = $0.info["CFBundleShortVersionString"] as? String
            case "NSPrincipalClass":
                $0.principalClass = $0.info["NSPrincipalClass"] as? String
            case "CFBundleAllowMixedLocalizations":
                $0.allowMixedLocalizations = $0.info["CFBundleAllowMixedLocalizations"] as? Bool
            case "CFBundleFollowParentLocalization":
                $0.followParentLocalization = $0.info["CFBundleFollowParentLocalization"] as? Bool
            case "NSExtension":
                $0.nsExtension = $0.info["NSExtension"]
            default:
                break
            }
        }
    }
    
    func removeValue(forKey key: String) {
        cache.withLock {
            $0.info.removeValue(forKey: key)
#if FOUNDATION_FRAMEWORK
            if let replaced = $0.bridgedValues.removeValue(forKey: key) {
                $0.replacedBridgedValues.append(replaced)
            }
#endif
            
            // Update the cache.
            switch key {
            case "CFBundleIdentifier":
                $0.bundleIdentifier = nil
#if FOUNDATION_FRAMEWORK
            case "CFPlugInFactories":
                $0.factories = nil
            case "CFPlugInDynamicRegistration":
                $0.plugInDynamicRegistration = nil
            case "CFPlugInDynamicRegisterFunction":
                $0.plugInDynamicRegisterFunction = nil
            case "CFPlugInTypes":
                $0.plugInTypes = nil
#endif
            case "CFBundleDevelopmentRegion":
                $0.developmentRegion = nil
            case "CFBundleLocalizations":
                $0.localizations = nil
            case "_CFBundleUseAppleLocalizations":
                $0.useAppleLocalizations = nil
            case "CFBundleExecutable":
                $0.executable = nil
            case "NSExecutable":
                $0.nsExecutable = nil
            case "CFBundleNumericVersion":
                $0.numericVersion = nil
            case "CFBundleShortVersionString":
                $0.shortVersionString = nil
            case "NSPrincipalClass":
                $0.principalClass = nil
            case "CFBundleAllowMixedLocalizations":
                $0.allowMixedLocalizations = nil
            case "CFBundleFollowParentLocalization":
                $0.followParentLocalization = nil
            case "NSExtension":
                $0.nsExtension = nil
            default:
                break
            }
        }
    }
}

#if FOUNDATION_FRAMEWORK
@inline(__always)
private func unsafeAssumeSendable(_ object: AnyObject) -> any Sendable {
    func unsafeCast<T, U>(_ t: T) -> U {
        t as! U
    }
    return unsafeCast(object)
}

typealias BundleInfoDictionaryContents = _NSBundleInfoDictionary
#else
typealias BundleInfoDictionaryContents = BundleInfoDictionaryStorage
#endif

/// The typed copy of `CFBundleNumericVersion`. A property list reads an integer as an `Int`, and a version string is converted to a `UInt32`.
private func typedNumericVersion(_ value: Any?) -> UInt32? {
    if let version = value as? UInt32 {
        return version
    }
    if let number = value as? Int {
        return UInt32(exactly: number)
    }
    return nil
}
