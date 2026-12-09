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
internal import MachO
internal import MachO_Private.dyld
#endif
#if canImport(os)
internal import os
#endif

// MARK: - Localized Info Dictionary

struct LocalizedInfoDictionary : Sendable {
    // TODO: Resolve 'Sendable' warning
    let contents: [String : any Sendable]

#if FOUNDATION_FRAMEWORK
    /// `contents` as an `NSDictionary`, made once. ObjC and CF callers get this same object each time, instead of bridging it each time.
    nonisolated(unsafe) let bridgedContents: NSDictionary
#endif

    /// Initialize from an existing dictionary.
    /// This method will postprocess the contents per normal Info.dictionary rules. As this is a localized version, we will also parse Markdown.
    /// If `keeping` is not nil, only those key paths are kept (see `keeping(_:in:forceCompatibleApp:)`). This is applied after the overrides, and before Markdown parsing.
    init(localizedContents initialContents: [String : any Sendable], other: [String : any Sendable]?, localization: String?, forceCompatibleApp: Bool, forceMarkdownParsing: Bool, bundleLocalizations: [String]?, keeping requestedKeyPaths: Set<InfoPlistKeyPath>? = nil) {
        var combinedContents = initialContents
        if let other, !other.isEmpty {
            combinedContents.merge(other) { (_, new) in new }
        }
        
        var postProcessed = InfoDictionary.processInfoDictionary(combinedContents, treatAsCompatibleApp: forceCompatibleApp)
        if let requestedKeyPaths {
            postProcessed = Self.keeping(requestedKeyPaths, in: postProcessed, forceCompatibleApp: forceCompatibleApp)
        }
        let markdownProcessed = Self.parseLocalizedInfoPlistMarkdownValues(forceMarkdownParsing: forceMarkdownParsing, bundleLocalizations: bundleLocalizations, unparsedLocalInfoDict: postProcessed, localization: localization)
        contents = markdownProcessed
#if FOUNDATION_FRAMEWORK
        bridgedContents = NSDictionary(dictionary: markdownProcessed)
#endif
    }
    
    // MARK: - Filtering

    /// Keeps the entries of `contents` that are named by `keyPaths`, and for a key path that goes into a dictionary, only the part of the value that it names.
    ///
    /// The entry that supplied the value of a requested key is kept as well, so a request for `Key` can also return `Key-macos`. This is what filtering the loctable while reading it does.
    private static func keeping(_ keyPaths: Set<InfoPlistKeyPath>, in contents: [String : any Sendable], forceCompatibleApp: Bool) -> [String : any Sendable] {
        var result: [String : any Sendable] = [:]
        for (key, value) in contents {
            let baseKey = InfoDictionary.isSpecialCaseKey(key) ?? PlatformAndProductKey(fullKey: key, forceCompatibleApp: forceCompatibleApp)?.baseKey ?? key
            var remainders: [ArraySlice<Substring>] = []
            for keyPath in keyPaths {
                if let first = keyPath.components.first, componentMatches(first, baseKey) {
                    remainders.append(keyPath.components.dropFirst())
                }
            }
            if !remainders.isEmpty {
                result[key] = prune(value, keeping: remainders)
            }
        }
        return result
    }

    /// `component` is a key, `*` for any key, or a prefix followed by `*`.
    private static func componentMatches(_ component: Substring, _ key: String) -> Bool {
        if component == "*" {
            return true
        } else if component.utf8.last == UInt8(ascii: "*") {
            return key.hasPrefix(component.dropLast())
        } else {
            return component == key
        }
    }

    /// Each of `remainders` is what is left of a key path below this value. A key path with nothing left names the whole value.
    // TODO: Arrays are kept whole, so a key path with an array index returns more than the filter would when it reads a property list
    private static func prune(_ value: any Sendable, keeping remainders: [ArraySlice<Substring>]) -> any Sendable {
        guard !remainders.contains(where: \.isEmpty), let dictionary = value as? [String : any Sendable] else {
            return value
        }
        var result: [String : any Sendable] = [:]
        for (key, entry) in dictionary {
            var below: [ArraySlice<Substring>] = []
            for remainder in remainders {
                if let first = remainder.first, componentMatches(first, key) {
                    below.append(remainder.dropFirst())
                }
            }
            if !below.isEmpty {
                result[key] = prune(entry, keeping: below)
            }
        }
        return result
    }

    // MARK: - Markdown
    
    private static func parseLocalizedInfoPlistMarkdownValues(forceMarkdownParsing: Bool, bundleLocalizations: [String]?, unparsedLocalInfoDict: [String : any Sendable], localization: String?) -> [String: any Sendable] {
#if targetEnvironment(exclaveKit) || !FOUNDATION_FRAMEWORK
        // There are no attributed strings here, so no Markdown parsing
        return unparsedLocalInfoDict
#else
        // For compatibility with all apps, we only perform the following for com.apple.* app bundle
        guard forceMarkdownParsing else {
            return unparsedLocalInfoDict
        }

        // In most cases we will not be mutating the result
        var result = unparsedLocalInfoDict
        
        for (key, value) in unparsedLocalInfoDict {
            guard let stringValue = value as? String, stringValue.contains("^[") else {
                continue
            }
            
            result[key] = __NSCFLocalizedAttributedString(attributedStringMarkdown: stringValue, formatConfiguration: nil, bundleLocalizations: bundleLocalizations, localization: localization)
        }
        
        return result
#endif
    }

}

// MARK: - Info Dictionary

/// A key path into an Info.plist, with a dictionary key or array index for each depth, for example `["CFBundleURLTypes", "0", "CFBundleURLName"]`. See `PropertyListKeyPathFilter` for what a component can be.
struct InfoPlistKeyPath : Hashable, Sendable {
    let components: [Substring]

    init(colonSeparatedString string: String) {
        self.components = string.split(separator: ":", omittingEmptySubsequences: false)
    }
    
    /// A key path with one component.
    init(topLevelKey: String) {
        components = [Substring(topLevelKey)]
    }

    var isEmpty: Bool {
        components.isEmpty
    }
    
    var platformName: String?
    var productName: String?
    var specialCase: String?
}

struct InfoDictionary : Sendable, ~Copyable {
#if FOUNDATION_FRAMEWORK
    struct PlugIns {
        // factory id ("CFPlugInFactories")
        var factories: [PlugInFactoryID : String] = [:]
        // type id to factory id ("CFPlugInTypes")
        var types: [PlugInTypeID : [PlugInFactoryID]] = [:]

#if os(macOS) && !targetEnvironment(exclaveKit)
        // Dynamic registration is only supported on macOS, and disabled for apps linked on macOS 15.5 or later
        var doDynamicRegistration: Bool
        var dynamicRegistrationFunction: String
#endif
    }
    
    var plugIns: PlugIns?
#endif

    let contents: BundleInfoDictionaryContents
    var relativeURL: URL?
    
    // MARK: - Reading
    
    /// Read an entire Info.plist. 
    private static func readInfoPlistDictionary(_ data: Data) throws -> [String : any Sendable] {
        do {
            return try parsePropertyListDictionary(data)
        } catch {
            guard let fallback = try? PropertyListFormatDetection.parseOpenStepPropertyList(from: data), case .dictionary(let dictionary) = fallback else {
                throw error
            }
            return dictionary.mapValues { $0.sendableValue }
        }
    }

    // MARK: -
    
    init() {
        contents = BundleInfoDictionaryContents()
#if FOUNDATION_FRAMEWORK
        plugIns = nil
#endif
    }
    
    /// Initialize from a `Data`, optionally filtering the result and using only a single localization (for `loctable`).
    /// This method will postprocess the contents per normal Info.dictionary rules.
    init?(data: Data, filteredKeyPaths: Set<InfoPlistKeyPath>?, forceCompatibleApp: Bool) {
        let result: [String : any Sendable]

        if let filteredKeyPaths {
            // The first thing we do is make sure the filteredKeyPaths include all of the overrides, platform and OS suffixes that can be present.

            // Do not prepend any additional keys
            let keyPaths = Self.keysForFilteringWithOverridesApplied(filteredKeyPaths, treatAsCompatibleApp: forceCompatibleApp)

            guard let filtered = try? Self.parsePropertyListDictionary(data, keyPaths: keyPaths) else {
                return nil
            }
            result = filtered
        } else {
            // Read the entire property list
            guard let unfiltered = try? Self.readInfoPlistDictionary(data) else {
                return nil
            }
            result = unfiltered
        }

        // The variants of a key were read only to find the value of the logical key, so only the logical keys that were asked for are kept.
        let processedResult = Self.processInfoDictionary(result, treatAsCompatibleApp: forceCompatibleApp, keeping: filteredKeyPaths)
        contents = BundleInfoDictionaryContents(infoDictionary: processedResult)
        
        // We do not process plugins for filtered InfoPlist content
#if FOUNDATION_FRAMEWORK
        plugIns = nil
#endif
    }
        
    /// Uses a `URL` argument because the URL values returned for Info.plists are relative.
    init?(at infoPlistEntries: borrowing BundleQueryTable.InfoPlists, base: URL, filteredKeyPaths: Set<InfoPlistKeyPath>?, forceCompatibleApp: Bool) {
        if infoPlistEntries.localInfoPlistEntry == nil && infoPlistEntries.platformInfoPlistEntry == nil {
            return nil
        }
        
        var tryReadingFullInfoPlist = true
        
        // If requested, attempt to load the filtered key paths first. If that fails, we may choose to try again below without the filtering.
        if let filteredKeyPaths {
            // Compatibility note: prior to Swift, we would not perform 'info plist fixup' on filtered keys. Now, we do it for all cases.
            
            // Limited Info.plist loading only works for binary plist, because of the selective-parsing requirements that exist only for that format.
            if let (relativeURL, infoPlistContent) = Self.limitedInfoPlistKeys(filteredKeyPaths, forceCompatibleApp: forceCompatibleApp, base: base, entries: infoPlistEntries, tryReadingFullInfoPlist: &tryReadingFullInfoPlist) {
                // The variants of a key were read only to find the value of the logical key, so only the logical keys that were asked for are kept.
                let processedContents = Self.processInfoDictionary(infoPlistContent, treatAsCompatibleApp: forceCompatibleApp, keeping: filteredKeyPaths)
                contents = BundleInfoDictionaryContents(infoDictionary: processedContents)
                
                // We do not process plugins for filtered InfoPlist content
#if FOUNDATION_FRAMEWORK
                plugIns = nil
#endif
                self.relativeURL = relativeURL
                return
            }
        }
        
        guard tryReadingFullInfoPlist else {
            // No point in continuing, we already know we are going to fail
            return nil
        }
        
        let result = infoPlistEntries.withEntry { (relativeInfoPlistDirectory, entry) -> (URL, [String: any Sendable])? in
            do {
                guard let plistURL = entry.relativeURL(at: base, relativeDirectory: relativeInfoPlistDirectory) else {
                    let relativeString = relativeInfoPlistDirectory.string
                    let pathString = entry.fullFileName.string
#if canImport(os)
                    Logger(bundleResourceLog).error("There was an error parsing the Info.plist for the bundle at path \(relativeString, privacy: .private)/\(pathString, privacy: .private): Could not convert to file system representation")
#endif
                    return nil
                }
                
                let options: Data.ReadingOptions = plistURL.bundleResourceIsSafeForMapping ? .alwaysMapped : []
                let data = try Data(contentsOf: plistURL, options: options, reportProgress: false)
                return (plistURL, try Self.readInfoPlistDictionary(data))
            } catch {
                // Avoid calling out from CFError (which can cause infinite recursion) by grabbing some of the vital info and printing it ourselves
                let (errorDomain, errorCode) = errorDomainAndCode(error)
                let relativeString = relativeInfoPlistDirectory.string
                let pathString = entry.fullFileName.string
#if canImport(os)
                Logger(bundleResourceLog).error("There was an error parsing the Info.plist for the bundle at path \(relativeString, privacy: .private)/\(pathString, privacy: .private): \(errorDomain, privacy: .public) - \(errorCode, privacy: .public)")
#endif
                return nil
            }
        }
        
        guard let unprocessedContents = result?.1, let url = result?.0 else {
            return nil
        }
        
        self.relativeURL = url
        let processedContents = Self.processInfoDictionary(unprocessedContents, treatAsCompatibleApp: forceCompatibleApp)
        contents = BundleInfoDictionaryContents(infoDictionary: processedContents)
        
#if FOUNDATION_FRAMEWORK
        if filteredKeyPaths == nil {
            // Only initialize plugins for non-filtered key paths
            plugIns = Self.processPlugIns(unprocessedContents, debugIdentifier: unprocessedContents["CFBundleIdentifier"] as? String)
        }
#endif
    }
    
    init?(atExecutableWithEmbeddedInfoPlistURL url: URL, forceCompatibleApp: Bool = false) {
#if targetEnvironment(exclaveKit) || !canImport(Darwin)
        // Only Mach-O executables have an embedded Info.plist, and ExclaveKit does not read it
        return nil
#else
        let unprocessedContents: [String : any Sendable]? = url.withUnsafeFileSystemRepresentation { path in
            var unprocessedContents: [String : any Sendable]?
            if let path {
                macho_best_slice(path) { header, _, _ in
                    var size: UInt = 0
#if _pointerBitWidth(_64)
                    // take care of mismatch between type of the header from macho_best_slice and getsectiondata, for 64-bit platforms only
                    let header = UnsafeRawPointer(header).assumingMemoryBound(to: mach_header_64.self)
#endif
                    if let sectionData = getsectiondata(header, "__TEXT", "__info_plist", &size) {
                        let data = Data(bytesNoCopy: sectionData, count: Int(size), deallocator: .none)
                        do {
                            unprocessedContents = try Self.readInfoPlistDictionary(data)
                        } catch {
                            // Avoid calling out from CFError (which can cause infinite recursion) by grabbing some of the vital info and printing it ourselves
                            let (errorDomain, errorCode) = errorDomainAndCode(error)
#if canImport(os)
                            Logger(bundleResourceLog).error("There was an error parsing the Info.plist for the embedded property list in the bundle at path \(url.fileSystemPath(), privacy: .private): \(errorDomain, privacy: .public) - \(errorCode, privacy: .public)")
#endif
                        }
                    }
                }
            }
            return unprocessedContents
        }
        guard let unprocessedContents else {
            return nil
        }
        
        // Not part of a query table
        let processedContents = Self.processInfoDictionary(unprocessedContents, treatAsCompatibleApp: forceCompatibleApp)
        contents = BundleInfoDictionaryContents(infoDictionary: processedContents)
#if FOUNDATION_FRAMEWORK
        plugIns = Self.processPlugIns(unprocessedContents, debugIdentifier: unprocessedContents["CFBundleIdentifier"] as? String)
#endif
#endif
    }
    
#if FOUNDATION_FRAMEWORK
    // MARK: - PlugIn Helpers
    
    static private func processPlugIns(_ input: [String: Any], debugIdentifier: String?) -> InfoDictionary.PlugIns? {
        let factories = input["CFPlugInFactories"] as? [String : Any]
        
#if FOUNDATION_FRAMEWORK && os(macOS) && !targetEnvironment(exclaveKit)
        // Dynamic registration is only supported on macOS, and disabled for apps linked on macOS 15.5 or later
        let requestsDynamicRegistration =
        if let doDynamicRegValue = input["CFPlugInDynamicRegistration"] as? String, doDynamicRegValue.compare("YES", options: .caseInsensitive) == .orderedSame {
            true
        } else {
            false
        }

        let doDynamicRegistration: Bool
        if requestsDynamicRegistration {
            if _foundation_swift_bundle_dynamic_plugin_registration_allowed() {
                doDynamicRegistration = true
#if canImport(os)
                Logger(plugInLog).error("Dynamic registration enabled for \(debugIdentifier ?? "<unknown>", privacy: .public) - this feature is deprecated and will soon be disabled")
#endif
            } else {
                doDynamicRegistration = false
#if canImport(os)
                Logger(plugInLog).error("Dynamic registration requested but disabled for \(debugIdentifier ?? "<unknown>", privacy: .public)")
#endif
            }
        } else {
            doDynamicRegistration = false
        }
        
        if factories == nil && !doDynamicRegistration {
            // This is not a plugin
            return nil
        }
        
        let dynamicRegisterName = input["CFPlugInDynamicRegisterFunction"] as? String
        let dynamicRegister = if let dynamicRegisterName, !dynamicRegisterName.isEmpty {
            dynamicRegisterName
        } else {
            "CFPlugInDynamicRegister"
        }

        var result = InfoDictionary.PlugIns(doDynamicRegistration: doDynamicRegistration, dynamicRegistrationFunction: dynamicRegister)
#else
        var result = InfoDictionary.PlugIns()
#endif
                            
        // Now do the registration
        if let factories {
            for (factoryIDStr, factoryFuncStr) in factories {
                // Search for placeholder UUIDs (all zero)
                if factoryIDStr == "00000000-0000-0000-0000-000000000000" {
                    // This is a placeholder UUID. Don't count this as a plugin if it uses the placeholder function name too.
                    guard let factoryFunctStr = factoryFuncStr as? String else { continue }
                    if factoryFunctStr == "MyFactoryFunction" {
#if canImport(os)
                        Logger(plugInLog).debug("Bundle \(debugIdentifier ?? "<unknown>", privacy: .public) contains a factory ID of 00000000-0000-0000-0000-000000000000 with function 'MyFactoryFunction'. This bundle is not a valid plugin.")
#endif
                        return nil
                    }
                }

                guard let factoryUUID = UUID(uuidString: factoryIDStr) else {
#if canImport(os)
                    Logger(plugInLog).error("Bundle \(debugIdentifier ?? "<unknown>", privacy: .public) contains a factory ID of \(factoryIDStr) which is not a valid UUID. Not registering.")
#endif
                    continue
                }
                
                guard let factoryFuncStr = factoryFuncStr as? String else {
#if canImport(os)
                    Logger(plugInLog).error("Bundle \(debugIdentifier ?? "<unknown>", privacy: .public) contains a factory function which is not a string. Not registering.")
#endif
                    continue
                }
                
#if canImport(os)
                Logger(plugInLog).debug("Registering static factory \(factoryUUID.uuidString, privacy: .public) \(factoryFuncStr, privacy: .public).")
#endif
                
                let id = PlugInFactoryID(rawValue: factoryUUID)
                result.factories[id] = factoryFuncStr
            }
        }
        
        // We cast to Any first, then other types for each entry. Info.plist is a property list, so arrays of values are not necessarily homogenous in type. Some entries can be valid and others invalid.
        if let type = input["CFPlugInTypes"] as? [String : Any] {
            for (typeIDStr, factoryIDStrArray) in type {
                guard let typeID = PlugInTypeID(plistEntry: typeIDStr, debugIdentifier: debugIdentifier) else {
                    continue
                }
                
                if let factoryIDStrArray = factoryIDStrArray as? [Any] {
                    for factoryIDStr in factoryIDStrArray {
                        guard let factoryID = PlugInFactoryID(plistEntry: factoryIDStr, debugIdentifier: debugIdentifier) else {
                            continue
                        }

                        result.types[typeID, default: []].append(factoryID)
                    }
                } else if let factoryIDStr = factoryIDStrArray as? String {
                    // One single value
                    guard let factoryID = PlugInFactoryID(uuidString: factoryIDStr, debugIdentifier: debugIdentifier) else {
                        continue
                    }

                    result.types[typeID, default: []].append(factoryID)
                }
            }
        }

        return result
    }

#endif // FOUNDATION_FRAMEWORK

    // MARK: - Info Dictionary Entries
    
    var developmentRegion: String? {
        guard let value = contents.developmentRegion else {
            return nil
        }
        guard !value.isEmpty else {
            return nil
        }
        return value
    }
    
    var predefinedLocalizations: [String]? {
        guard let value = contents.localizations else {
            return nil
        }
        return value
    }
    
    var useAppleLocalizations: Bool {
        guard let useAppleLocalizations = contents.useAppleLocalizations, useAppleLocalizations else {
            return false
        }
        
        return useAppleLocalizations
    }
    
    var appleLocalizations: [String]? {
#if FOUNDATION_FRAMEWORK
        // This special key means "use CoreFoundation's localizations"
        guard useAppleLocalizations else {
            return nil
        }
        
        return BundleCache.cache.appleLocalizations
#else
        return nil
#endif
    }
    
    var predefinedAndAppleLocalizations: [String]? {
        if let predefinedLocalizations {
            return predefinedLocalizations
        } else if let appleLocalizations {
            return appleLocalizations
        } else {
            return nil
        }
    }
    
    static let keysForLocalizedResourceLookup: Set<InfoPlistKeyPath> = {
        keyPaths(ofTopLevelKeys: ["CFBundleIdentifier", "CFBundleDevelopmentRegion", "CFBundleLocalizations", "_CFBundleUseAppleLocalizations", "CFBundleAllowMixedLocalizations", "CFBundleFollowParentLocalization"])
    }()
    
    // _CFBundleCopyExecutableName
    func executableName(fallbackURL url: URL?) -> String? {
        // First try for the new key in the plist.
        if let value = contents.executable, !value.isEmpty {
            return value
        }
        
        // Second try for the old key in the plist.
        if let value = contents.nsExecutable, !value.isEmpty {
            return value
        }
        
        guard let url else {
            return nil
        }
        
        // Third, take the name of the bundle itself (with path extension stripped)
        return url.absoluteURL.deletingPathExtension().lastPathComponent
    }
    
    static let keysForExecutableName: Set<InfoPlistKeyPath> = {
        keyPaths(ofTopLevelKeys: ["CFBundleIdentifier", "CFBundleExecutable", "NSExecutable"])
    }()
    
    var versionNumber: UInt32 {
        contents.numericVersion ?? 0
    }

    var bundleIdentifier: String? {
        contents.bundleIdentifier
    }
    
    var shortVersion: String? {
        contents.shortVersionString
    }
        
    var principalClassIfPresent: String? {
        contents.principalClass
    }
    
    mutating func resetPrincipalClass(to string: String) {
#if FOUNDATION_FRAMEWORK
        contents["NSPrincipalClass"] = string
#else
        contents.setValue(string, forKey: "NSPrincipalClass")
#endif
    }
    
    var allowMixedLocalizations: Bool {
        contents.allowMixedLocalizations ?? false
    }

    var followParentLocalization: Bool {
        contents.followParentLocalization ?? false
    }

    var isExtension: Bool {
        contents.nsExtension != nil
    }
    
    // MARK: - Filtered Keys
    
    /// Convert key paths that are joined with `:`, as in the CoreFoundation and NSBundle API, once, where they enter Swift.
    static func keyPaths(from keyPaths: Set<String>?) -> Set<InfoPlistKeyPath>? {
        guard let keyPaths else {
            return nil
        }
        
        var result: Set<InfoPlistKeyPath> = Set()
        for path in keyPaths {
            result.insert(InfoPlistKeyPath(colonSeparatedString: path))
        }
        return result
    }

    /// Key paths that have one component each.
    static func keyPaths(ofTopLevelKeys keys: Set<String>) -> Set<InfoPlistKeyPath> {
        Set(keys.map(InfoPlistKeyPath.init(topLevelKey:)))
    }
}

/// The domain and code of an error, to log without calling anything that could come back into Bundle.
private func errorDomainAndCode(_ error: any Error) -> (String, Int) {
#if FOUNDATION_FRAMEWORK
    let ns = error as NSError
    return (ns.domain, ns.code)
#else
    if let cocoaError = error as? CocoaError {
        return ("NSCocoaErrorDomain", cocoaError.code.rawValue)
    }
#if hasFeature(Embedded)
    // Embedded Swift cannot describe the type of an error
    return ("Error", 0)
#else
    return (String(describing: type(of: error)), 0)
#endif
#endif
}

// MARK: - Helper Functions

/// Whether `value`, which is not a string, is a number that can stay as the numeric version of the bundle.
private func isNumericVersionValue(_ value: any Sendable) -> Bool {
#if FOUNDATION_FRAMEWORK
    value is NSNumber
#else
    value is Int || value is UInt32 || value is Double
#endif
}

private extension UTF8Span.UnicodeScalarIterator {
    var isAtEnd: Bool {
        var lookahead = self
        return lookahead.next() == nil
    }
    
    /// The value of the next scalar if it is a digit, which is then consumed.
    mutating func nextDigit() -> UInt32? {
        var lookahead = self
        guard let scalar = lookahead.next(), scalar >= "0", scalar <= "9" else {
            return nil
        }
        self = lookahead
        return scalar.value - UnicodeScalar("0").value
    }
    
    /// Consumes the next scalar if it is a dot.
    mutating func nextDot() -> Bool {
        var lookahead = self
        guard lookahead.next() == "." else {
            return false
        }
        self = lookahead
        return true
    }
}

extension InfoDictionary {
    
    private static let developmentStage: UInt32 = 0x20
    private static let alphaStage: UInt32 = 0x40
    private static let betaStage: UInt32 = 0x60
    private static let releaseStage: UInt32 = 0x80
    private static let maxVersionLength = 10
    
    /// Parse a version string like "1.2.3b4" into the packed 32-bit form used for `CFBundleNumericVersion`, or 0 if it is not a valid version string.
    ///
    /// The string can begin with "." for major version 0, and it can end at any point, but elements within it cannot be skipped. The major version has one or two digits, the two minor versions have one digit each, then comes an optional stage letter (`d`, `a`, `b` or `f`) and a build number of up to three digits, which must be 255 or less.
    static func versionNumber(from string: String) -> UInt32 {
        let utf8 = string.utf8Span
        guard !utf8.isEmpty, utf8.count <= maxVersionLength else {
            return 0
        }
        
        var scalars = utf8.makeUnicodeScalarIterator()
        
        var major1: UInt32 = 0
        var major2: UInt32 = 0
        var minor1: UInt32 = 0
        var minor2: UInt32 = 0
        var stage = releaseStage
        var build: UInt32 = 0
        var digitsDone = false
        
        // Major version
        if let first = scalars.nextDigit() {
            major2 = first
            if !scalars.isAtEnd {
                if let second = scalars.nextDigit() {
                    major1 = major2
                    major2 = second
                    if !scalars.isAtEnd && !scalars.nextDot() {
                        digitsDone = true
                    }
                } else if !scalars.nextDot() {
                    digitsDone = true
                }
            }
        } else if !scalars.nextDot() {
            digitsDone = true
        }
        
        // First minor version
        if !digitsDone && !scalars.isAtEnd {
            if let value = scalars.nextDigit() {
                minor1 = value
                if !scalars.isAtEnd && !scalars.nextDot() {
                    digitsDone = true
                }
            } else {
                digitsDone = true
            }
        }
        
        // Second minor version
        if !digitsDone && !scalars.isAtEnd, let value = scalars.nextDigit() {
            minor2 = value
        }
        
        // Build stage letter. Anything that follows the versions has to be one of these.
        if let letter = scalars.next() {
            switch letter {
            case "d": stage = developmentStage
            case "a": stage = alphaStage
            case "b": stage = betaStage
            case "f": stage = releaseStage
            default: return 0
            }
        }
        
        // Build number, up to three digits
        for _ in 0..<3 where !scalars.isAtEnd {
            guard let value = scalars.nextDigit() else {
                return 0
            }
            build = build * 10 + value
        }
        
        // The build number has to fit in a byte, and the whole string has to be used
        guard build <= 0xFF, scalars.isAtEnd else {
            return 0
        }
        
        return (major1 << 28) + (major2 << 24) + (minor1 << 20) + (minor2 << 16) + (stage << 8) + build
    }
    
    /// Take the contents of a "raw" Info dictionary and perform various fixups on types, keys, etc.
    /// If `keeping` is not nil, only those keys are kept after the overrides are applied, and before the fixups.
    static func processInfoDictionary(_ input: [String: any Sendable], treatAsCompatibleApp: Bool, keeping requestedKeyPaths: Set<InfoPlistKeyPath>? = nil) -> [String: any Sendable] {
        guard !input.isEmpty else {
            return [:]
        }
        
        let forceCompatibleApp = Bundle.usesCompatibleAppVariants(forcing: treatAsCompatibleApp)
        
        var result = input
        
        for (key, value) in input {
            if let specialCaseBaseKey = isSpecialCaseKey(key) {
                // Remove the special case key, and replace the base key with the value
                result.removeValue(forKey: key)
                result[specialCaseBaseKey] = value
            } else if let platformAndProductKey = PlatformAndProductKey(fullKey: key, forceCompatibleApp: forceCompatibleApp) {
                // This is set if this key is for our current platform and product - or, if a compatible key, true if it is an iPad key.
                if platformAndProductKey.isCurrentPlatformAndProduct {
                    // Find the complete list of overrides for this key, for example if there are both key-iphoneos and key-iphoneos~ipad.
                    let keysForBaseKey = platformAndProductKey.sortedOverrides(inPropertyList: input, forceCompatibleApp: forceCompatibleApp)
                    
                    // The winner for this base key will be sorted to the front, do the override with it.
                    if let highestPriority = keysForBaseKey.first {
                        result[platformAndProductKey.baseKey] = result[highestPriority]
                    }
                    
                    // Remove everything except the now-overridden key
                    for otherKey in keysForBaseKey.dropFirst() {
                        result.removeValue(forKey: otherKey)
                    }
                } else {
                    result.removeValue(forKey: key)
                }
            }
        }
        
        if let requestedKeyPaths {
            // The overrides are applied, so only the logical (top-level) keys remain to be compared
            let requestedKeys = Set(requestedKeyPaths.compactMap { $0.components.first })
            result = result.filter { requestedKeys.contains(Substring($0.key)) }
        }
        
        // _CFBundleInfoPlistFixupInfoDictionary
        var unknownVersionValue = result["CFBundleNumericVersion"]
        if unknownVersionValue == nil {
            unknownVersionValue = result["CFBundleVersion"]
        }
        if let unknownVersionValue {
            if let vers = unknownVersionValue as? String {
                result["CFBundleNumericVersion"] = Self.versionNumber(from: vers)
            } else if unknownVersionValue is Bool {
                // A Boolean bridges to NSNumber, but it is not a number in a property list
                result.removeValue(forKey: "CFBundleNumericVersion")
            } else if isNumericVersionValue(unknownVersionValue) {
                // Nothing more to do
            } else {
                result.removeValue(forKey: "CFBundleNumericVersion")
            }
        }
        
        if let bundleLocalizations = result["CFBundleLocalizations"] {
            // Some Info.plist files have values of the wrong type in this array, so skip them.
            if let value = bundleLocalizations as? [Any] {
                result["CFBundleLocalizations"] = value.compactMap {
                    // If one entry is a string, but another is something else - only remove the bad entry
                    if let entry = $0 as? String, !entry.isEmpty {
                        return entry
                    } else {
                        return nil
                    }
                }
            } else {
                // Not an array at all
                result.removeValue(forKey: "CFBundleLocalizations")
            }
        }
        
        if let allowLocalizations = result["CFBundleAllowMixedLocalizations"] {
            result["CFBundleAllowMixedLocalizations"] = _generouslyInterpretedInfoDictionaryBoolean(allowLocalizations)
        }
        
        if let followParentLocalization = result["CFBundleFollowParentLocalization"] {
            result["CFBundleFollowParentLocalization"] = _generouslyInterpretedInfoDictionaryBoolean(followParentLocalization)
        }
        
        
        return result
    }
    
    private static func grabData(at base: URL, directory: borrowing FileSystemRepresentation?, file: borrowing BundleQueryTable.FileEntry?) -> (data: Data, url: URL)? {
        switch directory {
        case nil:
            return nil
        case let directory?:
            switch file {
            case nil:
                return nil
            case let file?:
                do {
                    guard let relativeURL = file.relativeURL(at: base, relativeDirectory: directory) else {
                        // Get this out first, because passing it to the autoclosure in Logger causes a compiler crash
                        let relativeString = base.debugDescription
                        let pathString = file.fullFileName.string
#if canImport(os)
                        Logger(bundleResourceLog).error("There was an error parsing the Info.plist at path \(relativeString, privacy: .private)/\(pathString, privacy: .private): unable to convert to url")
#endif
                        return nil
                    }
                    let data = try Data(contentsOf: relativeURL, options: [.alwaysMapped], reportProgress: false)
                    let finalInfoPlistEntryURL = relativeURL
                    return (data, finalInfoPlistEntryURL)
                } catch {
                    // Avoid calling out from CFError (which can cause infinite recursion) by grabbing some of the vital info and printing it ourselves
                    let (errorDomain, errorCode) = errorDomainAndCode(error)
                    let relativeString = base.debugDescription
                    let pathString = file.fullFileName.string
#if canImport(os)
                    Logger(bundleResourceLog).error("There was an error parsing the Info.plist at path \(relativeString, privacy: .private)/\(pathString, privacy: .private): \(errorDomain, privacy: .public) - \(errorCode, privacy: .public)")
#endif
                    return nil
                }
            }
        }
    }
    
    private static func limitedInfoPlistKeys(_ requestedLogicalKeyPaths: Set<InfoPlistKeyPath>, forceCompatibleApp: Bool, base: URL, entries: borrowing BundleQueryTable.InfoPlists, tryReadingFullInfoPlist: inout Bool) -> (URL, [String: any Sendable])? {
        
        let grabbed =
        grabData(at: base, directory: entries.relativeInfoPlistDirectory, file: entries.platformInfoPlistEntry)
        ?? // Try again with the local info plist, if the platformInfoPlist did not work
        grabData(at: base, directory: entries.relativeInfoPlistDirectory, file: entries.localInfoPlistEntry)
        
        guard let grabbed else { return nil }
        let data = grabbed.data
        let finalInfoPlistEntryURL = grabbed.url
        
        // Once we've successfully gotten the mapped data, we don't need to try reading the full plist later. The only kinds of errors we'll get are parsing errors, which will appear the same in either case.
        tryReadingFullInfoPlist = false
        
        // Parse once, and read only the requested key paths. Each key path is expanded to include the platform, product and special case variants of its top-level key. The caller runs `processInfoDictionary`, which keeps the variant that applies and gives it the logical key name, as it does for the other filtered reads.
        let keyPaths = keysForFilteringWithOverridesApplied(requestedLogicalKeyPaths, treatAsCompatibleApp: forceCompatibleApp)
        
        do {
            let result = try parsePropertyListDictionary(data, keyPaths: keyPaths)
            return (finalInfoPlistEntryURL, result)
        } catch {
#if canImport(os)
            Logger(bundleResourceLog).error("There was an error parsing the filtered Info.plist at path \(finalInfoPlistEntryURL, privacy: .private): \(String(describing: error), privacy: .public)")
#endif
            return nil
        }
    }
    
    /// Special case keys replace base keys in Info.plist and InfoPlist.strings files. They take the form of KeyName#SpecialCase. If this function returns true then the special case key exists and the replacement behavior should be triggered, according to whatever the criteria are.
    /// Special case keys are limited to two characters, plus the hash, e.g. "#OV".
    /// Returns the base key.
    static func isSpecialCaseKey(_ key: String) -> String? {
        // The key must have at least one character before the "#XX" suffix. A key such as "#OV" alone has no base key, and the index arithmetic below needs the extra character.
        guard key.count > 3 else {
            return nil
        }
        
        let hashLocation = key.utf8.index(key.endIndex, offsetBy: -3)
        guard key.utf8[hashLocation] == UInt8(ascii: "#") else {
            return nil
        }
            
        guard hashLocation != key.utf8.index(before: key.endIndex) else {
            return nil
        }
        
        let specialCaseValue = key[key.utf8.index(after: hashLocation)...]
        guard !specialCaseValue.isEmpty else {
            return nil
        }
        
    #if FOUNDATION_FRAMEWORK
        if _isValidSpecialCase(specialCaseValue) {
            return String(key[..<hashLocation])
        }
    #endif
        
        // Enabled for testing on all platforms
        if specialCaseValue == "OV" {
            return String(key[..<hashLocation])
        }

        return nil
    }

    private static func keysForFilteringWithOverridesApplied(_ keyPaths: Set<InfoPlistKeyPath>, treatAsCompatibleApp: Bool) -> Set<InfoPlistKeyPath> {
        let platformName = ProductAndPlatform.platformName
        let productName = ProductAndPlatform.productName

        let useiPadFallback = Bundle.usesCompatibleAppVariants(forcing: treatAsCompatibleApp)

        var newKeyPaths = Set<InfoPlistKeyPath>()
        for keyPath in keyPaths {
            guard !keyPath.isEmpty else {
                continue
            }

            newKeyPaths.insert(keyPath)

            // Apply product and platform to top-level keys. This is the 'real' hardware we are on. Compatible fallbacks are handled below.
            var withPlatform = keyPath
            withPlatform.platformName = platformName
            newKeyPaths.insert(withPlatform)
            
            var withProduct = keyPath
            withProduct.productName = productName
            newKeyPaths.insert(withProduct)
            
            var withPlatformAndProduct = keyPath
            withPlatformAndProduct.platformName = platformName
            withPlatformAndProduct.productName = productName
            newKeyPaths.insert(withPlatformAndProduct)

            // Add special case keys
            // NOTE: See also isSpecialCaseKey
            var chSpecialCase = keyPath
            chSpecialCase.specialCase = "CH"
            newKeyPaths.insert(chSpecialCase)
            
            var ovSpecialCase = keyPath
            ovSpecialCase.specialCase = "OV"
            newKeyPaths.insert(ovSpecialCase)

            if useiPadFallback {
                // InfoPlist also supports "~ipad" variants for compatible apps.
                var ipadProductVariant = keyPath
                ipadProductVariant.platformName = platformName
                ipadProductVariant.productName = "ipad"
                newKeyPaths.insert(ipadProductVariant)
                
                var ipadiPhoneOSVariant = keyPath
                ipadiPhoneOSVariant.platformName = "iphoneos"
                ipadiPhoneOSVariant.productName = "ipad"
                newKeyPaths.insert(ipadiPhoneOSVariant)
                
                var ipadVariant = keyPath
                ipadVariant.productName = "ipad"
                newKeyPaths.insert(ipadVariant)
                
                var iphoneosVariant = keyPath
                iphoneosVariant.platformName = "iphoneos"
                newKeyPaths.insert(iphoneosVariant)
            }
        }

        return newKeyPaths
    }
}

extension OpenStepPlistValue {
    /// The value as it is in an Info.plist dictionary: a `String`, `Data`, `[any Sendable]` or `[String : any Sendable]`.
    fileprivate var sendableValue: any Sendable {
        switch self {
        case .string(let string): string
        case .data(let data): data
        case .array(let array): array.map { $0.sendableValue }
        case .dictionary(let dictionary): dictionary.mapValues { $0.sendableValue }
        }
    }
}
