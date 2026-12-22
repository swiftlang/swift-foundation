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

#if canImport(Android)
@preconcurrency import Android
#elseif canImport(Glibc)
@preconcurrency import Glibc
#elseif canImport(Musl)
@preconcurrency import Musl
#endif

#if os(Windows)
internal import WinSDK
#endif

#if FOUNDATION_FRAMEWORK
internal import _ForSwiftFoundation
internal import MachO_Private.dyld
import CoreFoundation
internal import CoreFoundation_Private.CFString
#endif
#if canImport(os)
internal import os
#endif
internal import Synchronization

#if canImport(System)
import System
#endif

// MARK: -

/// Thread-safe implementation for a `Bundle`, meant to be wrapped as appropriate.
final class BundleInner : Sendable, Hashable, CustomDebugStringConvertible {

    // MARK: - Enums
    
    enum Mode : Equatable {
        case normal
        case unique
        case main(executableURL: URL)
        case existingByImagePath
    }
    
    struct CreateOptions : OptionSet {
        let rawValue: UInt
        init(rawValue: UInt) { self.rawValue = rawValue }
        
        static let asIfCompatibleApp = CreateOptions(rawValue: 1 << 0)
        static let withExecutableURLIfLooksLikeBundle = CreateOptions(rawValue: 1 << 1)
        static let withExecutableURLIfMightBeBundle = CreateOptions(rawValue: 1 << 2)
        static let skippingCryptexNormalization = CreateOptions(rawValue: 1 << 3)
        static let uniqueIfNotCached = CreateOptions(rawValue: 1 << 4)
        static let failIfNotCached = CreateOptions(rawValue: 1 << 5)
        static let resolvingSymlinks = CreateOptions(rawValue: 1 << 6)
        static let withExtendedLocalizedStringCache = CreateOptions(rawValue: 1 << 7)
    }
    
    enum BinaryType : CustomDebugStringConvertible {
        case unknownBinary
        case CFMBinary
        case DYLDExecutableBinary
        case DYLDBundleBinary
        case DYLDFrameworkBinary
        case DLLBinary
        case unreadableBinary
        case noBinary
        case ELFBinary
        
        // _CFBundleGrokBinaryType
        init(url: URL) {
#if targetEnvironment(exclaveKit) || !canImport(Darwin)
            // ExclaveKit does not inspect the Mach-O header of the executable. Other platforms have no Mach-O files.
#if os(Windows)
            self = .DLLBinary
#else
            self = .unknownBinary
#endif
#else
            let filetype = url.withUnsafeFileSystemRepresentation { fsRep in
                guard let fsRep else { return Int32(0) }
                // We just look at the first slice's type, if there is more than one.
                var filetype: Int32 = 0
                macho_for_each_slice(fsRep) { header, _, _, stop in
                    filetype = Int32(header.pointee.filetype)
                    stop.pointee = true
                }
                return filetype
            }
            
            switch filetype {
            case MH_EXECUTE:
                self = .DYLDExecutableBinary
            case MH_BUNDLE:
                self = .DYLDBundleBinary
            case MH_DYLIB:
                self = .DYLDFrameworkBinary
            case 0x1000 /* PEF_FILETYPE */:
                self = .CFMBinary // Probably unused
            default:
                self = .unknownBinary
            }
#endif
        }
        
        var debugDescription: String {
            switch self {
            case .unknownBinary:
                "unknown"
            case .CFMBinary:
                "CFM"
            case .DYLDExecutableBinary:
                "executable"
            case .DYLDBundleBinary:
                "bundle"
            case .DYLDFrameworkBinary:
                "framework"
            case .DLLBinary:
                "DLL"
            case .unreadableBinary:
                "unreadable"
            case .noBinary:
                "none"
            case .ELFBinary:
                "ELF"
            }
        }

    }
    
    enum ExecutableType : Int {
        case otherExecutableType = 0
        case machOExecutableType = 1
        case PEFExecutableType = 2
        case ELFExecutableType = 3
        case DLLExecutableType = 4
    }
        
#if FOUNDATION_FRAMEWORK && os(macOS) && !targetEnvironment(exclaveKit)
    // In general we do not want a reference from inner back to outer. However, there is one case in which we need it - plugins with a dynamic registration function, which need a pointer to the CFBundle (NSBundle here). Therefore, we limit this section to just the case where that is enabled - macOS only.
    // Elsewhere we also dynamically check linkage against the macOS 15.5 SDK to enable this feature at all.
    private struct OuterBundle {
        weak var bundle: Bundle?
    }

    /// The `Bundle` object that wraps this one. It is weak, because the `Bundle` owns this object.
    private let outerBundle = Mutex(OuterBundle())

    /// The `Bundle` object that wraps this one. CFPlugIn callbacks need it, because the `CFPlugInRef` they receive is that object.
    var outer: Bundle? {
        outerBundle.withLock { $0.bundle }
    }

    func setOuter(_ bundle: Bundle) {
        outerBundle.withLock { $0.bundle = bundle }
    }
#endif
    
    // MARK: - ivars
    
    let url: URL
    let path: String

    let version: BundleVersion
    let mode: Mode
    let forceMarkdownParsing: Bool
    
    /// An identifier used in logging, based on a bundle id.
    let debugIdentifier: String
    
    let unique: Bool
    let forceCompatibleApp: Bool

    /// Cache localized strings for every localization looked up, not just the most preferred language.
    let cacheAllLocalizedStrings: Bool
    
#if FOUNDATION_FRAMEWORK
    struct PlugInFactory {
        var enabled = true
        // (CFAllocator?, CFUUID?) -> UnsafeMutableRawPointer?>
        var function: CFPlugInFactoryFunction?
        var functionName: String?
        var functionNameMAC: UInt64

        init(functionName: String?) {
            self.functionName = functionName
            self.functionNameMAC = Self.mac(for: functionName)
        }

        static func mac(for functionName: String?) -> UInt64 {
            guard let functionName else {
                return _ptrauth_shims_mac_for_symbol_name(nil)
            }

            return functionName.withCString { nameCString in
                _ptrauth_shims_mac_for_symbol_name(nameCString)
            }
        }
    }
#endif

    // non-eagerly-calculated values go in here, under the lock
    struct State: ~Copyable {
        init(executableURL: URL?, queryTable: consuming BundleQueryTable) {
            self.executableURL = executableURL
            self.queryTable = queryTable
        }
        
        // MARK: - Bundle State
        
        var executableURL: URL?

        /// Set only for a fallback main bundle whose executable is not known. The bundle then reports no executable, instead of searching its directory for one.
        var hasNoExecutable = false

        var queryTable: BundleQueryTable
                
        // On-demand resource support
        var additionalResourceBundles: [URL : BundleInner] = [:]
        
        // Localized info dictionary content. The outer nil means not loaded yet; `.some(nil)` means the bundle has no localized info dictionary, which is remembered so that it is not searched for again on every call.
        var localizedInfoDictionary: LocalizedInfoDictionary??
        
#if FOUNDATION_FRAMEWORK && !targetEnvironment(exclaveKit)
        // AttributedString cache
        var attributedStringTable: [String : [String : NSAttributedString]] = [:]
#endif

        // MARK: - Loading State
        
        var binaryType = BinaryType.unknownBinary

        /// Whether the executable's code is in the process, and whether this bundle holds its own dlopen reference to it.
        enum ExecutableState: Sendable, Equatable {
            /// The code is not in the process.
            case notLoaded
            /// The code is in the process, but this bundle has no dlopen reference to it. This is the state after `bundleForClass:`, and for an image that loading another bundle pulled in.
            case presentWithoutHandle
            /// The code was already in the process, and this bundle got a dlopen reference to it with `RTLD_NOLOAD`. Unloading closes that reference, but the code stays.
            case found(handle: Int)
            /// This bundle loaded the code with dlopen, and holds that reference. Unloading closes it. The main bundle uses `RTLD_MAIN_ONLY`.
            case opened(handle: Int)
        }

        var executableState = ExecutableState.notLoaded

        /// True when the code is in the process, whether or not this bundle opened it.
        var isLoaded: Bool {
            executableState != .notLoaded
        }

        /// This bundle's dlopen reference, if it has one. Use it for `dlsym` and `dlclose`.
        var handle: Int? {
            switch executableState {
            case .found(let handle), .opened(let handle):
                handle
            case .notLoaded, .presentWithoutHandle:
                nil
            }
        }

        /// True when the bundle's symbols can be looked up right now. Where dlfcn exists that needs this bundle's own handle, which a bundle whose code was only found in the process does not have until a load gives it one.
        var canLookUpSymbols: Bool {
#if canImport(Darwin) || canImport(Glibc) || canImport(Musl) || canImport(Android) || targetEnvironment(exclaveKit)
            handle != nil
#else
            isLoaded
#endif
        }

        /// Record that the code is in the process. A bundle that already holds a handle keeps it.
        mutating func markPresent() {
            if executableState == .notLoaded {
                executableState = .presentWithoutHandle
            }
        }
        
#if FOUNDATION_FRAMEWORK
        // Plug In State
        // factory id ("CFPlugInFactories") to function name
        var plugInFactoryFunctions: [PlugInFactoryID : String] = [:]
        // type id to factory id ("CFPlugInTypes")
        var plugInTypes: [PlugInTypeID : [PlugInFactoryID]] = [:]
        // factory id to plug in metadata
        var factories: [PlugInFactoryID : PlugInFactory] = [:]

        var isPlugIn = false
        var loadOnDemand = false
                
        var instanceCount = 0
        var unloadPreventionCount = 0
#if os(macOS) && !targetEnvironment(exclaveKit)
        // This protects us from recursively locking
        var isDoingDynamicRegistration = false
        var dynamicRegistrationFunction = "CFPlugInDynamicRegister"
        var needsDynamicRegistration = false
#endif
#endif // FOUNDATION_FRAMEWORK
        
        var principalClass: AnyClass?
        
        /// The name of the first ObjC class in the image, recorded when an NSBundle load brings the image in. It is the fallback principal class.
        var firstClassName: String?
        
        /// Check to see if the executable is already loaded. If not, attempt to do so. The result is stored inside the state (`executableState`).
        mutating func dlfcnCheckLoaded(at executableURL: URL, bundleURL: URL) {
            // _CFBundleDlfcnCheckLoaded
#if canImport(Darwin) || canImport(Glibc) || canImport(Musl) || canImport(Android) || targetEnvironment(exclaveKit)
            // A bundle can be marked loaded without a handle, for example by `bundleForClass:`, or when loading another bundle pulled in its image. Get the handle anyway, so that symbol lookups work.
            guard handle == nil else {
                return
            }
            
#if os(OpenBSD)
            // OpenBSD does not have RTLD_NOLOAD
            let mode = RTLD_LAZY | RTLD_LOCAL | RTLD_FIRST
#else
            let mode = RTLD_LAZY | RTLD_LOCAL | RTLD_NOLOAD | RTLD_FIRST
#endif
            let newHandle = executableURL.withUnsafeFileSystemRepresentation { str in
                dlopen(str, mode)
            }
            
            if let newHandle {
                // The code was already present, so this bundle did not load it
                executableState = .found(handle: Int(bitPattern: newHandle))
#if canImport(os)
                Logger(bundleLoadingLog).debug("dlfcn check load bundle \(bundleURL.fileSystemPath(), privacy: .private) mode \(mode)")
#endif
            } else {
#if canImport(os)
                Logger(bundleLoadingLog).debug("dlfcn check load bundle \(executableURL, privacy: .private) mode \(mode) no handle")
#endif
            }
#endif
        }

        // _CFBundleDlfcnGetSymbolByNameWithSearch
        func dlfcnGetSymbol(byName name: String, isFunction: Bool, globalSearch: Bool, expectedMAC: UInt64? = nil) -> UnsafeMutableRawPointer? {
#if canImport(Darwin) || canImport(Glibc) || canImport(Musl) || canImport(Android) || targetEnvironment(exclaveKit)
            guard let handle else {
                return nil
            }
            
            let result: UnsafeMutableRawPointer? = name.withCString { nameCString in
#if FOUNDATION_FRAMEWORK
                if let expectedMAC, _ptrauth_shims_mac_for_symbol_name(nameCString) != expectedMAC {
                    // The name was modified in memory after we signed it, so we must not look it up.
                    fatalError("Corrupt CFPlugIn factory function name detected")
                }
#endif

                if let found = dlsym(UnsafeMutableRawPointer(bitPattern: handle), nameCString) {
                    return found
                }
                
                // If we're searching globally, try again
                if globalSearch {
                    // The value of RTLD_DEFAULT is different on each platform
#if canImport(Darwin) || targetEnvironment(exclaveKit) || os(FreeBSD) || os(OpenBSD)
                    let bundleRTLD_DEFAULT = UnsafeMutableRawPointer(bitPattern: -2)
#elseif os(Android) && (arch(arm) || arch(i386))
                    let bundleRTLD_DEFAULT = UnsafeMutableRawPointer(bitPattern: UInt(0xffffffff))
#else
                    let bundleRTLD_DEFAULT: UnsafeMutableRawPointer? = nil
#endif
                    return dlsym(bundleRTLD_DEFAULT, nameCString)
                }
                
                // Not found
                return nil
            }
            
            if result == nil {
#if canImport(os)
                Logger(bundleLoadingLog).error("dlsym cannot find symbol \(name): \(dlerrorString(), privacy: .private)")
#endif
            } else {
#if canImport(os)
                Logger(bundleLoadingLog).debug("dlsym found symbol \(name)")
#endif
            }

            return result
#elseif os(Windows)
            guard let handle, let module = HMODULE(bitPattern: handle) else {
                return nil
            }
            
            guard let procedure = name.withCString({ GetProcAddress(module, $0) }) else {
                return nil
            }
            return unsafeBitCast(procedure, to: UnsafeMutableRawPointer.self)
#else
            // This platform cannot look up symbols
            return nil
#endif
        }
    }
        
    struct StringsState: ~Copyable {
        /// Which kind of source a localized string came from. `.loctable` content is attributed to whichever kind its provenance says it supplies, so a loctable can fill the `.strings` slot, the `.stringsDict` slot, or both.
        enum StringsKind {
            case strings
            case stringsDict
        }

        /// Identifies what we know about one table, in one localization, from one kind of source.
        struct PieceKey: Hashable {
            var tableName: String
            var localization: String
            var kind: StringsKind
        }

        /// What we know about one table, in one localization, from one kind of source. Equivalent of `_CFBundleResolvedStringTableCachePiece`.
        ///
        /// Only the copyable half of the cache lives here. The resolved file paths and their mapped data stay in `stringSources`, which is keyed by the request rather than by the localization the request resolved to.
        struct Piece {
            /// The keys we have loaded, if we have loaded any.
            var stringTable: [String : String]?

            /// Keys we looked for and did not find. Dropped once `contentsComplete` is set, because then anything absent from `stringTable` is already known to be missing.
            var keyMisses: Set<String>?

            /// The loctable sub-table this localization reads from, when the loctable is the source. It can differ from the key's localization, because loctable language names carry product and platform suffixes.
            var loctableLanguage: String?

            /// We have loaded everything this source has for this table.
            var contentsComplete = false

            /// There is no source of this kind for this localization.
            var fileMiss = false

            /// Adds loaded strings, keeping any value already cached for a key. Mutates the table in place: rebuilding it with `merging` copied every cached entry on each insert, which made loading a table one key at a time cost the square of its size.
            mutating func addContents(_ results: [String : String]) {
                if stringTable == nil {
                    stringTable = results
                } else {
                    stringTable!.merge(results) { existing, _ in existing }
                }
            }

            /// Records keys that were looked for and not found. Mutates the set in place, for the same reason as `addContents`.
            mutating func addKeyMisses(_ keys: Set<String>) {
                if keyMisses == nil {
                    keyMisses = keys
                } else {
                    keyMisses!.formUnion(keys)
                }
            }
        }

        /// Equivalent of `_CFBundleStringTableCache.resolvedTables`, flattened so that the two kinds are separate entries.
        private var pieces: [PieceKey : Piece] = [:]

        /// Sorted by each source's table name.
        private var stringSources = UniqueArray<StringsSource>()

        /// The mapped contents of the files the sources above read from, shared between them. A `.loctable` is normally the same file for every localization of the bundle, so without this each localization maps it again.
        private var fileDataCache = StringsFileDataCache()

        mutating func stringTable(from bundle: BundleInner, tryMappingEvenIfNotCached: Bool, localizationNames: [String]?, useCache: Bool, tableName: String, keys: Set<String>?) -> (table: [String: String]?, unresolved: [String : any Sendable]?, localization: String?) {
            guard useCache else {
                // Go straight to loadAndIngest, don't check the cache
                return loadAndIngest(from: bundle, tryMappingEvenIfNotCached: tryMappingEvenIfNotCached, tableName: tableName, localizationNames: localizationNames, useCache: useCache, keysToSearch: keys, requestedKeys: keys)
            }

            let searchList = BundleInner.languageSearchListWithRootDirectory(localizationNames ?? bundle.languageSearchList)

            // Check the cache first. If it cannot answer, it tells us which keys are still outstanding.
            let cached = cachedResult(tableName: tableName, searchList: searchList, keys: keys)
            if let table = cached.table {
                return (table, nil, cached.localization)
            }

#if canImport(os)
            if let remaining = cached.remainingKeys, Logger(bundleStringsLog).isEnabled(type: .debug) {
                Logger(bundleStringsLog).debug("Lazy cache miss for bundle \(bundle.path) keys: \(remaining.joined(separator: ", ")) table: \(tableName)")
            }
#endif

            return loadAndIngest(from: bundle, tryMappingEvenIfNotCached: tryMappingEvenIfNotCached, tableName: tableName, localizationNames: localizationNames, useCache: useCache, keysToSearch: cached.remainingKeys, requestedKeys: keys)
        }

        /// True if `stringTable` took the table from a loctable. A `.strings` file takes precedence over a loctable.
        func isReadFromLoctable(tableName: String, localizationNames: [String]?) -> Bool {
            let found = stringSources.binarySearch(for: (tableName, localizationNames)) { source, search in
                source.compare(tableName: search.0, localizationNames: search.1)
            }
            guard let found else {
                return false
            }
            
            return stringSources[found].isReadFromLoctable
        }

        /// True if `stringTable` found a `.strings` file for the table.
        func isReadFromStringsFile(tableName: String, localizationNames: [String]?) -> Bool {
            let found = stringSources.binarySearch(for: (tableName, localizationNames)) { source, search in
                source.compare(tableName: search.0, localizationNames: search.1)
            }
            guard let found else {
                return false
            }
            return stringSources[found].isReadFromStringsFile
        }

        // MARK: - Reading the cache

        /// Finds the pieces a lookup over `searchList` would resolve to, one per kind. Equivalent of `_CFBundleGetResolvedTableCacheForLocalizations`.
        ///
        /// A recorded file miss with no loctable content means a real lookup would move past that localization, so the walk continues. Anything else — content, a known key miss, or loctable content — means this is where a lookup would land. No entry at all also stops the walk, with a nil piece, because then the cache cannot say what a lookup would find.
        ///
        /// A nil index means every localization in the list is a known miss for that kind, so no source of that kind exists at all.
        private func resolvedPieces(tableName: String, searchList: [String]) -> (strings: Piece?, stringsIndex: Int?, stringsDict: Piece?, stringsDictIndex: Int?) {
            var strings: Piece? = nil
            var stringsIndex: Int? = nil
            var stringsDict: Piece? = nil
            var stringsDictIndex: Int? = nil
            var resolvedStrings = false
            var resolvedStringsDict = false

            for (index, localization) in searchList.enumerated() {
                if resolvedStrings && resolvedStringsDict {
                    break
                }

                if !resolvedStrings {
                    let piece = pieces[PieceKey(tableName: tableName, localization: localization, kind: .strings)]
                    if piece == nil || !piece!.fileMiss || piece!.loctableLanguage != nil {
                        resolvedStrings = true
                        stringsIndex = index
                        strings = piece
                    }
                }

                if !resolvedStringsDict {
                    let piece = pieces[PieceKey(tableName: tableName, localization: localization, kind: .stringsDict)]
                    if piece == nil || !piece!.fileMiss || piece!.loctableLanguage != nil {
                        resolvedStringsDict = true
                        stringsDictIndex = index
                        stringsDict = piece
                    }
                }
            }

            return (strings, stringsIndex, stringsDict, stringsDictIndex)
        }

        /// The keys this piece can neither supply nor rule out.
        private static func unaccountedKeys(_ keys: Set<String>, in piece: Piece) -> Set<String> {
            var result = Set<String>()
            for key in keys {
                if piece.stringTable?[key] != nil {
                    continue
                }
                // A complete piece treats every key absent from its table as missing.
                if piece.contentsComplete || (piece.keyMisses?.contains(key) ?? false) {
                    continue
                }
                result.insert(key)
            }
            return result
        }

        /// The two pieces' contents combined, with the prominent one winning.
        ///
        /// If `keys` is given, only those keys are looked up, so neither table is copied or merged. Otherwise the whole of both tables is combined.
        private static func combined(prominent: Piece?, fallback: Piece?, keys: Set<String>?) -> [String : String] {
            if let keys {
                var result = [String : String](minimumCapacity: keys.count)
                for key in keys {
                    if let value = prominent?.stringTable?[key] ?? fallback?.stringTable?[key] {
                        result[key] = value
                    }
                }
                return result
            }

            var result = fallback?.stringTable ?? [:]
            if let prominentTable = prominent?.stringTable {
                result.merge(prominentTable) { _, new in new }
            }
            return result
        }

        /// Answers a request out of the cache where it can. Equivalent of `_stringTableFromCacheSatisfyingRequest`.
        ///
        /// Returns a table when the cache covers the whole request. Otherwise returns a nil table plus the keys still to look for, or nil keys meaning "load the whole table".
        private func cachedResult(tableName: String, searchList: [String], keys: Set<String>?) -> (table: [String : String]?, remainingKeys: Set<String>?, localization: String?) {
            let (strings, stringsIndex, stringsDict, stringsDictIndex) = resolvedPieces(tableName: tableName, searchList: searchList)

            guard stringsIndex != nil || stringsDictIndex != nil else {
                // Both kinds are known to be missing from every localization, so no file on disk will ever produce a result here.
                return ([:], nil, nil)
            }

            guard let stringsIndex, let stringsDictIndex else {
                // We found one kind to look through but not both; the other is known not to exist.
                let piece = stringsIndex == nil ? stringsDict : strings
                let localization = searchList[stringsIndex ?? stringsDictIndex!]

                guard let piece else {
                    // Nothing is cached for the localization a lookup would resolve to, so everything is outstanding.
                    return (nil, keys, nil)
                }

                if piece.contentsComplete {
                    // Nothing else can be found on disk, so the cached contents are the whole answer.
                    return (piece.stringTable ?? [:], nil, localization)
                }

                guard let keys else {
                    // The whole table was asked for and we have not loaded all of it.
                    return (nil, nil, nil)
                }

                let remaining = Self.unaccountedKeys(keys, in: piece)
                return remaining.isEmpty ? (piece.stringTable ?? [:], nil, localization) : (nil, remaining, nil)
            }

            // We have both kinds to look through. Consult the preferred one first, and only fall back to the other for keys the preferred one is known not to have.
            let stringsIsProminent = stringsIndex < stringsDictIndex
            let prominent = stringsIsProminent ? strings : stringsDict
            let fallback = stringsIsProminent ? stringsDict : strings
            let localization = searchList[stringsIsProminent ? stringsIndex : stringsDictIndex]

            if (prominent?.contentsComplete ?? false) && (fallback?.contentsComplete ?? false) {
                // It is common for only one key to be requested. In that case do not merge the tables, because re-hashing the fallback table is unnecessary work.
                if let keys, keys.count == 1, let key = keys.first, let prominentTable = prominent?.stringTable, let fallbackTable = fallback?.stringTable {
                    return (prominentTable[key] != nil ? prominentTable : fallbackTable, nil, localization)
                }
                return (Self.combined(prominent: prominent, fallback: fallback, keys: keys), nil, localization)
            }

            guard let prominent, let keys else {
                // No cache for the preferred kind, or the whole table was asked for while one kind is incomplete.
                return (nil, keys, nil)
            }

            var remaining = Set<String>()
            var foundInProminent = false
            var foundInFallback = false
            for key in keys {
                if prominent.stringTable?[key] != nil {
                    foundInProminent = true
                    continue
                }

                let prominentKnownMiss = prominent.contentsComplete || (prominent.keyMisses?.contains(key) ?? false)
                guard prominentKnownMiss else {
                    // Until we know the preferred source does not have this key, we may not take the fallback's answer for it.
                    remaining.insert(key)
                    continue
                }

                if let fallback {
                    if fallback.stringTable?[key] != nil {
                        foundInFallback = true
                        continue
                    }
                    if fallback.contentsComplete || (fallback.keyMisses?.contains(key) ?? false) {
                        continue
                    }
                }

                remaining.insert(key)
            }

            if remaining.isEmpty {
                // Return the contents of the tables where we found values. Merging in a table that holds none of the requested keys is wasted work.
                if foundInProminent && foundInFallback {
                    return (Self.combined(prominent: prominent, fallback: fallback, keys: keys), nil, localization)
                } else if foundInProminent {
                    return (prominent.stringTable ?? [:], nil, localization)
                } else if foundInFallback {
                    return (fallback?.stringTable ?? [:], nil, localization)
                } else {
                    return ([:], nil, localization)
                }
            }
            return (nil, remaining, nil)
        }

        func searchStringTable<T>(searchList: [String], _ body: (String, String, String) throws -> T?) rethrows -> T? {
            // Look only at the pieces a lookup with this search list would actually resolve to, so we do not report a string from a localization the bundle would never choose.
            var tableNames = Set<String>()
            for key in pieces.keys {
                tableNames.insert(key.tableName)
            }

            for tableName in tableNames {
                let (strings, stringsIndex, stringsDict, stringsDictIndex) = resolvedPieces(tableName: tableName, searchList: searchList)
                let stringsIsProminent = (stringsIndex ?? Int.max) < (stringsDictIndex ?? Int.max)
                let ordered = stringsIsProminent ? [strings, stringsDict] : [stringsDict, strings]

                for piece in ordered {
                    guard let table = piece?.stringTable else {
                        continue
                    }
                    for (localizedStringKey, localizedStringValue) in table {
                        if let result = try body(tableName, localizedStringKey, localizedStringValue) {
                            // We found it!
                            return result
                        }
                    }
                }
            }
            return nil
        }

        /// Reports what the cache holds for one key, without loading anything. Used only by tests.
        ///
        /// `known` is false when the cache cannot answer for this key. When `known` is true, a nil `value` means the key is known to be absent.
        func testCacheContents(tableName: String, searchList: [String], key: String) -> (known: Bool, value: String?) {
            let cached = cachedResult(tableName: tableName, searchList: searchList, keys: [key])
            return (cached.remainingKeys?.isEmpty ?? true, cached.table?[key])
        }

        // MARK: - Writing the cache

        /// Makes sure both kinds have an entry for this table and localization.
        ///
        /// CFBundle keeps the two kinds together in one per-localization record, so a localization it knows anything about always has an entry for both. `resolvedPieces` depends on that: if the piece for one kind is missing then the piece for the other is missing too, so the two kinds always agree on where the cache stops being able to answer.
        private mutating func ensurePieces(tableName: String, localization: String) {
            let stringsKey = PieceKey(tableName: tableName, localization: localization, kind: .strings)
            if pieces[stringsKey] == nil {
                pieces[stringsKey] = Piece()
            }
            let stringsDictKey = PieceKey(tableName: tableName, localization: localization, kind: .stringsDict)
            if pieces[stringsDictKey] == nil {
                pieces[stringsDictKey] = Piece()
            }
        }

        private mutating func withPiece(tableName: String, localization: String, kind: StringsKind, _ body: (inout Piece) -> Void) {
            ensurePieces(tableName: tableName, localization: localization)
            body(&pieces[PieceKey(tableName: tableName, localization: localization, kind: kind)]!)
        }

        /// Records that the localizations ahead of the ones a lookup resolved to have no source of that kind, so later lookups do not search them again. Equivalent of `_CFBundleIngestResultForBundleCache`.
        private mutating func recordFileMisses(tableName: String, searchList: [String], loader: borrowing StringTableLoader) {
            // When a kind's content came from the loctable rather than a file of its own, remember which loctable sub-table to read. That is also what tells `resolvedPieces` that the file miss recorded below for this localization does not mean "keep looking".
            if let lang = loader.stringsLang, !loader.hasStringsFile, let loctableLang = loader.loctableStringsLang {
                withPiece(tableName: tableName, localization: lang, kind: .strings) { $0.loctableLanguage = loctableLang }
            }
            if let lang = loader.stringsDictLang, !loader.hasStringsDictFile, let loctableLang = loader.loctableStringsDictLang {
                withPiece(tableName: tableName, localization: lang, kind: .stringsDict) { $0.loctableLanguage = loctableLang }
            }

            var searchingStrings = true
            var searchingStringsDict = true

            for localization in searchList {
                guard searchingStrings || searchingStringsDict else {
                    break
                }

                ensurePieces(tableName: tableName, localization: localization)

                if searchingStrings {
                    if let lang = loader.stringsLang, localization == lang {
                        searchingStrings = false
                    }
                    // Record a miss for every localization we passed over, and for the one we landed on if its content came from the loctable rather than a file of its own.
                    if searchingStrings || !loader.hasStringsFile {
                        withPiece(tableName: tableName, localization: localization, kind: .strings) { $0.fileMiss = true }
                    }
                }

                if searchingStringsDict {
                    if let lang = loader.stringsDictLang, localization == lang {
                        searchingStringsDict = false
                    }
                    if searchingStringsDict || !loader.hasStringsDictFile {
                        withPiece(tableName: tableName, localization: localization, kind: .stringsDict) { $0.fileMiss = true }
                    }
                }
            }
        }

        /// Records what a load produced and returns the table to hand to the caller, or nil if the cache has nothing for it. Equivalent of `_copyIngestedCacheResult`.
        private mutating func recordContents(tableName: String, loader: borrowing StringTableLoader, requestedKeys: Set<String>?) -> [String : String]? {
            let stringsLang = loader.stringsLang
            let stringsDictLang = loader.stringsDictLang

            guard stringsLang != nil || stringsDictLang != nil else {
                // Nothing was found at all. The table-wide misses are already recorded, so there is nothing more to do.
                return nil
            }

            if let requestedKeys {
                // Which kind gets first refusal on the requested keys. Keys it did not supply are recorded as misses against it and then offered to the other kind.
                let preferred: (localization: String, kind: StringsKind, results: [String : String])?
                let fallback: (localization: String, kind: StringsKind, results: [String : String])?
                switch (stringsLang, stringsDictLang) {
                case (let strings?, let stringsDict?):
                    if loader.preferStringsDictContent {
                        preferred = (stringsDict, .stringsDict, loader.stringsDictResult)
                        fallback = (strings, .strings, loader.stringsResult)
                    } else {
                        preferred = (strings, .strings, loader.stringsResult)
                        fallback = (stringsDict, .stringsDict, loader.stringsDictResult)
                    }
                case (let strings?, nil):
                    preferred = (strings, .strings, loader.stringsResult)
                    fallback = nil
                case (nil, let stringsDict?):
                    preferred = (stringsDict, .stringsDict, loader.stringsDictResult)
                    fallback = nil
                case (nil, nil):
                    preferred = nil
                    fallback = nil
                }

                var missedKeys = requestedKeys
                if let preferred {
                    let missing = missedKeys.subtracting(preferred.results.keys)
                    withPiece(tableName: tableName, localization: preferred.localization, kind: preferred.kind) { piece in
                        if !preferred.results.isEmpty {
                            piece.addContents(preferred.results)
                        }
                        if !missing.isEmpty {
                            // Lazy loading requires recording misses so we don't repeat lookup for them in the future.
                            piece.addKeyMisses(missing)
                        }
                    }
                    missedKeys = missing
                }
                if let fallback {
                    let missing = missedKeys.subtracting(fallback.results.keys)
                    withPiece(tableName: tableName, localization: fallback.localization, kind: fallback.kind) { piece in
                        if !fallback.results.isEmpty {
                            piece.addContents(fallback.results)
                        }
                        if !missing.isEmpty {
                            piece.addKeyMisses(missing)
                        }
                    }
                }
            } else {
                // The whole table was asked for, so whatever each kind produced is all it has.
                if let stringsLang {
                    let results = loader.stringsResult
                    withPiece(tableName: tableName, localization: stringsLang, kind: .strings) { piece in
                        if results.isEmpty {
                            // A source was found, but there is nothing in it. There is no point reading it again.
                            piece.contentsComplete = true
                        } else {
                            piece.addContents(results)
                        }
                    }
                }
                if let stringsDictLang {
                    let results = loader.stringsDictResult
                    withPiece(tableName: tableName, localization: stringsDictLang, kind: .stringsDict) { piece in
                        if results.isEmpty {
                            piece.contentsComplete = true
                        } else {
                            piece.addContents(results)
                        }
                    }
                }
            }

            if loader.markTableComplete {
                // The load turned out to cover everything these sources have.
                if let stringsLang {
                    withPiece(tableName: tableName, localization: stringsLang, kind: .strings) { $0.contentsComplete = true }
                }
                if let stringsDictLang {
                    withPiece(tableName: tableName, localization: stringsDictLang, kind: .stringsDict) { $0.contentsComplete = true }
                }
            }

            // A complete piece already treats anything absent from its table as missing, so its miss list is redundant.
            if let stringsLang {
                withPiece(tableName: tableName, localization: stringsLang, kind: .strings) { piece in
                    if piece.contentsComplete { piece.keyMisses = nil }
                }
            }
            if let stringsDictLang {
                withPiece(tableName: tableName, localization: stringsDictLang, kind: .stringsDict) { piece in
                    if piece.contentsComplete { piece.keyMisses = nil }
                }
            }

            // Now build the caller's table out of what is cached.
            let stringsPiece = stringsLang.flatMap { pieces[PieceKey(tableName: tableName, localization: $0, kind: .strings)] }
            let stringsDictPiece = stringsDictLang.flatMap { pieces[PieceKey(tableName: tableName, localization: $0, kind: .stringsDict)] }

            if stringsLang != nil && stringsDictLang != nil {
                let prominent = loader.preferStringsDictContent ? stringsDictPiece : stringsPiece
                let fallback = loader.preferStringsDictContent ? stringsPiece : stringsDictPiece
                let result = Self.combined(prominent: prominent, fallback: fallback, keys: requestedKeys)
                return result.isEmpty ? nil : result
            }
            return stringsPiece?.stringTable ?? stringsDictPiece?.stringTable
        }

        // MARK: -

        private mutating func loadAndIngest(from bundle: BundleInner, tryMappingEvenIfNotCached: Bool, tableName: String, localizationNames: [String]?, useCache: Bool, keysToSearch: Set<String>?, requestedKeys: Set<String>?) -> (table: [String: String]?, unresolved: [String : any Sendable]?, localization: String?) {
            // search by first a matching loctable, then the rest?
            
            // TODO: PERF: Consider the case of an empty localization name meaning "default", and also an entry with a localization name that is == to the default. If we want to optimize this, we need to figure out what the default localization is and pass it in here to compare with the localizationNames in the cache.
            let foundEntry = stringSources.binarySearch(for: (tableName, localizationNames)) { source, search in
                source.compare(tableName: search.0, localizationNames: search.1)
            }
            
            // TODO: PERF: We can collapse the "ingest" and "load" into one operation, reducing the need to create intermediate dictionaries or merge results.
            let loader: StringTableLoader
            if let foundEntry {
                // We have previously determined which sources to use for this table name.
                stringSources[foundEntry].load(from: bundle, tryMappingEvenIfNotCached: tryMappingEvenIfNotCached, hasPreviouslyCachedResult: true, dataCache: &fileDataCache)

                loader = StringTableLoader(sources: &stringSources[foundEntry], tableName: tableName, useCache: useCache, keysToSearch: keysToSearch)
            } else {
                var newTable = StringsSource(tableName: tableName, localizationNames: localizationNames)
                newTable.load(from: bundle, tryMappingEvenIfNotCached: tryMappingEvenIfNotCached, hasPreviouslyCachedResult: false, dataCache: &fileDataCache)

                loader = StringTableLoader(sources: &newTable, tableName: tableName, useCache: useCache, keysToSearch: keysToSearch)
                // TODO: Should we still do this if useCache is false?
                newTable.cache(into: &stringSources)
            }
            
            let unresolved: [String : any Sendable]? = if !loader.unresolved.isEmpty {
                loader.unresolved
            } else {
                nil
            }
            
            let sourceLocalizationName = loader.sourceLocalizationName

            guard useCache else {
                return (loader.mergedResult, unresolved, sourceLocalizationName)
            }

            let searchList = BundleInner.languageSearchListWithRootDirectory(localizationNames ?? bundle.languageSearchList)
            recordFileMisses(tableName: tableName, searchList: searchList, loader: loader)

            if let result = recordContents(tableName: tableName, loader: loader, requestedKeys: requestedKeys) {
                return (result, unresolved, sourceLocalizationName)
            }

            // The cache had nothing to hand back, so use what this load produced directly.
            return (loader.mergedResult, unresolved, sourceLocalizationName)
        }
    }
    
    // Used from Bundle_Binary.swift
    internal let mutableState: Mutex<State>
    
    private let stringsState: Mutex<StringsState> = .init(.init())
    
    /// Only used to serialize calls to the `load` method.
    private let loadingLock: Mutex<Bool> = .init(false)
    
    // MARK: - Errors
    
    enum Error : Swift.Error {
        case pathUnreadable
        case pathNotADirectory
#if FOUNDATION_FRAMEWORK
        case plugInAlreadyExists
#endif
        case executableURLDoesNotLookLikeBundle
        /// Thrown if the `failIfNotCached` option is used and we cannot find a bundle.
        case noCachedBundle
    }
    
    // MARK: - Equatable
    
    static func == (lhs: BundleInner, rhs: BundleInner) -> Bool {
        ObjectIdentifier(lhs) == ObjectIdentifier(rhs)
    }
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(self))
    }

    // MARK: - init
    
#if FOUNDATION_FRAMEWORK
    /// Pass `registerAsPlugIn: false` for a bundle that must not be a plug-in even if its Info.plist lists factories, for example because another bundle already registered one of its factory IDs.
    convenience init(path: String, mode: Mode, unique: Bool, registerAsPlugIn: Bool, cacheAllLocalizedStrings: Bool, dynamicRegistrationRequired: inout Bool, state: consuming sending State) {
        // Plug In support. A unique bundle is never a plug-in.
        if !unique, registerAsPlugIn, let plugIns = state.queryTable.infoDictionary.plugIns {
            // We may mutate this later, so copy the data out of the original Info.plist content
            state.plugInFactoryFunctions = plugIns.factories
            state.plugInTypes = plugIns.types
            
            state.isPlugIn = true
            state.loadOnDemand = true
            
#if os(macOS) && !targetEnvironment(exclaveKit)
            state.dynamicRegistrationFunction = plugIns.dynamicRegistrationFunction
            
            // It is the responsibility of the caller of this function to call the handle dynamic registration function once we are out of critical sections
            state.needsDynamicRegistration = plugIns.doDynamicRegistration
            if state.needsDynamicRegistration {
                dynamicRegistrationRequired = true
            }
#endif
            
            for (factoryID, factoryFunc) in plugIns.factories {
                let factoryState = PlugInFactory(functionName: factoryFunc)
                state.factories[factoryID] = factoryState
            }
        }
        
        self.init(path: path, mode: mode, unique: unique, cacheAllLocalizedStrings: cacheAllLocalizedStrings, state: state)
    }
#endif

    init(path: String, mode: Mode, unique: Bool, cacheAllLocalizedStrings: Bool, state: consuming sending State) {
        self.path = path
        // Bundle creation reads the query table from the directory URL of `path`, so use that URL instead of making it again
        self.url = state.queryTable.url

        // Stashed outside the lock since it is immutable
        self.version = state.queryTable.version
        self.mode = mode
        self.unique = unique
        self.cacheAllLocalizedStrings = cacheAllLocalizedStrings
        // Store this outside of the query table so we do not need to take the lock to read it later.
        self.forceCompatibleApp = state.queryTable.forceCompatibleApp

        if let bundleID = state.queryTable.infoDictionary.bundleIdentifier {
            debugIdentifier = bundleID
            // com.apple bundle identifiers are opted into markdown even for 'raw' strings. For compatibility, other bundles get the behavior by using the `localizedAttributedString` API, so that the markdown check does not unexpectedly change existing strings.
            forceMarkdownParsing = bundleID.hasPrefix("com.apple.")
        } else {
            forceMarkdownParsing = false
            debugIdentifier = "<unknown>"
        }
        
        self.mutableState = .init(state)
    }
    
    deinit {
        // Unload first, then disable plugins
        let _ = unload(currentlyUnloadingPlugins: false)

#if FOUNDATION_FRAMEWORK
        // Collect the factory IDs under our own lock, then call the cache with it released. The cache's lock is always the outer lock, so taking it from inside our own would invert that order.
        let factoriesToRemove: [PlugInFactoryID]? = mutableState.withLock { state in
            state.isPlugIn ? Array(state.factories.keys) : nil
        }

        if let factoriesToRemove {
            BundleCache.cache.removeInstanceForFactories(factories: factoriesToRemove)
        }
#endif
    }
    
    // MARK: -
    
    var debugDescription: String {
#if FOUNDATION_FRAMEWORK
        let (binaryType, isLoaded, isPlugIn) = mutableState.withLock { ($0.binaryType, $0.isLoaded, $0.isPlugIn) }
        return "<\(path)> (\(binaryType), \(isPlugIn ? "(plug in) " : "")\(isLoaded ? "loaded" : "not yet loaded"))"
#else
        let (binaryType, isLoaded) = mutableState.withLock { ($0.binaryType, $0.isLoaded) }
        return "<\(path)> (\(binaryType), \(isLoaded ? "loaded" : "not yet loaded"))"
#endif
    }
            
    // MARK: -
        
    // CFBundleGetVersionNumber
    var versionNumber: UInt32 {
        mutableState.withLock { $0.queryTable.infoDictionary.versionNumber }
    }
    
    // CFBundleGetDevelopmentRegion
    var developmentRegion: String? {
        mutableState.withLock { $0.queryTable.infoDictionary.developmentRegion }
    }
    
    // MARK: - Subdirectories
    
    // CFBundleCopySupportFilesDirectoryURL
    var supportFilesDirectoryURL: URL? {
        version.supportFilesDirectoryURL(at: url)
    }
        
    // CFBundleCopyResourcesDirectoryURL
    var resourcesDirectoryURL: URL? {
        version.resourcesDirectoryURL(at: url)
    }
    
    // _CFBundleCopyAppStoreReceiptURL
    // deprecated
    var appStoreReceiptURL: URL? {
        version.appStoreReceiptURL(at: url)
    }
    
    var wrappedBundleURL: URL? {
        version.wrappedBundleURL(at: url)
    }
    
    var wrapperContainerURL: URL? {
        version.wrapperContainerURL(at: url)
    }
        
    var privateFrameworksURL: URL? {
        version.privateFrameworksURL(at: url)
    }
    
    var sharedFrameworksURL: URL? {
        version.sharedFrameworksURL(at: url)
    }
    
    var sharedSupportURL: URL? {
        version.sharedSupportURL(at: url)
    }
        
    var builtInPlugInsURL: URL? {
        version.builtInPlugInsURL(at: url)
    }
         
    // CFBundleCopyExecutableURL
    // _CFBundleCopyExecutableURLInDirectory2 - bundle: argument, URL: bundle URL, exe name: NULL, ignoreCache: false
    var executableURL: URL? {
        _executableURL(auxExecutableName: nil, ignoreCache: false)
    }
    
    // CFBundleCopyAuxiliaryExecutableURL
    // _CFBundleCopyExecutableURLInDirectory2 - bundle: argument, URL: bundle URL, exe name: argument, ignoreCache: true
    func url(forAuxiliaryExecutable executableName: String?) -> URL? {
        _executableURL(auxExecutableName: executableName, ignoreCache: true)
    }

    // MARK: -
    
    var executableName: String? {
        mutableState.withLock { state in
            state.queryTable.infoDictionary.executableName(fallbackURL: url)
        }
    }
        
    /// Given a path to a folder and a name, this returns the URL to the executable in that folder with that name, if it exists, and `nil` otherwise.
    private static func _rawExecutableURL(from url: URL, executableName: String) -> URL? {
        // _CFBundleCopyExecutableURLRaw
#if FOUNDATION_FRAMEWORK && (os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)) && !targetEnvironment(exclaveKit)
        let imageSuffix = __CFGetDYLDImageSuffix().flatMap { String(utf8String: $0) }
        if let imageSuffix {
            let newExeName = if executableName.hasSuffix(".dylib") {
                // Remove the extension, add the image suffix, replace the extension
                executableName.dropLast(6).appending(imageSuffix).appending(".dylib")
            } else {
                executableName.appending(imageSuffix)
            }
            
            let executableURL = URL(filePath: newExeName, directoryHint: .notDirectory, relativeTo: url)
            if executableURL.existsOrIsInSharedCache {
                return executableURL
            }
        }
#endif
        for fileName in BundlePlatformLayout.current.executableFileNames(for: executableName) {
            let executableURL = URL(filePath: fileName, directoryHint: .notDirectory, relativeTo: url)
            if executableURL.existsOrIsInSharedCache {
                return executableURL
            }
        }

        return nil
    }
    
    // _CFBundleCopyExecutableURLInDirectory
    // _CFBundleCopyExecutableURLInDirectory2 - bundle: NULL, URL: argument, exe name: NULL, ignoreCache: true
    static func executableURL(at url: URL) -> URL? {
        guard let queryTable = BundleQueryTable(url: url, forceCompatibleApp: false, isMain: false, filteredKeyPaths: InfoDictionary.keysForExecutableName) else {
            return nil
        }
        
        guard let executableName = queryTable.infoDictionary.executableName(fallbackURL: url) else {
            return nil
        }
        
#if targetEnvironment(simulator)
        let doExecSearch = true
#elseif (os(iOS) || os(watchOS) || os(tvOS) || os(visionOS)) && !targetEnvironment(exclaveKit)
        let doExecSearch = false
#else
        let doExecSearch = true
#endif
        
        var executableURL: URL?
        
        // Now, look for the executable inside the bundle.
        if doExecSearch && queryTable.version != .oldStyleResources {
            if let exeDirURL = queryTable.version.executableURL(at: url) {
                
                let exeSubdirURL = URL(filePath: _platformExecutablesSubdirectoryName, directoryHint: .isDirectory, relativeTo: exeDirURL)
                
                executableURL = _rawExecutableURL(from: exeSubdirURL, executableName: executableName)
                if executableURL == nil {
                    executableURL = _rawExecutableURL(from: exeDirURL, executableName: executableName)
                }
            }
        }
        
        // If this was an old bundle, or we did not find the executable in the Executables subdirectory, look directly in the bundle wrapper.
        if executableURL == nil {
            executableURL = _rawExecutableURL(from: url, executableName: executableName)
        }
        
#if os(Windows)
        if executableURL == nil {
            executableURL = windowsExecutablesFolderURL(for: url, executableName: executableName)
        }
#endif
        
        return executableURL
    }

#if os(Windows)
    /// The executable of the main bundle can be in the Executables folder next to the folder that holds the bundle.
    private static func windowsExecutablesFolderURL(for bundleURL: URL, executableName: String) -> URL? {
        let executablesURL = URL(filePath: "../../Executables", directoryHint: .isDirectory, relativeTo: bundleURL)
        return _rawExecutableURL(from: executablesURL, executableName: executableName)
    }
#endif

    // _CFBundleCopyExecutableURLInDirectory2 -- but bundle-required.
    static func _executableURL(at url: URL, executableName: String, version: BundleVersion, lookupMainExe: Bool) -> URL? {
#if os(iOS) && !targetEnvironment(simulator) && !targetEnvironment(exclaveKit)
        let doExecSearch = false
#else
        let doExecSearch = true
#endif
        
        var result: URL?
        
#if os(Linux) || os(FreeBSD) || os(OpenBSD) || os(WASI)
        // For a FHS installed bundle, the URL points to share/Bundle.resources, and the executable is in the prefix.
        let layout = BundlePlatformLayout.current
        let bundlePath = url.fileSystemPath()
        let isFHSInstalledBundle = layout.isFHSInstalledBundle(atPath: bundlePath)
        
        if lookupMainExe && isFHSInstalledBundle {
            for directory in layout.fhsExecutableDirectories(forBundleAtPath: bundlePath) {
                if let found = _rawExecutableURL(from: URL(filePath: directory, directoryHint: .isDirectory), executableName: executableName) {
                    return found
                }
            }
        }
#endif
        
        // Now, look for the executable inside the bundle.
        if doExecSearch && version != .oldStyleResources {
#if os(Linux) || os(FreeBSD) || os(OpenBSD) || os(WASI)
            let exeDirURL: URL? = if isFHSInstalledBundle {
                URL(filePath: layout.fhsExecutablesDirectory(forBundleAtPath: bundlePath), directoryHint: .isDirectory)
            } else {
                version.executableURL(at: url)
            }
#else
            let exeDirURL = version.executableURL(at: url)
#endif
            
            if let exeDirURL {
                let exeSubdirURL = URL(filePath: _platformExecutablesSubdirectoryName, directoryHint: .isDirectory, relativeTo: exeDirURL)
                
                result = _rawExecutableURL(from: exeSubdirURL, executableName: executableName)
                if result == nil {
                    result = _rawExecutableURL(from: exeDirURL, executableName: executableName)
                }
            }
        }

        // If this was an old bundle, or we did not find the executable in the Executables subdirectory, look directly in the bundle wrapper.
        if result == nil {
            result = _rawExecutableURL(from: url, executableName: executableName)
        }

#if os(Windows)
        // If we still haven't found the exe, look in the Executables folder. But only for the main bundle exe
        if result == nil && lookupMainExe {
            result = windowsExecutablesFolderURL(for: url, executableName: executableName)
        }
#endif
        return result
    }

    // _CFBundleCopyExecutableURLInDirectory2 -- but bundle-required.
    private func _executableURL(auxExecutableName: String?, ignoreCache: Bool) -> URL? {
        let lookupMainExe = auxExecutableName != nil ? false : true
        
        if lookupMainExe {
            let (hasNoExecutable, cachedExecutablePath) = mutableState.withLock { state in
                (state.hasNoExecutable, state.executableURL)
            }

            if hasNoExecutable {
                return nil
            }

            if let cachedExecutablePath, !ignoreCache {
                return cachedExecutablePath
            }
        }
        
        let executableName = auxExecutableName ?? executableName
        guard let executableName else { return nil }

        let result = Self._executableURL(at: url, executableName: executableName, version: version, lookupMainExe: lookupMainExe)
        
        // Are we going to cache it?
        if let result, lookupMainExe && !ignoreCache {
            mutableState.withLock { state in
                // It's possible another thread set the value, but that's ok.
                state.executableURL = result
            }
        }
        
        if result == nil && lookupMainExe {
            mutableState.withLock { state in
                state.binaryType = .noBinary
            }
        }
        
        return result
    }
    
    /// Makes this bundle report no executable. Used for a fallback main bundle whose executable is not known.
    func setHasNoExecutable() {
        mutableState.withLock { state in
            state.hasNoExecutable = true
            state.executableURL = nil
            state.binaryType = .noBinary
        }
    }

    var executableIsLoaded: Bool {
        mutableState.withLock { $0.isLoaded }
        // The answer could have changed by this point, but the function is inherently racy
    }
        
    var executableType: ExecutableType {
        guard let url = executableURL else {
            return .otherExecutableType
        }
        
        let binaryType = BinaryType(url: url)
        switch binaryType {
        case .CFMBinary:
            return .PEFExecutableType
        case .DYLDExecutableBinary, .DYLDBundleBinary, .DYLDFrameworkBinary:
            return .machOExecutableType
        case .DLLBinary:
            return .DLLExecutableType
        case .ELFBinary:
            return .ELFExecutableType
        default:
            return .otherExecutableType
        }
    }
    
    // CFBundleCopyExecutableArchitectures
    // historically this returns nil instead of an empty array in case of failure
    var executableArchitectures: [Int32]? {
#if targetEnvironment(exclaveKit)
        // ExclaveKit does not inspect the Mach-O header of the executable
        return nil
#elseif !canImport(Darwin)
        // Read the ELF or PE header. Mapping avoids reading the whole executable where the platform supports it.
        guard let executableURL, let data = try? Data(contentsOf: executableURL, options: .alwaysMapped) else {
            return nil
        }
        return Self.executableArchitectures(fromHeader: data.span)
#else
        guard let executableURL else {
            return nil
        }
        
        // Part of _CFBundleGrokMachType
        return executableURL.withUnsafeFileSystemRepresentation { fsRep in
            var result: [cpu_type_t] = []
            guard let fsRep else { return result }
            
            macho_for_each_slice(fsRep) { header, _, _, _ in
                result.append(header.pointee.cputype)
            }
            return result
        }
#endif
    }
    
    /// Whether `header` starts like a file that a dynamic loader can open on platforms other than the Apple platforms: an ELF file, or a PE file (which starts with an MS-DOS header).
    static func isLoadableBinaryHeader(_ header: Span<UInt8>) -> Bool {
        startsLikeELF(header) || startsLikePE(header)
    }

    /// Whether `bytes` starts with the ELF magic number, "\x7FELF".
    private static func startsLikeELF(_ bytes: Span<UInt8>) -> Bool {
        bytes.count >= 4 && bytes[0] == 0x7F && bytes[1] == 0x45 && bytes[2] == 0x4C && bytes[3] == 0x46
    }

    /// Whether `bytes` starts with the MS-DOS magic number, "MZ", which every PE file starts with.
    private static func startsLikePE(_ bytes: Span<UInt8>) -> Bool {
        bytes.count >= 2 && bytes[0] == 0x4D && bytes[1] == 0x5A
    }

    /// The CPU type of an ELF or PE executable, as an `NSBundleExecutableArchitecture` value (the Mach-O CPU type). `nil` if `header` is neither format, or the machine has no such value. Only the first 4096 bytes of `header` are read.
    static func executableArchitectures(fromHeader header: Span<UInt8>) -> [Int32]? {
        let bytes = header.extracting(0 ..< min(header.count, 4096))

        // NSBundleExecutableArchitecture values
        let i386: Int32 = 0x00000007
        let x86_64: Int32 = 0x01000007
        let arm: Int32 = 0x0000000c
        let arm64: Int32 = 0x0100000c
        let ppc: Int32 = 0x00000012
        let ppc64: Int32 = 0x01000012

        if startsLikeELF(bytes) {
            // ELF: e_ident[EI_DATA] is 2 for big-endian, and e_machine is the 16 bits at offset 18
            guard bytes.count >= 20 else {
                return nil
            }
            let rawMachine = bytes.bytes.unsafeLoadUnaligned(fromByteOffset: 18, as: UInt16.self)
            let machine = bytes[5] == 2 ? UInt16(bigEndian: rawMachine) : UInt16(littleEndian: rawMachine)
            switch machine {
            case 3: return [i386]       // EM_386
            case 62: return [x86_64]    // EM_X86_64
            case 40: return [arm]       // EM_ARM
            case 183: return [arm64]    // EM_AARCH64
            case 20: return [ppc]       // EM_PPC
            case 21: return [ppc64]     // EM_PPC64
            default: return nil
            }
        }

        if startsLikePE(bytes) {
            // PE: the offset of the "PE\0\0" signature is the 32 bits at 0x3C, and the machine follows the signature. All values are little-endian.
            guard bytes.count >= 0x40 else {
                return nil
            }
            // Compare before converting: Int is 32 bits on some platforms
            let rawOffset = UInt32(littleEndian: bytes.bytes.unsafeLoadUnaligned(fromByteOffset: 0x3C, as: UInt32.self))
            guard rawOffset < UInt32(bytes.count) else {
                return nil
            }
            let peOffset = Int(rawOffset)
            guard peOffset + 6 <= bytes.count,
                  bytes[peOffset] == 0x50, bytes[peOffset + 1] == 0x45, bytes[peOffset + 2] == 0, bytes[peOffset + 3] == 0 else {
                return nil
            }
            let machine = UInt16(littleEndian: bytes.bytes.unsafeLoadUnaligned(fromByteOffset: peOffset + 4, as: UInt16.self))
            switch machine {
            case 0x014C: return [i386]      // IMAGE_FILE_MACHINE_I386
            case 0x8664: return [x86_64]    // IMAGE_FILE_MACHINE_AMD64
            case 0x01C4: return [arm]       // IMAGE_FILE_MACHINE_ARMNT
            case 0xAA64: return [arm64]     // IMAGE_FILE_MACHINE_ARM64
            default: return nil
            }
        }

        return nil
    }

    var effectiveLayoutVersion: BundleVersion {
        // Only do this dance for 'old style' resources bundle, and no Info.plist
        guard version == .oldStyleResources else {
            return version
        }
        
        guard mutableState.withLock({ $0.queryTable.infoDictionary.contents.count == 0 }) else {
            return version
        }
        
        guard let executableURL else {
            return .notABundle
        }
        
        
        return mutableState.withLock { state in
            if state.binaryType == .unknownBinary {
                state.binaryType = BinaryType(url: executableURL)
            }
            
            if state.binaryType == .CFMBinary || state.binaryType == .unreadableBinary {
                return .notABundle
            }
            
            return version
        }
    }

    // MARK: - Load and Unload
    
    // Split out so we can either block, or not, while it is being called.
#if FOUNDATION_FRAMEWORK
    private typealias LoadResult = (AnyClass?, [Notification])
#else
    private typealias LoadResult = Void
#endif

    private func _load(global: Bool, setUpClasses: Bool) throws -> LoadResult {
        let exeURL = executableURL

        let (binaryType, isLoaded) = mutableState.withLock { state in
            if let exeURL {
                // make sure we know whether bundle is already loaded or not. Suppress the result.
                state.dlfcnCheckLoaded(at: exeURL, bundleURL: url)
                
                // We might need to figure out what it is
                if state.binaryType == .unknownBinary {
                    state.binaryType = BinaryType(url: exeURL)
                }
            } else {
                state.binaryType = .noBinary
            }
            
            return (state.binaryType, state.isLoaded)
        }
        
#if FOUNDATION_FRAMEWORK
        // Do this outside the lock so we do not hold the global lock inside our own lock
        BundleCache.cache.unscheduleForUnloading(bundle: self)
#endif

#if FOUNDATION_FRAMEWORK
        var headers: [UnsafePointer<mach_header>] = []
        var notificationArray: [Notification] = []
        var emitBundleDidLoadNotifications = false
#endif

        // When the image is already present in the process there is nothing to load, and no list of loaded images is produced. Skip straight to resolving the principal class below, which is the only part that still applies.
        if !isLoaded {
            // Some binary types cannot be loaded. Report them without calling dlopen.
            switch binaryType {
            case .noBinary:
#if canImport(os)
                Logger(bundleLoadingLog).error("Cannot find executable for \(self.path, privacy: .public)")
#endif
                throw error(for: .notFound, executableURL: exeURL)
            case .DYLDExecutableBinary:
                // A main program cannot be loaded into another process
#if canImport(os)
                Logger(bundleLoadingLog).error("Attempt to load executable of a type that cannot be dynamically loaded for \(self.path, privacy: .public)")
#endif
                throw error(for: .notLoadable, executableURL: exeURL)
            case .CFMBinary:
#if canImport(os)
                Logger(bundleLoadingLog).error("Cannot recognize type of executable for \(self.path, privacy: .public)")
#endif
                throw error(for: .notLoadable, executableURL: exeURL)
            default:
                break
            }

            // frameworks always use force global
            let forceGlobal = binaryType == .DYLDFrameworkBinary || global

#if FOUNDATION_FRAMEWORK
            let loadListener = ImageLoadListener.listener
            loadListener.setThreadIsLoading()
            defer {
                // Remove the thread specific data flag and free any allocated buffers
                loadListener.cleanupThread()
            }
#endif

            // Some applications may call API like CFBundleGetBundleWithIdentifier during library initialization. This could wind up recursively taking this lock. Therefore, even though it results in the potential for a race on the internals of bundle's data structures, we have to unlock before calling out to dlopen.
#if canImport(Darwin) || canImport(Glibc) || canImport(Musl) || canImport(Android) || targetEnvironment(exclaveKit)
            try dlfcnLoadBundle(forcingGlobal: forceGlobal, debugIdentifier: debugIdentifier)
#elseif os(Windows)
            try dllLoad(debugIdentifier: debugIdentifier)
#else
            // This platform cannot load code into the process (for example, WASI has no dlopen)
#if canImport(os)
            Logger(bundleLoadingLog).error("Cannot load code on this platform for \(self.path, privacy: .public)")
#endif
            throw error(for: .notLoadable, executableURL: exeURL)
#endif

#if FOUNDATION_FRAMEWORK && os(macOS) && !targetEnvironment(exclaveKit)
            // Do this outside of the lock
            handleDynamicRegistration()
#endif

#if FOUNDATION_FRAMEWORK
            emitBundleDidLoadNotifications = _NSBundleDidLoadNotificationPayloadArray.emitBundleDidLoadNotifications()
            // Retrieve and process the list of loaded images
            headers = loadListener.loadedImages()
#endif
        }

#if FOUNDATION_FRAMEWORK
        // At this point, we've done the traditional "CF" bundle loading things. A load through the CF API stops here: it does not record classes, find the principal class, or post notifications.
        guard setUpClasses else {
            return (nil, [])
        }

        // Now on to the traditional "NS" bundle loading things. Record the first class of each image that was loaded, then find the principal class of this bundle.
        for header in headers {
            guard let libraryPathCStr = dyld_image_path_containing_address(header) else {
                continue
            }
#if targetEnvironment(exclaveKit)
            // Use UTF-8 here
            let libraryPath = String(cString: libraryPathCStr)
#else
            let libraryPath = FileManager.default.string(withFileSystemRepresentation: libraryPathCStr, length: strlen(libraryPathCStr))
#endif
            let frameworkPath = BundleInner.frameworkPathFromLibraryPath(libraryPath) ?? BundleInner.bundlePathFromExecutablePath(libraryPath)

            // Update each bundle to indicate that it is loaded, creating a bundle for each one.
            if let bundle = try? BundleCache.cache.bundle(at: frameworkPath, mode: .normal, options: [], filteredInfoKeyPaths: nil) {
                
                bundle.inner.recordLoadedImage(header)
                
                if emitBundleDidLoadNotifications {
                    let payloadArray = _NSBundleDidLoadNotificationPayloadArray(header: header)
                    notificationArray.append(Notification(name: Bundle.didLoadNotification, object: bundle, userInfo: ["NSLoadedClasses" : payloadArray]))
                }
            }
        }

        return (resolvePrincipalClass(), notificationArray)
#endif
    }
    
    /// Load the bundle's executable code.
    /// `NSBundle` will set global, blocking and setUpClasses to true. `CFBundle` will set them to false.
    /// If blocking is true, we hold a lock until we grab the principal class. That means many threads racing on bundle creation will wait, and `principalClass` will not return a nil value while the bundle is loading.
    /// If setUpClasses is false, only the executable is opened: no classes are recorded, no principal class is found or initialized, and no notification is posted. This is used when calling from CoreFoundation API, as a compatibility measure.
    func load(global: Bool, blocking: Bool, setUpClasses: Bool) throws {
#if FOUNDATION_FRAMEWORK
        let classToInitialize: AnyClass?
        let notificationArray: [Notification]
        
        if blocking {
            (classToInitialize, notificationArray) = try loadingLock.withLock { _ in
                try _load(global: global, setUpClasses: setUpClasses)
            }
        } else {
            (classToInitialize, notificationArray) = try _load(global: global, setUpClasses: setUpClasses)
        }
        
        if let classToInitialize {
            // This is a very Obj-C concept, so we call into ObjC to do it. This ensures that +[cls self] is invoked, which is not the same as calling `cls.self` from Swift.
            _NSBundleInitializePrincipalClass(classToInitialize)
        }
        
        if !notificationArray.isEmpty {
            for notification in notificationArray {
                NotificationCenter.default.post(notification)
            }
        }
#else
        if blocking {
            try loadingLock.withLock { _ in
                try _load(global: global, setUpClasses: setUpClasses)
            }
        } else {
            try _load(global: global, setUpClasses: setUpClasses)
        }
#endif
    }
    
#if FOUNDATION_FRAMEWORK
    private static func findFirstClassName(header: UnsafePointer<mach_header>) -> String? {
        if let firstClass = objc_enumerateClasses(fromImage: .machHeader(header), matchingNamePrefix: nil, conformingTo: nil, subclassing: nil).makeIterator().next() {
            return String(utf8String: class_getName(firstClass))
        } else {
            return nil
        }
    }

    /// Mark a bundle as present when an NSBundle load brought in its image, either because the image is the bundle's own executable or because a loaded image links it. Also record the first class in the image, which is the fallback principal class.
    /// This does not find or initialize a principal class. Only the bundle that is loading does that, in `resolvePrincipalClass`.
    private func recordLoadedImage(_ header: UnsafePointer<mach_header>) {
        mutableState.withLock { state in
            state.markPresent()

            if state.firstClassName == nil {
                state.firstClassName = Self.findFirstClassName(header: header)
            }
        }
    }

    private var firstClassName: String? {
        mutableState.withLock { $0.firstClassName }
    }

    /// Find the principal class of a loaded bundle and store it. Returns the class only if this call stored it, so that the caller sends `+self` to it once.
    private func resolvePrincipalClass() -> AnyClass? {
        // Read the names with our lock held, but look the classes up with it released. `NSClassFromString` calls into the ObjC runtime, which realizes the class and can run code that comes back into Bundle (see the comment about `dlopen` in `_load`).
        let names: (infoDict: String?, firstClass: String?)? = mutableState.withLock { state in
            // We only look for a class if we haven't already set one up in the bundle
            guard state.isLoaded, state.principalClass == nil else {
                return nil
            }

            return (state.queryTable.infoDictionary.principalClassIfPresent, state.firstClassName)
        }

        guard let names else {
            return nil
        }

        var principalClass: AnyClass?
        // If set, the name to write as NSPrincipalClass in the Info dictionary. Changing the Info dictionary after it is read is undesirable, but clients depend on this long-standing behavior: after load, NSPrincipalClass names the class that was actually used.
        var replacementName: String?

        if let infoDictName = names.infoDict {
            if let cls = NSClassFromString(infoDictName) {
                principalClass = cls
            } else if let firstClassName = names.firstClass {
                // The Info.plist specified a class which we could not find in the runtime.
#if canImport(os)
                Logger(bundleLoadingLog).debug("Bundle \(self.url) principal class is using first class name \(firstClassName) because the bundle's principal class name \(infoDictName) is not present")
#endif
                principalClass = NSClassFromString(firstClassName)
                replacementName = firstClassName
            }
        } else if let firstClassName = names.firstClass {
            // There is no NSPrincipalClass in the Info.plist. Use the first one from loading it, if we know it.
#if canImport(os)
            Logger(bundleLoadingLog).debug("Bundle \(self.url) principal class is using first class name \(firstClassName) because the bundle has no principal class name")
#endif
            principalClass = NSClassFromString(firstClassName)
            replacementName = firstClassName
        } else if let otherFirstClassName = firstClassNameFromResolvedBundle() {
            // The bundle's URL is a firmlink or symlink, and the loaded image was recorded on the bundle at the resolved path. Without this lookup, a bundle opened through the link would have no principal class.
            principalClass = NSClassFromString(otherFirstClassName)
            replacementName = otherFirstClassName
        }

        guard principalClass != nil || replacementName != nil else {
#if canImport(os)
            Logger(bundleLoadingLog).debug("Bundle \(self.url) principal class is nil because all fallbacks have failed")
#endif
            return nil
        }

        return mutableState.withLock { state -> AnyClass? in
            // Another thread may have set the class while we were outside the lock
            guard state.principalClass == nil else {
                return nil
            }

            if let replacementName {
                state.queryTable.infoDictionary.resetPrincipalClass(to: replacementName)
            }
            state.principalClass = principalClass
            return principalClass
        }
    }

    /// When the loaded image path resolves to a different bundle than this one, the image's first class is recorded on that other bundle. Get it from there.
    private func firstClassNameFromResolvedBundle() -> String? {
        // Call this with our own lock released. It consults the bundle cache and reads another bundle's state, and the cache's lock is always the outer lock - every table operation inside it reads a bundle's identifier or version, which takes that bundle's lock. Taking the cache lock from inside our own would invert that order.

        // This will only take effect if the bundle was created via CF API - NS API will always resolve symlinks.
        let resolvedPath = path.resolvingSymlinksInPath
        let resolvedURL = URL(filePath: resolvedPath, directoryHint: .checkFileSystem)

        // Ensure that we're not referencing ourselves before continuing. We don't want to look up the same bundle we're operating on now.
        guard resolvedURL != url else {
            return nil
        }

        // We only want to see if it exists. Don't create a new bundle for the resolved path.
        guard let resolvedBundle = try? BundleCache.cache.bundle(at: resolvedPath, mode: .normal, options: [.failIfNotCached], filteredInfoKeyPaths: nil),
              self != resolvedBundle.inner else {
            return nil
        }

        return resolvedBundle.inner.firstClassName
    }
    
#endif
    
    // _CFBundleDlfcnCheckLoaded
    internal func checkLoaded() -> (Bool, BinaryType) {
        let executableURL = self.executableURL

        return mutableState.withLock { state in
            if let executableURL {
                state.dlfcnCheckLoaded(at: executableURL, bundleURL: url)
            } else {
                state.binaryType = .noBinary
            }
            
            // We might need to figure out what it is
            if let executableURL, state.binaryType == .unknownBinary {
                state.binaryType = BinaryType(url: executableURL)
            }
            
            if state.isLoaded {
                return (true, state.binaryType)
            }
            
            return (false, state.binaryType)
        }
    }
    
    // CFBundlePreflightExecutable
    func preflight() throws {
        let (isLoaded, binaryType) = checkLoaded()
        
        guard !isLoaded else { return }
        
        switch binaryType {
#if canImport(Darwin) || canImport(Glibc) || canImport(Musl) || canImport(Android) || targetEnvironment(exclaveKit)
        case .unreadableBinary:
            try dlfcnPreflight(debugIdentifier: debugIdentifier)
#endif
#if canImport(Darwin)
        case .DYLDBundleBinary:
            try dlfcnPreflight(debugIdentifier: debugIdentifier)
        case .DYLDExecutableBinary:
#if canImport(os)
            Logger(bundleResourceLog).error("Attempt to load executable of a type that cannot be dynamically loaded for \(self.path, privacy: .public)")
#endif
            throw error(for: .notLoadable, executableURL: self.executableURL)
        case .DYLDFrameworkBinary:
            try dlfcnPreflight(debugIdentifier: debugIdentifier)
#endif
#if canImport(Darwin) || canImport(Glibc) || canImport(Musl) || canImport(Android) || targetEnvironment(exclaveKit)
        case .unknownBinary, .ELFBinary:
            try dlfcnPreflight(debugIdentifier: debugIdentifier)
#endif
#if os(Windows)
        case .DLLBinary:
            // There is no preflight function on Windows, so check the start of the file, as on the other platforms
            guard let executableURL else {
                throw error(for: .notFound, executableURL: nil)
            }
            try preflightHeader(of: executableURL)
#endif
        default:
            // including .noBinary, .CFMBinary, and any cases not handled on this platform
#if canImport(os)
            Logger(bundleResourceLog).error("Cannot find executable for \(self.path, privacy: .public)")
#endif
            throw error(for: .notFound, executableURL: executableURL)
        }
    }
        
    /// Beware of a race - it is possible for the answer to change
    var isLoaded: Bool {
        mutableState.withLock {
            $0.isLoaded
        }
    }

    /// Record that the code is in the process, for example because a class from it was found. A bundle that already holds a handle keeps it.
    func markPresent() {
        mutableState.withLock {
            $0.markPresent()
        }
    }

    var principalClass: AnyClass? {
        mutableState.withLock {
            $0.principalClass
        }
    }

#if !FOUNDATION_FRAMEWORK
    /// Records the principal class found from the Info.plist. A class that is already recorded is kept.
    func setPrincipalClass(_ cls: AnyClass) {
        mutableState.withLock {
            if $0.principalClass == nil {
                $0.principalClass = cls
            }
        }
    }
#endif
    
    // CFBundleGetFunctionPointerForName
    func functionPointer(forName functionName: String, globalSearch: Bool) -> UnsafeMutableRawPointer? {
        do {
            // Load if necessary. Legacy CF entry point - not global, not blocking.
            try load(global: false, blocking: false, setUpClasses: false)
            return mutableState.withLock { state in
                state.dlfcnGetSymbol(byName: functionName, isFunction: true, globalSearch: globalSearch)
            }
        } catch {
            return nil
        }
    }
        
    // CFBundleGetDataPointerForName
    func dataPointer(forName symbolName: String) -> UnsafeMutableRawPointer? {
        do {
            // Load if necessary. Legacy CF entry point - not global, not blocking.
            try load(global: false, blocking: false, setUpClasses: false)
            return mutableState.withLock { state in
                state.dlfcnGetSymbol(byName: symbolName, isFunction: false, globalSearch: false)
            }
        } catch {
            return nil
        }
    }
    
#if FOUNDATION_FRAMEWORK && os(macOS) && !targetEnvironment(exclaveKit)
    // _CFPlugInHandleDynamicRegistration
    func handleDynamicRegistration() {
        // Checked again here, so that no path can run the registration function in a process that may not use it.
        guard _foundation_swift_bundle_dynamic_plugin_registration_allowed() else {
            return
        }

        let (continueRegistration, dynamicRegistrationFunction) = mutableState.withLock { state in
            // In order to proceed, it must be a plugin, loaded, and need dynamic registration
            guard state.isPlugIn && state.isLoaded && state.needsDynamicRegistration else {
                return (false, state.dynamicRegistrationFunction)
            }
            
            if state.isDoingDynamicRegistration {
                // We're in the middle of doing it right now...
                // (recursive lock)
                return (false, state.dynamicRegistrationFunction)
            }
            
            state.needsDynamicRegistration = false
            state.loadOnDemand = false
            state.isDoingDynamicRegistration = true
            
            return (true, state.dynamicRegistrationFunction)
        }
        
        guard continueRegistration else {
            return
        }
        
        // Outside of the lock, look up the function pointer
        if let functionPointer = functionPointer(forName: dynamicRegistrationFunction, globalSearch: false) {
            // The function registers its factories on the CFPlugInRef it receives, so it must get the Bundle object, which is toll-free bridged with CFPlugIn. This object is not.
            if let outer {
                // Outside of the lock, call out to the dynamic registration function
                // TODO: stack canary frame: "__CFPLUGIN_IS_CALLING_OUT_TO_A_DYNAMIC_REGISTRATION_FUNCTION__"

                let f = unsafeBitCast(functionPointer, to: CFPlugInDynamicRegisterFunction.self)
                f(unsafeBitCast(outer, to: CFPlugIn.self))
            } else {
#if canImport(os)
                Logger(plugInLog).error("Cannot do dynamic registration for plug-in \(self.path, privacy: .private): no bundle object")
#endif
            }
        }
        
        let unloadNow = mutableState.withLock { state in
            state.isDoingDynamicRegistration = false
            
            // Unload now if we can/should.
            if state.loadOnDemand && state.instanceCount == 0 {
                return true
            } else {
                return false
            }
        }
        
        if unloadNow {
            // Unload outside of the lock
            let _ = unload(currentlyUnloadingPlugins: false)
        }
    }
#endif
    
    // MARK: - Localizations (lproj)
    
    /// Names the localization of content found in the resources root instead of an `.lproj` directory, for the benefit of caches keyed by localization. Equivalent of `_CFBundleCacheRootDirectoryLocalizationKey`.
    static let rootDirectoryLocalizationName = ""

    /// Equivalent of `_CFBundleBaseDirectory`.
    static let baseLocalizationName = "Base"

    /// Extends a language search list with the two localizations resource lookup falls back to after the requested languages: `Base.lproj`, then the resources root.
    ///
    /// Localized string caches are keyed by the localization a lookup resolved to, and either fallback can be that resolution, so both need a name in the list. Equivalent of `_CFBundleCopyLanguageSearchListWithRootDirectory`.
    static func languageSearchListWithRootDirectory(_ original: [String]) -> [String] {
        original + [baseLocalizationName, rootDirectoryLocalizationName]
    }

    var isMain: Bool {
        switch mode {
        case .main(_): true
        default: false
        }
    }
    
    // _CFBundleCopyBundleLocalizations / CFBundleCopyLocalizations
    var bundleLocalizations: [String] {
        return mutableState.withLock { state in
            state.queryTable.bundleLocalizations()
        }
    }
    
    func bundleLocalizationsAddingDevelopmentLocalizationOnlyIfContainsBaseLProj() -> [String] {
        mutableState.withLock { state in
            state.queryTable.bundleLocalizationsAddingDevelopmentLocalizationOnlyIfContainsBaseLProj()
        }
    }
    
    /// This is the funnel point for looking up languages for a particular bundle. The returned order reflects the user preferences.
    var languageSearchList: [String] {
        mutableState.withLock { state in
            return state.queryTable.languageSearchListInBundle(considerMain: true)
        }
    }
    
    internal var allowMixedLocalizations: Bool {
        // Do not call the usual 'objectForInfoDictionaryKey' method, as it localizes the Info.plist content, which recurisvely calls back into Locale
        mutableState.withLock { state in
            state.queryTable.infoDictionary.allowMixedLocalizations
        }
    }

    /// The language search list this bundle contributes to the whole process when it is the main bundle. See `BundleLocale.preferredLanguages(inList:...)` for the consumer.
    internal var languageSearchListIgnoringMainBundle: [String] {
        mutableState.withLock { state in
            // Be sure not to consider the main bundle - this bundle is the main bundle.
            state.queryTable.languageSearchListInBundle(considerMain: false)
        }
    }
        
    // MARK: - Resource Lookup
    
    enum LanguageSearchList : CustomDebugStringConvertible {
        /// Do not look in lproj directories
        case unlocalized
        
        /// Look in a specific lproj directory
        case localized(String)
        
        // In an ideal world the following two cases would be able to hold a borrow to the language list, or it could be stored inside the BundleQueryTable. But it results in overlapping access.
        
        /// Look in the localizations specified in the directory
        case inDirectory
        
        /// Look in the localizations
        case inBundle
        
        var debugDescription: String {
            switch self {
            case .unlocalized: "unlocalized"
            case .localized(let loc): "localization \(loc)"
            case .inBundle: "use bundle"
            case .inDirectory: "use directory"
            }
        }
        
        var useBase: Bool {
            switch self {
            case .unlocalized, .localized(_): false
            case .inBundle, .inDirectory: true
            }
        }
    }

    /// Funnel point for single-resource lookups in the bundle. This underscored version is private because it does not do additional logging (that is left to the callers).
    private func _withEntry<T: Sendable>(name: String, type: String?, subdirectory: String? = nil, languageSearchList: LanguageSearchList, body: (borrowing FileSystemRepresentation, borrowing BundleQueryTable.DirectoryEntry, borrowing BundleQueryTable.FileEntry) throws -> T?) rethrows -> T? {
        let (result, additionalResourceBundles) = try mutableState.withLock { state -> (T?, [URL : BundleInner]) in
            let result = try state.queryTable.withEntryByName(name: name, type: type, subdirectory: subdirectory, languageSearchList: languageSearchList, body: body)
            
            if let result {
                return (result, [:])
            } else {
                return (nil, state.additionalResourceBundles)
            }
        }
        
        if let result {
            return result
        }
        
        // On-demand resource lookup - outside of the lock.
        // Each bundle can have a list of other bundles that it will do resource lookup in. That means this function is invoked recursively. It should really only be the case that there is one level of recursion, but we do nothing to enforce that.
        // Continue the search if we have no results (we would have returned by this point).
        if !additionalResourceBundles.isEmpty {
            // If we haven't found a value in the main bundle, or if we're looking for an array of values, then look up resources in all additional resource bundles and join them with our result
            for (_, bundle) in additionalResourceBundles {
                if let result = try bundle._withEntry(name: name, type: type, subdirectory: subdirectory, languageSearchList: languageSearchList, body: body) {
                    return result
                }
            }
        }
        
        return nil
    }

    /// Bundle-private usage for borrowing an entry from the query table. Use this to find resources, because it does proper logging of finding results or not.
    func withEntry<T: Sendable>(name: String, type: String?, subdirectory: String? = nil, languageSearchList: LanguageSearchList, body: (borrowing FileSystemRepresentation, borrowing BundleQueryTable.DirectoryEntry, borrowing BundleQueryTable.FileEntry) throws -> T?) rethrows -> T? {
        
        let result = try _withEntry(name: name, type: type, subdirectory: subdirectory, languageSearchList: languageSearchList) { basePath, directory, entry in
            // Found a result
#if canImport(os)
            if bundleResourceLog.isEnabled(type: .debug) {
                let resultURL = entry.absoluteURL(at: basePath, relativeDirectory: directory.path)
                Self.resourceLookupDebug(bundlePath: url, name: name, type: type, subdirectory: subdirectory, languageSearchList: languageSearchList, result: resultURL)
            }
#endif
            return try body(basePath, directory, entry)
        }
        
        if result == nil {
            // Did not find a result
            Self.resourceLookupDebug(bundlePath: url, name: name, type: type, subdirectory: subdirectory, languageSearchList: languageSearchList, result: Array<String>())
        }
        
        return result
    }

    // MARK: - URL and Path Lookup Entry Points
    
    func url(forResource name: String, withExtension type: String?, subdirectory: String?, languageSearchList: LanguageSearchList) -> URL? {
        let result = _withEntry(name: name, type: type, subdirectory: subdirectory, languageSearchList: languageSearchList) { basePath, directory, entry in
            entry.absoluteURL(at: basePath, relativeDirectory: directory.path)
        }.flatMap { $0 }
        
        // Flat map the result, because we don't care which failure it was. One is a failure to create an absolute URL, the other is a failed search (no matching name).
        
        Self.resourceLookupDebug(bundlePath: url, name: name, type: type, subdirectory: subdirectory, languageSearchList: languageSearchList, result: result)
        
        return result
    }

    /// Path-based lookup, which can be more efficient than creating URLs in some cases.
    func path(forResource name: String, withExtension type: String?, subdirectory: String?, languageSearchList: LanguageSearchList) -> String? {
        let result = _withEntry(name: name, type: type, subdirectory: subdirectory, languageSearchList: languageSearchList) { basePath, directory, entry in
            entry.path(at: basePath, relativeDirectory: directory.path)
        }
                
        Self.resourceLookupDebug(bundlePath: url, name: name, type: type, subdirectory: subdirectory, languageSearchList: languageSearchList, result: result)
        
        return result
    }

    func urls(forResourcesOfType resourceType: String?, subdirectory: String?, languageSearchList: LanguageSearchList) -> [URL] {
        // Compatibility note: This API returns relative URLs. Each URL is relative to the directory that has the file in it.
        // An empty type is the same as no type, and lists every resource
        let resourceType = resourceType?.isEmpty == true ? nil : resourceType
        let typeFSRep = resourceType.flatMap { FileSystemRepresentation(copying: $0) }
        let subdirectoryFSRep = subdirectory.flatMap { FileSystemRepresentation(copying: $0) }
        if (resourceType != nil && typeFSRep == nil) || (subdirectory != nil && subdirectoryFSRep == nil) {
#if canImport(os)
            Logger(bundleResourceLog).error("Resource lookup for resources of type \(resourceType ?? "<none>", privacy: .private) \(subdirectory ?? "<none>", privacy: .private) failed - could not convert to file system representation")
#endif
            return []
        }

        var (result, additionalResourceBundles) = mutableState.withLock { state in
            let result = state.queryTable.entriesByType(typeFSRep, subdirectory: subdirectoryFSRep, languageSearchList: languageSearchList) { base, directory, entry, stop in
                entry.parentRelativeURL(at: base, relativeDirectory: directory.path)
            }
            
            return (result, state.additionalResourceBundles)
        }

        // On-demand resource lookup
        // Each bundle can have a list of other bundles that it will do resource lookup in. That means this function is invoked recursively. It should really only be the case that there is one level of recursion, but we do nothing to enforce that.
        // Continue the search if we have no results, or if we are looking for multiple results.
        if !additionalResourceBundles.isEmpty {
            // If we haven't found a value in the main bundle, or if we're looking for an array of values, then look up resources in all additional resource bundles and join them with our result
            for (_, bundle) in additionalResourceBundles {
                let others = bundle.urls(forResourcesOfType: resourceType, subdirectory: subdirectory, languageSearchList: languageSearchList)
                result.append(contentsOf: others)
            }
        }

        Self.resourceLookupDebug(bundlePath: url, name: nil, type: resourceType, subdirectory: subdirectory, languageSearchList: languageSearchList, result: result)
        
        return result
    }
    
    /// Path-based lookup, which can be more efficient than creating URLs in some cases.
    func paths(forResourcesOfType resourceType: String?, subdirectory: String?, languageSearchList: LanguageSearchList) -> [String] {
        // An empty type is the same as no type, and lists every resource
        let resourceType = resourceType?.isEmpty == true ? nil : resourceType
        let typeFSRep = resourceType.flatMap { FileSystemRepresentation(copying: $0) }
        let subdirectoryFSRep = subdirectory.flatMap { FileSystemRepresentation(copying: $0) }
        if (resourceType != nil && typeFSRep == nil) || (subdirectory != nil && subdirectoryFSRep == nil) {
#if canImport(os)
            Logger(bundleResourceLog).error("Resource lookup for resources of type \(resourceType ?? "<none>", privacy: .private) \(subdirectory ?? "<none>", privacy: .private) failed - could not convert to file system representation")
#endif
            return []
        }

        var (result, additionalResourceBundles) = mutableState.withLock { state -> ([String], [URL : BundleInner]) in
            let result = state.queryTable.entriesByType(typeFSRep, subdirectory: subdirectoryFSRep, languageSearchList: languageSearchList) { base, directory, entry, stop in
                entry.path(at: base, relativeDirectory: directory.path)
            }
            
            return (result, state.additionalResourceBundles)
        }
        
        // On-demand resource lookup - search outside the lock.
        if !additionalResourceBundles.isEmpty {
            // If we haven't found a value in the main bundle, or if we're looking for an array of values, then look up resources in all additional resource bundles and join them with our result
            for (_, bundle) in additionalResourceBundles {
                let others = bundle.paths(forResourcesOfType: resourceType, subdirectory: subdirectory, languageSearchList: languageSearchList)
                result.append(contentsOf: others)
            }
        }

        Self.resourceLookupDebug(bundlePath: url, name: nil, type: resourceType, subdirectory: subdirectory, languageSearchList: languageSearchList, result: result)
        
        return result
    }

    /// Bundle-less resource lookup at a particular location, returning more than one result.
    static func urls(forResourcesOfType resourceType: String?, subdirectory: String?, at url: URL) -> [URL]? {
        guard url.couldBeBundle else {
#if canImport(os)
            Logger(bundleResourceLog).debug("Static resource lookup for resources of type \(resourceType ?? "<none>", privacy: .private) \(subdirectory ?? "<none>", privacy: .private) failed - not a bundle")
#endif
            return nil
        }

        // An empty type is the same as no type, and lists every resource
        let resourceType = resourceType?.isEmpty == true ? nil : resourceType
        let typeFSRep = resourceType.flatMap { FileSystemRepresentation(copying: $0) }
        let subdirectoryFSRep = subdirectory.flatMap { FileSystemRepresentation(copying: $0) }
        if (resourceType != nil && typeFSRep == nil) || (subdirectory != nil && subdirectoryFSRep == nil) {
#if canImport(os)
            Logger(bundleResourceLog).error("Resource lookup for resources of type \(resourceType ?? "<none>", privacy: .private) \(subdirectory ?? "<none>", privacy: .private) failed - could not convert to file system representation")
#endif
            return []
        }
        
        guard var queryTable = BundleQueryTable(url: url, forceCompatibleApp: false, isMain: false, filteredKeyPaths: InfoDictionary.keysForLocalizedResourceLookup) else {
            return nil
        }
        
        let urls = queryTable.entriesByType(typeFSRep, subdirectory: subdirectoryFSRep, languageSearchList: .inDirectory) { base, directory, entry, stop in
            // Convert file paths to URLs. This always returns URLs relative to the directory that has the file in it.
            entry.parentRelativeURL(at: base, relativeDirectory: directory.path)
        }
                
        Self.resourceLookupDebug(bundlePath: url, name: nil, type: resourceType, subdirectory: subdirectory, languageSearchList: .inDirectory, result: urls)

        return urls
    }
    
    /// Bundle-less resource lookup at a particular location, returning a single result.
    static func url(forResource name: String, withExtension type: String?, subdirectory: String? = nil, at url: URL) -> URL? {
        guard url.couldBeBundle else {
#if canImport(os)
            Logger(bundleResourceLog).debug("Static resource lookup for resource \(name, privacy: .private) \(type ?? "<none>", privacy: .private) \(subdirectory ?? "<none>", privacy: .private) failed - not a bundle")
#endif
            return nil
        }

        guard var queryTable = BundleQueryTable(url: url, forceCompatibleApp: false, isMain: false, filteredKeyPaths: InfoDictionary.keysForLocalizedResourceLookup) else {
            return nil
        }

        let result = queryTable.withEntryByName(name: name, type: type, subdirectory: subdirectory, languageSearchList: .inDirectory) { base, directory, entry in
            entry.absoluteURL(at: base, relativeDirectory: directory.path)
        }?.flatMap { $0 }
                        
        Self.resourceLookupDebug(bundlePath: url, name: name, type: type, subdirectory: subdirectory, languageSearchList: .inDirectory, result: result)

        return result
    }
    
    static func urls(at url: URL, predicate: @escaping (String, inout Bool) -> Bool) -> [URL] {
        guard url.couldBeBundle else {
            return []
        }
        
        let innerPredicate: ((borrowing BundleQueryTable.DirectoryEntry, borrowing BundleQueryTable.FileEntry, inout Bool) -> Bool) = { directory, file, stop in
            if let string = try? String(copying: UTF8Span(validating: file.fileName)) {
                return predicate(string, &stop)
            } else {
                return false
            }
        }

        guard var queryTable = BundleQueryTable(url: url, forceCompatibleApp: false, isMain: false, filteredKeyPaths: InfoDictionary.keysForLocalizedResourceLookup) else {
            return []
        }
        
        let urls = queryTable.entriesByPredicate(innerPredicate, languageSearchList: .inDirectory) { base, directory, entry, stop in
            // Predicate searches create absolute URLs
            entry.absoluteURL(at: base, relativeDirectory: directory.path)
        }

        Self.resourceLookupDebug(bundlePath: url, search: "predicate", languageSearchList: .inBundle, result: urls)
        
        return urls
    }
         
    func urls(predicate: @escaping (String, inout Bool) -> Bool) -> [URL] {
        // The predicate comes from the caller, and it can call back into this bundle (for example, to ask for its localizations), which takes the lock again. So only list the files under the lock, and call the predicate after it is released.
        let candidates: [(name: String, url: URL)] = mutableState.withLock { state in
            state.queryTable.entriesByPredicate({ _, file, _ in file.fileNameString != nil }, languageSearchList: .inBundle) { base, directory, entry, stop -> (name: String, url: URL)? in
                // Predicate searches create absolute URLs
                guard let name = entry.fileNameString, let url = entry.absoluteURL(at: base, relativeDirectory: directory.path) else {
                    return nil
                }
                return (name, url)
            }
        }
        
        var filteredResult: [URL] = []
        for candidate in candidates {
            var stop = false
            if predicate(candidate.name, &stop) {
                filteredResult.append(candidate.url)
                if stop {
                    break
                }
            }
        }
        
        Self.resourceLookupDebug(bundlePath: url, search: "predicate" , languageSearchList: .inBundle, result: filteredResult)

        return filteredResult
    }

    // MARK: - ODR
    
    func addAdditionalResourceBundle(_ bundle: BundleInner, at url: URL) {
        mutableState.withLock { state in
            state.additionalResourceBundles[url] = bundle
            // The localized info dictionary is built from the string tables, which can now come from the new bundle
            state.localizedInfoDictionary = nil
        }
        
        stringsState.withLock { state in
            // Clear everything
            state = StringsState()
        }
    }
    
    func removeAdditionalResourceBundle(at url: URL) -> Bool {
        let result = mutableState.withLock { state in
            if let _ = state.additionalResourceBundles[url] {
                state.additionalResourceBundles.removeValue(forKey: url)
                // The localized info dictionary is built from the string tables, which may have come from the removed bundle
                state.localizedInfoDictionary = nil
                return true
            } else {
                return false
            }
        }
        
        stringsState.withLock { state in
            // Clear everything
            state = StringsState()
        }
        
        return result
    }
    
    // MARK: - Debug Helpers

    private static func resourceLookupDebug<C : Collection>(bundlePath: URL, search searchByInfo: String, languageSearchList: LanguageSearchList, result: C?) where C.Element == String {
#if canImport(os)
        if bundleResourceLog.isEnabled(type: .debug) {
            let pathInfo = bundlePath.fileSystemPath()
            
            let localizationInfo = " - localization: " + languageSearchList.debugDescription
            let resultInfo = if let result {
                if result.isEmpty {
                    "None"
                } else {
                    result.map { path in
                        if path.contains(" ") {
                            return "\"" + path + "\""
                        } else {
                            return path
                        }
                    }.joined(separator: ", ")
                }
            } else {
                "None"
            }
            
            Logger(bundleResourceLog).debug("Resource lookup at \(pathInfo, privacy: .private)\n\tRequest       : \(searchByInfo)\(localizationInfo)\n\tResult        : \(resultInfo)")
        }
#endif
    }

    private static func resourceLookupDebug<C : Collection>(bundlePath: URL, search searchByInfo: String, languageSearchList: LanguageSearchList, result: C?) where C.Element == URL {
#if FOUNDATION_FRAMEWORK
#if canImport(os)
        if bundleResourceLog.isEnabled(type: .debug) {
            self.resourceLookupDebug(bundlePath: bundlePath, search: searchByInfo, languageSearchList: languageSearchList, result: result?.map { $0.fileSystemPath() })
        }
#endif
#endif
    }
        
    private static func resourceLookupDebug(bundlePath: URL, name: String?, type: String?, subdirectory: String?, languageSearchList: LanguageSearchList, result: URL?) {
#if canImport(os)
        if bundleResourceLog.isEnabled(type: .debug) {
            resourceLookupDebug(bundlePath: bundlePath, name: name, type: type, subdirectory: subdirectory, languageSearchList: languageSearchList, result: result?.fileSystemPath())
        }
#endif
    }

    private static func resourceLookupDebug(bundlePath: URL, name: String?, type: String?, subdirectory: String?, languageSearchList: LanguageSearchList, result: String?) {
#if canImport(os)
        if bundleResourceLog.isEnabled(type: .debug) {
            let collection = result.map { [$0] }
            let searchDescription = "name: \(name ?? "nil") type: \(type ?? "nil") subdirectory: \(subdirectory ?? "nil")"
            resourceLookupDebug(bundlePath: bundlePath, search: searchDescription, languageSearchList: languageSearchList, result: collection)
        }
#endif
    }

    private static func resourceLookupDebug(bundlePath: URL, name: String?, type: String?, subdirectory: String?, languageSearchList: LanguageSearchList, result: [URL]) {
#if canImport(os)
        if bundleResourceLog.isEnabled(type: .debug) {
            resourceLookupDebug(bundlePath: bundlePath, name: name, type: type, subdirectory: subdirectory, languageSearchList: languageSearchList, result: result.map { $0.fileSystemPath() })
        }
#endif
    }
        
    private static func resourceLookupDebug(bundlePath: URL, name: String?, type: String?, subdirectory: String?, languageSearchList: LanguageSearchList, result: [String]) {
#if canImport(os)
        if bundleResourceLog.isEnabled(type: .debug) {
            let searchDescription = "name: \(name ?? "nil") type: \(type ?? "nil") subdirectory: \(subdirectory ?? "nil")"
            resourceLookupDebug(bundlePath: bundlePath, search: searchDescription, languageSearchList: languageSearchList, result: result)
        }
#endif
    }

    // MARK: - Info Dictionary
    
    var localizedInfoDictionary: LocalizedInfoDictionary? {
#if targetEnvironment(exclaveKit)
        // ExclaveKit has no localization, so there is no localized info dictionary
        return nil
#else
        let result = mutableState.withLock { state in
            state.localizedInfoDictionary
        }
        
        if let result {
            // Loaded, possibly with no localized info dictionary
            return result
        }
        
        // Read new values outside of the lock
        // localizations == nil: use the default localizations
        let localizedInfoDictionary = _localizedInfoDictionary(additionalKeyPaths: nil, localizations: nil, mapped: true)
                
        // And set inside the lock
        return mutableState.withLock { state in
            if let existing = state.localizedInfoDictionary {
                // Someone beat us to it
                return existing
            }
            
            state.localizedInfoDictionary = localizedInfoDictionary
            return localizedInfoDictionary
        }
#endif
    }
    
    func object(forInfoDictionaryKey key: String) -> Any? {
        // Try localized info dictionary first, which we access through the above getter to make sure we read it the first time.
        if let localizedValue = localizedInfoDictionary?.contents[key] {
            return localizedValue
        }
        
        // Look in the InfoDictionary contents, inside the lock
        return mutableState.withLock { state in
            if let result = state.queryTable.infoDictionary.contents[key] {
                return result
            } else {
                return nil
            }
        }
    }
    
    func _localizedInfoDictionary(additionalKeyPaths: Set<InfoPlistKeyPath>?, localizations: [String]?, mapped: Bool) -> LocalizedInfoDictionary? {
        stringsState.withLock { state in
            let (result, unresolved, localization) = state.stringTable(from: self, tryMappingEvenIfNotCached: mapped, localizationNames: localizations, useCache: false, tableName: "InfoPlist", keys: nil /* all */)
            // A `.strings` file with no entries gives an empty dictionary. With no file, an empty file, or no entries from a loctable, there is none.
            guard let result, !result.isEmpty || state.isReadFromStringsFile(tableName: "InfoPlist", localizationNames: localizations) else {
                return nil
            }

            // Only a loctable is filtered. The whole contents of a .strings file are returned, as before.
            // TODO: Consider filtering the contents of a .strings file as well. Clients that ask for a subset of the keys would then get only those keys, which changes what they get today.
            let keeping = state.isReadFromLoctable(tableName: "InfoPlist", localizationNames: localizations) ? additionalKeyPaths : nil

#if hasFeature(Embedded)
            // Embedded Swift cannot convert the dictionary of strings to a dictionary of `any Sendable` implicitly
            var localizedContents = [String : any Sendable]()
            for (key, value) in result {
                localizedContents[key] = value
            }
#else
            let localizedContents: [String : any Sendable] = result
#endif

            return LocalizedInfoDictionary(localizedContents: localizedContents, other: unresolved, localization: localization, forceCompatibleApp: forceCompatibleApp, forceMarkdownParsing: forceMarkdownParsing, bundleLocalizations: localizations, keeping: keeping)
        }
    }
    
    // This fetches from the InfoDictionary because it can change when the main bundle is replaced via the rarely-used setMainBundle SPI.
    var bundleIdentifier: String? {
        mutableState.withLock { $0.queryTable.infoDictionary.bundleIdentifier }
    }

    /// `CFBundleShortVersionString`, read without localizing the Info.plist.
    var shortVersion: String? {
        mutableState.withLock { $0.queryTable.infoDictionary.shortVersion }
    }

#if FOUNDATION_FRAMEWORK
    // TODO: Completely not thread safe :(
    var mutableInfoDictionaryContents: NSMutableDictionary? {
        mutableState.withLock { $0.queryTable.infoDictionary.contents }
    }
#endif
    
#if !hasFeature(Embedded)
    // Embedded Swift cannot convert the `any Sendable` values to `Any`
    var localizedInfoDictionaryContents: [String: Any]? {
        localizedInfoDictionary?.contents
    }
#endif

#if !FOUNDATION_FRAMEWORK
    /// A copy of the entries of the Info.plist. It is empty if the bundle has no Info.plist.
    var infoDictionaryContents: [String: any Sendable] {
        mutableState.withLock { $0.queryTable.infoDictionary.contents.info }
    }
#endif

#if FOUNDATION_FRAMEWORK
    /// The same object on every call, for as long as this bundle keeps its localized info dictionary.
    var bridgedLocalizedInfoDictionary: NSDictionary? {
        localizedInfoDictionary?.bridgedContents
    }
#endif
    
    var infoDictionaryURL: URL? {
        mutableState.withLock { $0.queryTable.infoDictionary.relativeURL }
    }
    
#if FOUNDATION_FRAMEWORK
    var plugIns: InfoDictionary.PlugIns? {
        mutableState.withLock { $0.queryTable.infoDictionary.plugIns }
    }
#endif
    
#if !hasFeature(Embedded)
    func filteredInfoPropertyList(withKeyPaths keyPaths: Set<InfoPlistKeyPath>, mapped: Bool) -> [String: Any] {
        // _CFBundleCreateFilteredInfoPlistWithURL & _CFBundleCreateFilteredInfoPlistWithData
        guard let url = infoDictionaryURL else {
            return [:]
        }

        guard let data = try? Data(contentsOf: url, options: mapped ? [.alwaysMapped] : [], reportProgress: false) else {
            return [:]
        }

        if let info = InfoDictionary(data: data, filteredKeyPaths: keyPaths, forceCompatibleApp: forceCompatibleApp) {
            return info.contents.info
        } else {
            return [:]
        }
    }
#endif

    func filteredLocalizedInfoPropertyList(withKeyPaths keyPaths: Set<InfoPlistKeyPath>, localizationName: String, mapped: Bool) -> [String: any Sendable] {
        _localizedInfoDictionary(additionalKeyPaths: keyPaths, localizations: [localizationName], mapped: mapped)?.contents ?? [:]
    }

    // MARK: - Localized Strings
    
    // NOTE: Compare bundle language-matching behavior with array-taking version.
    func localizedString(forKey key: String?, defaultValue: String?, tableName: String? = nil, localization: String?) -> String {
        let localizationsToUse: [String]? = localization.map { [$0] }
        
        return localizedString(key: key, defaultValue: defaultValue, tableName: tableName, localizations: localizationsToUse, preventMarkdownParsing: false).0
    }

    // NOTE: This array-taking localizations version *performs bundle language matching*, whereas the single-localization version *does not perform bundle language matching*.
    func localizedString(forKey key: String?, defaultValue: String?, tableName: String? = nil, localizations: [String]?) -> String {
        let localizationsToUse = BundleLocale.localizationsForPreferences(bundleLocalizations, preferredLocalizations: localizations)
        
        return localizedString(key: key, defaultValue: defaultValue, tableName: tableName, localizations: localizationsToUse, preventMarkdownParsing: false).0
    }
    
#if FOUNDATION_FRAMEWORK && !targetEnvironment(exclaveKit)
    // ExclaveKit has no attributed strings
    func localizedAttributedString(forKey key: String?, defaultValue: String?, tableName: String? = nil, localization: String? = nil) -> NSAttributedString {
        guard let key else {
            if let defaultValue {
                // If key is nil and value is non-nil, returns value, inflected. Or a fallback empty string.
                return _NSStringCreateByParsingMarkdownAndInflecting(defaultValue, bundleLocalizations, nil, nil) ?? NSAttributedString()
            } else {
                // If key is nil and value is nil, returns an empty string
                return NSAttributedString()
            }
        }
        
        let tableNameInCache = Self.effectiveLocalizedTableName(for: tableName)

        // Check our cache of attributed strings first. We only cache strings are not loaded as localization-specific.
        if localization == nil {
            let result = mutableState.withLock { state -> NSAttributedString? in
                if let table = state.attributedStringTable[tableNameInCache] {
                    if let result = table[key] {
                        return result
                    }
                }
                
                return nil
            }

            if let result {
                return result
            }
        }
        
        // TODO: Do we need to match bundle localizations here? I think so. Existing code does not appear to do so.
        let localizations = localization.map { [$0] }
        
        let (string, lproj) = localizedString(key: key, defaultValue: defaultValue, tableName: tableName, localizations: localizations, preventMarkdownParsing: false)
                
        // The locale used for processing markdown attributes. It is used for the `formatNumber` attribute
        let inflectionLocale: Locale? = if localization == nil { .current } else { nil }
        
        var attributedString = string.__baseAttributedString
        
        if let baseAttributedString = attributedString {
            let mutableCopy = baseAttributedString.mutableCopy() as! NSMutableAttributedString
            mutableCopy._inflect(with: inflectionLocale, replacements: [], concepts: [], preflight: true)
            attributedString = mutableCopy as NSAttributedString
        } else {
            // If `localization` is not set, then this is being called from `Bundle.localizedAttributedString(forKey:value: table:)`, which implies the current language and locale.
            // Otherwise, we are loading a string for a different language, and can't guarantee that it doesn't need a different locale. It's better to leave parts unformatted and have the client call inflection later, as opposed to possibly formatting with the wrong locale
            // TODO: This is simply a roundabout way to get the value from `.localizedformat(formatConfiguration: ...)` here again. We can do so more directly than using a subclass of NSString.
            let formattingOptions: [AnyHashable : Any]? = if let nsString = string as? __NSLocalizedString {
                nsString.formatConfiguration()
            } else {
                nil
            }
            
            attributedString = _NSStringCreateByParsingMarkdownAndOptionallyInflecting(string, bundleLocalizations, lproj, formattingOptions, true, inflectionLocale)
        }
        
        let resolvedAttributedString = if let attributedString {
            // Compatibility note: previous implementation returned the mutable string the first time, immutable copy in subsequent calls.
            (attributedString.copy() as! NSAttributedString)
        } else {
            // If markdown parsing failed, fallback to the non-parsed version of the string
            if let defaultValue, !defaultValue.isEmpty {
                NSAttributedString(string: defaultValue)
            } else {
                NSAttributedString(string: key)
            }
        }
        
        // Add the result to the cache if we can
        // The name check also be true if we fell back to just "Localizable" as that also does not have the suffix "nocache"
        if localization == nil && !tableNameInCache.hasSuffix(".nocache") {
            mutableState.withLock { state in
                // TODO: Resolve concurrency warning by convincing the compiler that our table does not contain a non-Sendable type
                // Mutate the existing table, if it exists
                state.attributedStringTable[tableNameInCache, default: [:]][key] = resolvedAttributedString
            }
        }
        
        return resolvedAttributedString
    }
#endif
    
    func localizedStrings(forKeys keys: Set<String>, forAllLocalizationsOfTable tableName: String?) -> [String : [String : String]] {
        // _CFBundleCopyFilteredLocalizedStringsForAllLocalizations
#if targetEnvironment(exclaveKit)
        // ExclaveKit has no localization
        return [:]
#else
        // Make sure to check the mixed localizations key early -- if the main bundle has not yet been cached, then we need to create the cache of the Info.plist before we start asking for resources.
        let _ = Bundle.main
        
        let tableName = Self.effectiveLocalizedTableName(for: tableName)
        
        var result: [String : [String : String]] = [:]
        
        for localization in bundleLocalizations {
            let (tableResult, _) = stringTable(tableName: tableName, requestedKeys: keys, localizationNames: [localization], preventMarkdownParsing: false)
            if let tableResult {
                var relevantKeys: [String : String] = [:]
                for key in keys {
                    if let value = tableResult[key] {
                        relevantKeys[key] = value
                    }
                }
                
                if !relevantKeys.isEmpty {
                    result[localization] = relevantKeys
                }
            }
        }
        
        return result
#endif
    }
    
    func localizedStrings(forTable tableName: String?, localization: String?) -> [String : String] {
        // CFBundleCopyLocalizedStringTableForLocalization
#if targetEnvironment(exclaveKit)
        // ExclaveKit has no localization
        return [:]
#else
        // Make sure to check the mixed localizations key early -- if the main bundle has not yet been cached, then we need to create the cache of the Info.plist before we start asking for resources.
        let _ = Bundle.main
        
        let tableName = Self.effectiveLocalizedTableName(for: tableName)
        
        let localizations = localization.map { [$0] }
        let (tableResult, _) = stringTable(tableName: tableName, requestedKeys: nil, localizationNames: localizations, preventMarkdownParsing: false)
        
        if let tableResult {
            return tableResult
        } else {
            return [:]
        }
#endif
    }
    
    struct LocalizedStringSearchResult {
        var key: String
        var table: String
    }
    
    func searchForLocalizedString(_ localizedString: String) -> LocalizedStringSearchResult? {
#if targetEnvironment(exclaveKit)
        // ExclaveKit has no localization
        return nil
#else
        // This is an expensive search, but it can be useful in certain circumstances.
        // The table holds a map of strings file names (e.g. Localizable) to dictionaries
        // That dictionary maps localizable string keys, (e.g. MY_KEY_NAME) to localized strings (e.g. My Key Name)
        // This search iterates through each strings file, and each key in each strings file, to find the specified localized string. It returns the found key (potentially nothing) and found table (potentially nothing) to the caller.
        let searchList = Self.languageSearchListWithRootDirectory(languageSearchList)
        return stringsState.withLock { state in
            let result = state.searchStringTable(searchList: searchList) { stringTableKey, localizedStringKey, localizedStringValue in
                if localizedStringValue == localizedString {
                    // We found it!
                    return LocalizedStringSearchResult(key: localizedStringKey, table: stringTableKey)
                } else {
                    return nil
                }
            }

            return result
        }
#endif
    }
    
    // MARK: - Localized Strings Helpers
    
    // _CFBundleCopyLocalizedStringForLocalizationTableURLAndMarkdownOption
    // Unlike `localizedString(key:defaultValue:tableName:localizations:)`, this helper does not perform localization matching with the bundle localizations.
    /// Returns the localized string, plus its localization (no "lproj" suffix).
    func localizedString(key: String?, defaultValue: String?, tableName: String? = nil, localizations: [String]? = nil, preventMarkdownParsing: Bool = false) -> (String, String?) {
        guard let key else {
            return (defaultValue ?? "", nil)
        }

#if targetEnvironment(exclaveKit)
        // ExclaveKit has no localization
        if let defaultValue, !defaultValue.isEmpty {
            return (defaultValue, nil)
        }
        return (key, nil)
#else
        // Make sure to check the mixed localizations key early -- if the main bundle has not yet been cached, then we need to create the cache of the Info.plist before we start asking for resources.
        let _ = Bundle.main
        
        let tableName = Self.effectiveLocalizedTableName(for: tableName)
        
        let (table, localization) = stringTable(tableName: tableName, requestedKeys: [key], localizationNames: localizations, preventMarkdownParsing: preventMarkdownParsing)
        let foundInTable = table?[key]
        
        var result: String
        
        if let foundInTable {
            result = foundInTable
        } else {
            var placeholderResult = if let defaultValue, !defaultValue.isEmpty {
                defaultValue
            } else {
                key
            }
            
            if BundleCache.showNonLocalizedStrings {
#if canImport(os)
                Logger(bundleStringsLog).error("\(key) not found in table \(tableName) of bundle \(self.path)")
#endif
                placeholderResult = placeholderResult.uppercased()
            }
            result = placeholderResult
        }
            
        if !result.isEmpty {
            if BundleCache.doubleLocalizedStrings {
                result = result.debugDoubled
            }
            
#if FOUNDATION_FRAMEWORK
            if BundleCache.accentuateLocalizedStrings {
                result = result.debugAccentuated
            }
#endif
            
            if BundleCache.forceRightToLeftLocalizedStrings {
                result = result.debugRightToLeft
            }
            
            if BundleCache.surroundLocalizedStrings {
                result = result.debugSurrounded
            }
            
#if FOUNDATION_FRAMEWORK
            if BundleCache.tallLocalizedStrings {
                result = result.debugTall
            }
#endif
        }

#if FOUNDATION_FRAMEWORK
        if !preventMarkdownParsing {
            // TODO: PERF: Although we have optimized this markdown check, it will never return a different result. See if we can do it earlier, perhaps when creating the string in the first place.
            if forceMarkdownParsing {
                let hasMd: Bool
                do {
                    // Access span inside a do block to limit its scope before we call out to __NSCFLocalizedAttributedString below.
                    let localizedString = result.utf8Span
                    if localizedString.count <= 2 {
                        hasMd = false
                    } else {
                        hasMd = localizedString.withUnsafeBytes { buffer in
                            buffer.withMemoryRebound(to: CChar.self) { s in
                                strnstr(s.baseAddress!, "^[", s.count) != nil
                            }
                        }
                    }
                }

                if hasMd {
                    // Needs markdown processing
                    // TODO: This is simply a roundabout way to get the value from `.localizedformat(formatConfiguration: ...)` here again. We can do so more directly than using a subclass of NSString.
                    // See also: `localizedAttributedString`. This path is similar, but only for the com.apple bundles with the prefix as special cased above.
                    let formattingOptions: [AnyHashable : Any]? = if let nsString = result as? __NSLocalizedString {
                        nsString.formatConfiguration()
                    } else {
                        nil
                    }
                    
                    result = __NSCFLocalizedAttributedString(attributedStringMarkdown: result, formatConfiguration: formattingOptions, bundleLocalizations: bundleLocalizations, localization: localization) as String
                }
            }
        }
        
#endif
        
#if canImport(os)
        if bundleStringsLog.isEnabled(type: .debug) {
            Logger(bundleStringsLog).debug(
                "Bundle: \(self.path, privacy: .private), key: \(key, privacy: .private), value: \(result, privacy: .private), table: \(tableName, privacy: .private), localizationNames: \(localizations != nil ? "[" + localizations!.joined(separator: ", ") + "]" : "[]", privacy: .private), result: \(result, privacy: .private)")
        }
#endif
        
        return (result, localization)
#endif
    }
    
    // _copyStringTable
    /// Returns the table plus the localization name (does not include "lproj" suffix).
    private func stringTable(tableName: String, requestedKeys: Set<String>?, localizationNames: [String]?, preventMarkdownParsing: Bool) -> (table: [String: String]?, localization: String?) {
        // Grab all the sources that we might use to load this string (.strings URL, .stringsdict URL, and/or .loctable)
        stringsState.withLock { state in
            // Check the cache first. If it's not there, populate the cache and check again.
            // Results for a specific localization are only cached when the bundle asked for the extended cache; otherwise we cache only the localization normal lookup rules resolve to.
            let useCache = !tableName.hasSuffix(".nocache") && (localizationNames == nil || cacheAllLocalizedStrings)

            let (table, _, localization) = state.stringTable(from: self, tryMappingEvenIfNotCached: true, localizationNames: localizationNames, useCache: useCache, tableName: tableName, keys: requestedKeys)
            // The root directory name is only a cache key. A table in the resources root is not in an lproj, so callers get no localization for it.
            return (table, localization == Self.rootDirectoryLocalizationName ? nil : localization)
        }
    }

    /// Reports what the localized string cache holds for one key, without loading anything. Used only by tests.
    ///
    /// `known` is false when the cache cannot answer for this key. When `known` is true, a nil `value` means the key is known to be absent.
    func testCacheContents(forKey key: String, tableName: String?, localization: String?) -> (known: Bool, value: String?) {
        let tableName = Self.effectiveLocalizedTableName(for: tableName)
        // A specific localization is probed on its own, with no fallbacks appended, so the answer describes what the cache knows about that localization rather than what a lookup for it would resolve to.
        let searchList = if let localization {
            [localization]
        } else {
            Self.languageSearchListWithRootDirectory(languageSearchList)
        }

        return stringsState.withLock { $0.testCacheContents(tableName: tableName, searchList: searchList, key: key) }
    }

    static func effectiveLocalizedTableName(for tableName: String?) -> String {
        return if let tableName {
            if !tableName.isEmpty {
                tableName
            } else {
                "Localizable"
            }
        } else {
            "Localizable"
        }
    }

#if FOUNDATION_FRAMEWORK
    // MARK: - Plug In
    
    var isPlugIn: Bool {
        mutableState.withLock { $0.isPlugIn }
    }
    
    // CFPlugInFindFactoriesForPlugInTypeInPlugIn
    // This function restricts the result to factories from the given plug-in that can create the given type.
    func findFactoriesForPlugInType(_ typeID: PlugInTypeID) -> [PlugInFactoryID]? {
        mutableState.withLock { state in
            var result : [PlugInFactoryID] = []
            for (onePlugInTypeID, factoryIDList) in state.plugInTypes {
                if onePlugInTypeID == typeID {
                    // This is the type they are looking for
                    result.append(contentsOf: factoryIDList)
                }
            }
            
            if result.isEmpty {
                return nil
            } else {
                return result
            }
        }
    }
    
    // CFPlugInRegisterFactoryFunctionByName
    func registerFactoryFunction(factoryID: PlugInFactoryID, name: String) {
        mutableState.withLock { state in
            state.plugInFactoryFunctions[factoryID] = name
            if let factory = state.factories[factoryID] {
                var new = factory
                new.functionName = name
                new.functionNameMAC = PlugInFactory.mac(for: name)
                new.function = nil // This probably should have already been nil, but we traditionally just slam it to nil anyway
                state.factories[factoryID] = new
            } else {
                // A factory that the Info.plist does not list, for example one added by a dynamic registration function
                state.factories[factoryID] = PlugInFactory(functionName: name)
            }
        }
    }
    
    func registerFactoryFunction(factoryID: PlugInFactoryID, function: CFPlugInFactoryFunction) {
        mutableState.withLock { state in
            state.factories[factoryID, default: PlugInFactory(functionName: nil)].function = function
        }
    }
    
    // CFPlugInRegisterPlugInType
    func registerPlugInType(factoryID: PlugInFactoryID, typeID: PlugInTypeID) {
        mutableState.withLock { state in
            state.plugInTypes[typeID, default: []].append(factoryID)
        }
    }
    
    // CFPlugInUnregisterPlugInType
    func unregisterPlugInType(factoryID: PlugInFactoryID, typeID: PlugInTypeID) {
        mutableState.withLock { state in
            state.plugInTypes[typeID]?.removeAll { $0 == factoryID }
        }
    }
    
    func unregisterFactory(factoryID: PlugInFactoryID) {
        mutableState.withLock { state in
            state.factories[factoryID]?.enabled = false
        }
    }
    
    internal func incrementUnloadPrevention() {
        mutableState.withLock { state in
            state.unloadPreventionCount += 1
        }
    }
    
    internal func decrementUnloadPrevention() {
        mutableState.withLock { state in
            state.unloadPreventionCount -= 1
        }
    }

    /// True while a factory function of this plug-in is running, so the plug-in must not be unloaded.
    internal var isUnloadPrevented: Bool {
        mutableState.withLock {
            $0.unloadPreventionCount > 0
        }
    }
    
    internal func addPlugInInstance() {
        mutableState.withLock { state in
            state.instanceCount += 1
        }
    }
    
    /// Returns `true` if the plug in should be scheduled for unloading.
    internal func removePlugInInstance() -> Bool {
        mutableState.withLock { state in
            state.instanceCount -= 1
            
            if state.instanceCount == 0 && state.loadOnDemand {
                // Unload
                return true
            } else {
                // Do not unload
                return false
            }
        }
    }
    
    enum AfterLoadAction {
        case none
        case unload
        case load
    }
    
    // CFPlugInSetLoadOnDemand
    internal var isLoadOnDemand: Bool {
        set {
            let after : AfterLoadAction = mutableState.withLock {
                $0.loadOnDemand = newValue
                
#if FOUNDATION_FRAMEWORK && os(macOS) && !targetEnvironment(exclaveKit)
                let isDoingDynamicRegistration = $0.isDoingDynamicRegistration
#else
                let isDoingDynamicRegistration = false
#endif
                
                if $0.loadOnDemand && !isDoingDynamicRegistration && $0.instanceCount == 0 {
                    return .unload
                } else if !$0.loadOnDemand {
                    return .load
                } else {
                    return .none
                }
            }
            
            // Perform some loading and unloading after setting this flag, but do it outside of the lock
            switch after {
            case .none:
                break
            case .load:
                // Legacy CF entry point - not global, not blocking.
                try? load(global: false, blocking: false, setUpClasses: false)
            case .unload:
                let _ = unload(currentlyUnloadingPlugins: false)
            }
        }
        get {
            mutableState.withLock { $0.loadOnDemand }
        }
    }
    
    internal func plugInInstanceCreator(allocator: CFAllocator?, factoryID: PlugInFactoryID, typeID: PlugInTypeID, loadAndTryAgain: Bool) -> (@Sendable () -> UnsafeMutableRawPointer?)? {
        nonisolated(unsafe) let allocator = allocator
        return mutableState.withLock { state -> (@Sendable () -> UnsafeMutableRawPointer?)? in
            guard state.canLookUpSymbols else {
                // If we cannot look up symbols yet, either because we are not loaded or because we have no handle for code that is already present, then we need to:
                // 1. exit the lock
                // 2. load the bundle
                // 3. enter the lock again, finish the creation work
                // We do this recursively, limiting the recursion to 1 by setting loadAndTryAgain to false
                if loadAndTryAgain {
                    let creator: @Sendable () -> UnsafeMutableRawPointer? = {
                        do {
                            // Legacy CF entry point - not global, not blocking.
                            try self.load(global: false, blocking: false, setUpClasses: false)
                            
                            guard let tryAgain = self.plugInInstanceCreator(allocator: allocator, factoryID: factoryID, typeID: typeID, loadAndTryAgain: false) else {
                                return nil
                            }
                            
                            return tryAgain()
                        } catch {
#if canImport(os)
                            Logger(plugInLog).error("Could not load bundle to find function pointer for \(factoryID.rawValue): \(String(describing: error))")
#endif
                            return nil
                        }
                    }
                    return creator
                } else {
#if canImport(os)
                    Logger(plugInLog).error("Could not load bundle to find function pointer for \(factoryID.rawValue)")
#endif
                    return nil
                }
            }
            
            guard let factory = state.factories[factoryID] else {
#if canImport(os)
                Logger(plugInLog).error("Cannot find factory \(factoryID.rawValue)")
#endif
                return nil
            }
                        
            guard state.plugInTypes[typeID]?.contains(factoryID) ?? false else {
#if canImport(os)
                Logger(plugInLog).error("Factory \(factoryID) does not support type \(typeID)")
#endif
                return nil
            }
            
            guard factory.enabled else {
#if canImport(os)
                Logger(plugInLog).error("Attempted to create instance, but factory \(factoryID) is not enabled")
#endif
                return nil
            }
            
            var function = factory.function
            if function == nil, let functionName = factory.functionName {
                // Set this up at this point
                if let rawPointer = state.dlfcnGetSymbol(byName: functionName, isFunction: true, globalSearch: false, expectedMAC: factory.functionNameMAC) {
                    // Set our function pointer, but also store it for later
                    function = unsafeBitCast(rawPointer, to: CFPlugInFactoryFunction.self)
                    
                    var new = factory
                    new.function = function
                    state.factories[factoryID] = new
                }
            }
            
            guard let function else {
#if canImport(os)
                Logger(plugInLog).error("Cannot find function pointer \(factory.functionName ?? "<no function name>") for factory \(factoryID)")
#endif
                return nil
            }
            
            // Not every factory comes from a plugin, but if it does, we must prevent unload of the plugin so that the function pointer remains valid
            state.unloadPreventionCount += 1
            
            // This is the call to the function, outside the lock
            let creator: @Sendable () -> UnsafeMutableRawPointer? = {
                let str = typeID.rawValue.uuidString
                let cfUUID = CFUUIDCreateFromString(nil, str as CFString)
                let result = function(allocator, cfUUID)
                self.decrementUnloadPrevention()
                return result
            }
            
            return creator
        }
    }
    
#endif // FOUNDATION_FRAMEWORK

    /// Returns `false` if the unload was not completed for some reason.
    internal func unload(currentlyUnloadingPlugins: Bool) -> Bool {
#if FOUNDATION_FRAMEWORK
        // First unload bundles scheduled for unloading (if that's not what we are already doing.)
        if !currentlyUnloadingPlugins {
            BundleCache.cache.unloadScheduledPlugIns()
        }
#endif
        
        let isLoaded = mutableState.withLock { $0.isLoaded }
        
        // If isLoaded is false, we're done. There is a possibility of isLoaded becoming true after the lock is released. We are ok with that race condition, which results in never unloading the bundle.
        if !isLoaded {
            return true
        }
        
#if FOUNDATION_FRAMEWORK
        // Remove from the scheduled unload set
        BundleCache.cache.unscheduleForUnloading(bundle: self)
        var unloadPrevented = false
#endif
        var principalClassBeforeUnload: AnyClass?
        let (handleToClose, previousState, unloadsCode): (Int?, State.ExecutableState, Bool) = mutableState.withLock { state in
#if FOUNDATION_FRAMEWORK
            // A factory function may have started running since the cache decided to unload this plug-in. Raising the count happens under this same lock, so checking here cannot miss it. Clearing the function pointers or closing the handle now would pull the code out from under the running function. Only the unload of scheduled plug-ins honors the count.
            if currentlyUnloadingPlugins && state.unloadPreventionCount > 0 {
                unloadPrevented = true
                return (nil, state.executableState, false)
            }

            // _CFPlugInWillUnload
            // Flush all the function pointers that may be cached by the factories
            state.factories = state.factories.mapValues { factory in
                var new = factory
                new.function = nil
                return new
            }
#endif
            
            guard state.isLoaded else {
                // nothing more to do
                return (nil, state.executableState, true)
            }
            
            switch state.executableState {
            case .opened(let handle):
                // This bundle loaded the code, so closing its reference unloads it
#if canImport(os)
                Logger(bundleResourceLog).debug("dlfcn unload bundle \(self.path, privacy: .private)")
#endif
                state.executableState = .notLoaded
                // The classes of the code go away with it. Do not keep a pointer to one of them: `principalClass` must not return a class that no longer exists, and the next load finds the principal class again. If `dlclose` fails below, the old value goes back.
                principalClassBeforeUnload = state.principalClass
                state.principalClass = nil
                return (handle, .opened(handle: handle), true)
            case .found(let handle):
                // The code was already present when this bundle found it. Close the extra reference; the code stays, so the bundle is not unloaded.
                state.executableState = .presentWithoutHandle
                return (handle, .found(handle: handle), false)
            case .presentWithoutHandle:
                // This bundle did not load the code, and has nothing to close
                return (nil, .presentWithoutHandle, false)
            case .notLoaded:
                return (nil, .notLoaded, true)
            }
        }
        
#if FOUNDATION_FRAMEWORK
        if unloadPrevented {
            // Stay scheduled, so the next call unloads it once the factory function is done
            BundleCache.cache.scheduleForUnloading(bundle: self)
            return false
        }
#endif
        
        guard let handleToClose else {
            // We're done
            return unloadsCode
        }
        
        // Unlock around calling `dlclose` because `atexit()` handlers could potentially call back into bundle
#if os(Windows)
        let result: Int32 = FreeLibrary(HMODULE(bitPattern: handleToClose)) ? 0 : -1
        let closeError = "error \(GetLastError())"
#elseif canImport(Darwin) || canImport(Glibc) || canImport(Musl) || canImport(Android) || targetEnvironment(exclaveKit)
        // `dlclose` takes a non-optional handle on some platforms
        let result: Int32 = UnsafeMutableRawPointer(bitPattern: handleToClose).map { dlclose($0) } ?? -1
        let closeError = result != 0 ? dlerrorString() : ""
#else
        // Nothing can be loaded on this platform, so there is nothing to close
        let result: Int32 = 0
        let closeError = ""
#endif
        
        if result != 0 {
#if canImport(os)
            Logger(bundleResourceLog).error("Internal error unloading bundle \(self.path, privacy: .private): \(closeError, privacy: .public)")
#endif
            
            mutableState.withLock { state in
                state.executableState = previousState
                if let principalClassBeforeUnload, state.principalClass == nil {
                    state.principalClass = principalClassBeforeUnload
                }
            }
            
            return false
        } else {
            return unloadsCode
        }
    }
    
    // MARK: - Caching
    
    func invalidateCache() {
        mutableState.withLock { state in
            // We don't clear everything, but we do clear most of it
            
            let principalClass = state.queryTable.infoDictionary.principalClassIfPresent
            
            state.executableURL = nil
            state.localizedInfoDictionary = nil
#if FOUNDATION_FRAMEWORK && !targetEnvironment(exclaveKit)
            state.attributedStringTable = [:]
#endif

            let version = state.queryTable.version
            
            state.queryTable = BundleQueryTable(url: url, forceCompatibleApp: forceCompatibleApp, isMain: isMain, filteredKeyPaths: nil)!
            
            state.queryTable.version = version
            
            if let principalClass {
                state.queryTable.infoDictionary.resetPrincipalClass(to: principalClass)
            }
        }
        
        stringsState.withLock { state in
            // Clear everything
            state = StringsState()
        }
    }

}
