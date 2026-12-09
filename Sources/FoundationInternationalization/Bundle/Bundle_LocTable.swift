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

#if canImport(os)
internal import os
#endif
internal import Synchronization
/// One entry of a dictionary in a binary property list, with the location of its key's bytes in the file.
///
/// A lookup of one key reads through the dictionary to find it. Reading each key from the file means reading its offset from the offset table and its type marker, for every key in the dictionary. With the location of each key's bytes, a lookup only compares bytes.
///
/// It costs 16 bytes for each key.
struct BPlistKeyEntry: BitwiseCopyable, Sendable {
    /// `keyLength` of a key that is not stored as an ASCII string.
    private static let notASCII = UInt32.max

    init(keyLocation: UInt32, keyLength: UInt32, value: ValidatedBPlistObjectIndex) {
        self.keyLocation = keyLocation
        self._keyLength = keyLength
        self.value = value
    }
    
    init(nonASCIIKeyLocation: UInt32, value: ValidatedBPlistObjectIndex) {
        self.keyLocation = nonASCIIKeyLocation
        self._keyLength = Self.notASCII
        self.value = value
    }
    
    /// For an ASCII key, the offset of its bytes in the file. For any other key, its object index.
    let keyLocation: UInt32
    
    /// For an ASCII key, the number of bytes.
    private let _keyLength: UInt32
    
    var keyLength: UInt32? {
        if _keyLength == Self.notASCII {
            nil
        } else {
            _keyLength
        }
    }

    var isASCII: Bool {
        _keyLength != Self.notASCII
    }
    
    let value: ValidatedBPlistObjectIndex
}

struct StringsFileData {
    let data: Data
    let isMapped: Bool

    /// The parsed header of `data`, when it is a binary property list and the reader asked for it. Parsing checks every entry of the offset table, so it is done once when the file is read, and every reader of the file shares the result.
    let bplistMetadata: BPlistMetadata?

    /// The entries of the top-level dictionary of `data`. Empty when the top-level object is not a dictionary, and nil when there is no `bplistMetadata`.
    ///
    /// A new table reader is made for every uncached lookup, so this is read once here and shared, not once per lookup.
    let topLevelEntries: [BPlistKeyEntry]?

    /// The language tables of a loctable that have been looked up more than once. Shared by every reader of the file, like `bplistMetadata`.
    let locTableLanguageTables = LocTableLanguageTables()

    init(data: Data, isMapped: Bool, parseBinaryPlist: Bool) {
        self.data = data
        self.isMapped = isMapped
        if parseBinaryPlist, let (metadata, entries) = Self.parsedBinaryPlist(of: data) {
            bplistMetadata = metadata
            topLevelEntries = entries
        } else {
            bplistMetadata = nil
            topLevelEntries = nil
        }
    }

    /// Nil for anything that is not a binary plist. A `.strings` file or a loctable can also be an old-style plist, which its reader handles on its own.
    private static func parsedBinaryPlist(of data: Data) -> (BPlistMetadata, [BPlistKeyEntry])? {
        // Compare as UInt64, because Int is only 32 bits on some platforms
        guard UInt64(data.count) <= UInt64(UInt32.max), let bplist = try? BinaryPropertyList(data.bytes) else {
            return nil
        }
        let top = bplist.topLevelPrimitive
        let entries = (top.type == .dict ? Self.keyEntries(ofDictionary: top) : nil) ?? []
        return (bplist.metadata, entries)
    }

    /// The entries of `dictionary`, in file order. Nil when it is not a dictionary.
    private static func keyEntries(ofDictionary dictionary: borrowing BPlistPrimitive) -> [BPlistKeyEntry]? {
        guard var iterator = try? dictionary.dictionaryIterator else { return nil }
        var entries = [BPlistKeyEntry]()
        entries.reserveCapacity(iterator.count)
        while let pair = try? iterator.next() {
            if let range = try? pair.key.asciiStringPayloadRange {
                entries.append(BPlistKeyEntry(keyLocation: UInt32(range.lowerBound), keyLength: UInt32(range.count), value: pair.value.objectIndex))
            } else {
                // An object index is always smaller than the file size, which `parsedBinaryPlist` checked.
                entries.append(BPlistKeyEntry(nonASCIIKeyLocation: UInt32(pair.key.objectIndex.val), value: pair.value.objectIndex))
            }
        }
        return entries
    }

    /// The entries of the dictionary at `objectIndex`, read from the file. Nil when that object is not a dictionary.
    func keyEntries(ofDictionaryAt objectIndex: ValidatedBPlistObjectIndex) -> [BPlistKeyEntry]? {
        withPrimitive(at: objectIndex) { primitive -> [BPlistKeyEntry]? in
            Self.keyEntries(ofDictionary: primitive)
        } ?? nil
    }

    /// Calls `body` with the object at `objectIndex`. Nil when there is no `bplistMetadata`.
    func withPrimitive<R: ~Copyable>(at objectIndex: ValidatedBPlistObjectIndex, _ body: (borrowing BPlistPrimitive) -> R) -> R? {
        guard let bplistMetadata else { return nil }
        return BPlistPrimitiveScope(metadata: bplistMetadata, objectIndex: objectIndex).withReconstituted(in: data.bytes) { primitive in
            body(primitive)
        }
    }

    /// The object at `objectIndex` decoded as a string. Nil when it is not a string.
    func string(at objectIndex: ValidatedBPlistObjectIndex) -> String? {
        withPrimitive(at: objectIndex) { primitive -> String? in
            try? primitive.encodedString.stringValue
        } ?? nil
    }

    /// The key of `entry` decoded as a string.
    func key(of entry: BPlistKeyEntry) -> String? {
        guard let length = entry.keyLength else {
            // Not ASCII
            return string(at: ValidatedBPlistObjectIndex(unchecked: Int(entry.keyLocation)))
        }
        let start = Int(entry.keyLocation)
        let bytes = Span<UInt8>(viewing: data.bytes).extracting(start..<(start + Int(length)))
        return try? String(copying: UTF8Span(validating: bytes))
    }

    /// The value of the entry in `entries` whose key is the string `key`.
    func value(forKey key: borrowing UTF8Span, in entries: [BPlistKeyEntry]) -> ValidatedBPlistObjectIndex? {
        let keyBytes = key.span
        let fileBytes = Span<UInt8>(viewing: data.bytes)
        for entry in entries {
            if !entry.isASCII {
                // A key that is not stored as ASCII is UTF-16. It is decoded to compare it; these are rare.
                let isMatch = withPrimitive(at: ValidatedBPlistObjectIndex(unchecked: Int(entry.keyLocation))) { primitive -> Bool in
                    guard let encoded = try? primitive.encodedString else { return false }
                    return encoded.equals(key)
                } ?? false
                if isMatch {
                    return entry.value
                }
            } else if let length = entry.keyLength, length == keyBytes.count {
                let start = Int(entry.keyLocation)
                if fileBytes.contentsEqual(to: keyBytes, in: start..<(start + keyBytes.count)) {
                    // Keys in a dictionary are unique, so no later entry can match.
                    return entry.value
                }
            }
        }
        return nil
    }
}

/// The language tables of one loctable, for the languages that are looked up more than once.
///
/// A lookup of one key reads through the language table for that key, and a new table reader is made for every uncached lookup. A kept table records where each key's bytes are in the file (see `BPlistKeyEntry`), so that a lookup only compares bytes.
///
/// A language table is kept only when it is looked up a second time. A request that reads each language once, such as the strings of a few keys in every localization, keeps nothing. A language that is kept costs 16 bytes for each key in it, for the life of the file data.
final class LocTableLanguageTables: Sendable {
    private enum State {
        /// The table was looked up once and not kept.
        case lookedUpOnce
        case kept([BPlistKeyEntry])
    }

    /// Keyed by the object index of the language table in the loctable.
    private let tables = Mutex<[ValidatedBPlistObjectIndex : State]>([:])

    /// The entries of the language table at `index`. Nil on the first lookup of that table: the caller then reads the table from the file. On the second lookup, this reads the table from `data` and keeps it. Also nil if the object is not a dictionary.
    func entries(ofTableAt index: ValidatedBPlistObjectIndex, in data: StringsFileData) -> [BPlistKeyEntry]? {
        let (kept, keep): ([BPlistKeyEntry]?, Bool) = tables.withLock { tables in
            switch tables[index] {
            case .kept(let entries):
                return (entries, false)
            case .lookedUpOnce:
                return (nil, true)
            case nil:
                tables[index] = .lookedUpOnce
                return (nil, false)
            }
        }
        if let kept {
            return kept
        }
        guard keep else {
            return nil
        }

        // Read outside the lock. Two threads that both read the table get the same result.
        guard let entries = data.keyEntries(ofDictionaryAt: index) else {
            return nil
        }
        tables.withLock { tables in
            tables[index] = .kept(entries)
        }
        return entries
    }
}

/// A cache of the file data that localized strings are read from, keyed by path.
///
/// Only mapped data is kept. Data that was read instead of mapped is a heap copy of the whole file.
///
/// One of these belongs to each bundle's `StringsState`, which gives the entries the lifetime of the bundle and supplies the lock that serializes them.
struct StringsFileDataCache: ~Copyable {
    struct Entry: ~Copyable {
        let path: FileSystemRepresentation
        let data: StringsFileData

        init(path: consuming FileSystemRepresentation, data: StringsFileData) {
            self.path = path
            self.data = data
        }
    }

    private var entries = UniqueArray<Entry>()

    /// Reads the file at `path`, or hands back the data of an earlier read of the same path.
    ///
    /// `map` asks for the file to be mapped rather than read. It is a request only; a file on a network or removable volume is read, because a mapping of one can fault after the volume goes away.
    ///
    /// `parseBinaryPlist` asks for `bplistMetadata` and `topLevelEntries` to be filled in. Only a reader that uses them should ask, because parsing is the expensive part of reading one of these files.
    mutating func data(at path: borrowing FileSystemRepresentation, map: Bool, parseBinaryPlist: Bool) throws -> StringsFileData {
        // Only a caller that asked to map can be answered from here, because only mapped data is kept.
        if map, let cached = cachedData(at: path) {
            if !parseBinaryPlist || cached.bplistMetadata != nil {
                return cached
            }
            // Cached by a reader that did not parse the file. Each file extension has one reader type, so this does not arise today; parse for this caller alone rather than hold a second entry for the same path.
            return StringsFileData(data: cached.data, isMapped: cached.isMapped, parseBinaryPlist: true)
        }

        // If, later, we actually have a result, then if safeToMap is true we actually *did* map.
        let safeToMap = map ? Self.resourceIsSafeForMapping(at: path) : false

        let options: Data.ReadingOptions = safeToMap ? .alwaysMapped : []
        let data = try Data(contentsOf: path, options: options, reportProgress: false)
        let result = StringsFileData(data: data, isMapped: safeToMap, parseBinaryPlist: parseBinaryPlist)

        if safeToMap {
            entries.append(Entry(path: path.copy(), data: result))
        }

        return result
    }

    private func cachedData(at path: borrowing FileSystemRepresentation) -> StringsFileData? {
        // A bundle reads from few distinct files — one loctable, plus a `.strings` and a `.stringsdict` per table — so comparing the paths in turn costs less than building a hashable key on every lookup.
        for index in 0..<entries.count {
            if entries.span[index].path.equal(to: path) {
                return entries.span[index].data
            }
        }
        return nil
    }

    private static func resourceIsSafeForMapping(at path: borrowing FileSystemRepresentation) -> Bool {
        // _CFBundleResourceURLIsSafeForMapping
#if targetEnvironment(exclaveKit) || !canImport(Darwin)
        // ExclaveKit does not map files. Without a way to check the volume, assume it is not safe.
        return false
#else
        return path.nullTerminatedSpan.withUnsafeBufferPointer { rep in
            var fileSystemInfo = statfs()
            let exists = statfs(rep.baseAddress!, &fileSystemInfo) == 0
            guard exists else {
                return false
            }
            
            // It must be a local (not network) and non-removable volume.
            return ((fileSystemInfo.f_flags & UInt32(MNT_LOCAL)) != 0 && (fileSystemInfo.f_flags & UInt32(MNT_REMOVABLE)) == 0)
        }
#endif
    }
}

// MARK: -

/// A table of strings, loaded from a `.strings` file.
/// This type holds the mapped backing data and can be used to look up strings at key paths. It does not cache the result of looking up strings; that is left to a higher level.
struct StringsTableData: ~Copyable {
    let data: StringsFileData
    let tableName: String

    // Stored for debug purposes
    let path: FileSystemRepresentation

    init(at path: borrowing FileSystemRepresentation, map: Bool, dataCache: inout StringsFileDataCache, tableName: String) throws {
        data = try dataCache.data(at: path, map: map, parseBinaryPlist: true)
        self.tableName = tableName
        self.path = path.copy()
    }

    var isMapped: Bool {
        data.isMapped
    }

    func withStrings(forKeys keyPaths: Set<String>?, body: (String, String) -> Void) {
        // Parsed once when the file was read, and shared with every other reader of the same file.
        guard let entries = data.topLevelEntries else {
            withLegacyFormatStrings(forKeys: keyPaths, body: body)
            return
        }

        // A lazy lookup asks for one key, or a few. Compare each key in the file with the requested key without decoding it, and stop at the match, so that only the matching entry is decoded into Strings. Decoding every key to compare it made each lookup allocate once per key in the file.
        // Each requested key needs its own walk of the file, so with many requested keys, decoding each key in the file once and looking it up in the Set costs less.
        if let keyPaths, keyPaths.count <= 16 {
            for requestedKey in keyPaths {
                let valueIndex = data.value(forKey: requestedKey.utf8Span, in: entries)
                if let valueIndex, let valueString = data.string(at: valueIndex) {
                    body(requestedKey, valueString)
                }
            }
            return
        }

        for entry in entries {
            guard let keyString = data.key(of: entry) else { continue }
            if let keyPaths, !keyPaths.contains(keyString) { continue }
            guard let valueString = data.string(at: entry.value) else { continue }
            body(keyString, valueString)
        }
    }

    /// Anything that isn't a binary plist is decoded whole and filtered afterwards.
    private func withLegacyFormatStrings(forKeys keyPaths: Set<String>?, body: (String, String) -> Void) {
        let result: [String : String]
        do {
            result = try legacyFormatStrings()
        } catch {
#if canImport(os)
            let path = self.path.string
            let tableName = self.tableName
#if FOUNDATION_FRAMEWORK
            let desc = (error as NSError).localizedDescription
#else
            let desc = String(describing: error)
#endif
            Logger(bundleStringsLog).error("Unable to load .strings file: \(path) / \(tableName): \(desc)")
#endif
            return
        }

        for (key, value) in result {
            // Honor the key filter here too. The whole table is read, because a key in a filter is a key path, and a key in a strings file can have a `:` or a trailing `*` in it. But handing back more than was asked for would let this source override higher-priority content that a caller has already loaded for those other keys — and would cache it as if it had been requested.
            if let keyPaths, !keyPaths.contains(key) {
                continue
            }
            body(key, value)
        }
    }

    /// The whole table of a `.strings` file that is not a binary property list.
    private func legacyFormatStrings() throws -> [String : String] {
        // An XML property list is read as a table of strings. A table that has anything else in it is an error, as it is for the old-style text format below.
        if let table = try? parseXMLPropertyListStringTable(data.data) {
            return table
        }

        // The old-style text format is the one that `.strings` files usually have.
        guard case .dictionary(let dictionary) = try PropertyListFormatDetection.parseOpenStepPropertyList(from: data.data) else {
            throw PropertyListValueError.topLevelValueIsNotADictionary
        }

        var table: [String : String] = [:]
        table.reserveCapacity(dictionary.count)
        for (key, value) in dictionary {
            // As with an XML table, a value that is not a string makes the whole table an error.
            guard case .string(let string) = value else {
                throw PropertyListValueError.unsupportedValue("non-string value for key \(key)")
            }
            table[key] = string
        }
        return table
    }

    var allStrings: [String : String] {
        var result: [String : String] = [:]
        withStrings(forKeys: nil) { k, v in
            result[k] = v
        }
        return result
    }
}

// MARK: -

/// A table of strings with configurations, loaded from a `.stringsdict` file.
/// This type holds the mapped backing data and can be used to look up strings at key paths.  It does not cache the result of looking up strings; that is left to a higher level.
struct StringsDictTableData: ~Copyable {
    let data: StringsFileData
    let tableName: String

    // Stored for debug purposes
    let path: FileSystemRepresentation

    init(at path: borrowing FileSystemRepresentation, map: Bool, dataCache: inout StringsFileDataCache, tableName: String) throws {
        // No parse asked for: `StringsDict(propertyList:keys:)` reads the contents.
        data = try dataCache.data(at: path, map: map, parseBinaryPlist: false)
        self.tableName = tableName
        self.path = path.copy()
    }

    var isMapped: Bool {
        data.isMapped
    }

    func stringsDict(forKeys keyPaths: Set<String>?) -> StringsDict? {
        do {
            return try StringsDict(propertyList: data.data, keys: keyPaths)
        } catch {
            let path = path.string
            let tableName = tableName
#if canImport(os)
            if let keyPaths {
                Logger(bundleStringsLog).error("Unable to read key-paths \(keyPaths) from .stringsdict file: \(path) / \(tableName): \(String(describing: error))")
            } else {
                Logger(bundleStringsLog).error("Unable to read all keys from .stringsdict file: \(path) / \(tableName): \(String(describing: error))")
            }
#endif
            return nil
        }
    }
}

// MARK: -

/// A table of strings, and strings with configurations, loaded from a `.loctable` file.
/// This type holds the mapped backing data and can be used to look up strings at key paths.
struct LocTableStringsTableData: ~Copyable {
    let data: StringsFileData

    // Cached results of searching for language keys in the top level dictionary.
    private var topLevelDictionary: [String : ValidatedBPlistObjectIndex?] = [:]

    // The loc provenance map - string index to value index
    private var _locProvenanceMap: [(key: ValidatedBPlistObjectIndex, value: ValidatedBPlistObjectIndex)]?

    // Cached results of searching for string provenance keys. Nil key means it does not exist in the map.
    private var locProvenanceDictionary: [String : ProductAndPlatformProvenances] = [:]
    
    
    // Stored for debug purposes
    let path: FileSystemRepresentation

    init(at path: borrowing FileSystemRepresentation, map: Bool, dataCache: inout StringsFileDataCache) throws {
        // The top-level dictionary is read once for each file, when the file is read, and shared by the readers of every localization.
        data = try dataCache.data(at: path, map: map, parseBinaryPlist: true)
        self.path = path.copy()
    }

    /// The parsed header of the loctable. We don't expect loctables in any format besides binary, so nil means that the table cannot be read.
    private var bplistMetadata: BPlistMetadata? {
        data.bplistMetadata
    }

    /// The top-level dictionary: one entry per language and variant, plus `LocProvenance`.
    private var topLevelEntries: [BPlistKeyEntry] {
        data.topLevelEntries ?? []
    }

    var isMapped: Bool {
        data.isMapped
    }

    // MARK: - Helpers

    private func withPrimitive<R: ~Copyable>(at objectIndex: ValidatedBPlistObjectIndex, _ body: (borrowing BPlistPrimitive) -> R) -> R? {
        data.withPrimitive(at: objectIndex, body)
    }

    /// Nil if the object is not an ASCII string, or if `body` finds nothing of interest in it.
    private func withASCIIString<R>(at objectIndex: ValidatedBPlistObjectIndex, _ body: (borrowing Span<UInt8>) -> R?) -> R? {
        withPrimitive(at: objectIndex) { primitive -> R? in
            guard let span = try? primitive.asciiStringSpan else { return nil }
            return body(span)
        } ?? nil
    }

    private func loadInteger<T: FixedWidthInteger>(at objectIndex: ValidatedBPlistObjectIndex) -> T? {
        withPrimitive(at: objectIndex) { primitive -> T? in
            try? primitive.encodedInteger.intValue(T.self)
        } ?? nil
    }

    private func iterateDict(at dictIndex: ValidatedBPlistObjectIndex, body: (ValidatedBPlistObjectIndex, ValidatedBPlistObjectIndex) -> Void) -> Bool {
        withPrimitive(at: dictIndex) { primitive -> Bool in
            guard var iter = try? primitive.dictionaryIterator else { return false }
            while let pair = try? iter.next() {
                body(pair.key.objectIndex, pair.value.objectIndex)
            }
            return true
        } ?? false
    }

    // MARK: -
    
    mutating func locProvenanceMap() -> [(key: ValidatedBPlistObjectIndex, value: ValidatedBPlistObjectIndex)] {
        if let _locProvenanceMap {
            return _locProvenanceMap
        }

        var result: [(key: ValidatedBPlistObjectIndex, value: ValidatedBPlistObjectIndex)]?
        if let locProvenanceIndex = data.value(forKey: "LocProvenance".utf8Span, in: topLevelEntries) {
            // Load the LocProvenance sub-dict as an index-to-index map.
            var subMap = [(key: ValidatedBPlistObjectIndex, value: ValidatedBPlistObjectIndex)]()
            if iterateDict(at: locProvenanceIndex, body: { k, v in subMap.append((key: k, value: v)) }) {
                result = subMap
            }
        }
        
        if let result {
            _locProvenanceMap = result
            return result
        } else {
            _locProvenanceMap = []
            return []
        }
    }
    
    struct ProductAndPlatformProvenances {
        var productThenPlatformProvenance: Provenance?
        var platformThenProductProvenance: Provenance?
        var platformOnlyProvenance: Provenance?
        var productOnlyProvenance: Provenance?
        var languageProvenance: Provenance?
        
        var foundProvenance: Bool {
            !(productThenPlatformProvenance == nil && platformThenProductProvenance == nil && platformOnlyProvenance == nil && productOnlyProvenance == nil && languageProvenance == nil)
        }
    }
    
    private mutating func productAndPlatformProvenances(for language: String) -> ProductAndPlatformProvenances {
        if let cached = locProvenanceDictionary[language] {
            return cached
        }
        
        let provenanceDictionary = locProvenanceMap()
        guard !provenanceDictionary.isEmpty else {
            return ProductAndPlatformProvenances()
        }

        var result = ProductAndPlatformProvenances()
        let languageSpan = language.utf8Span
        let product = ProductAndPlatform.productNameWithPrefix.utf8Span
        let platform = ProductAndPlatform.platformNameWithPrefix.utf8Span
        for (locProvenanceKeyIndex, locProvenanceValueIndex) in provenanceDictionary {
            // Language-prefix check on the key's ASCII bytes.
            let isMatch = withASCIIString(at: locProvenanceKeyIndex) { locProvenanceStringSpan in
                guard !locProvenanceStringSpan.isEmpty else { return false }
                return locProvenanceStringSpan.starts(with: languageSpan.span)
            } ?? false

            // Drop out of the with, we need to load a value outside the lock or risk a recursive lock
            guard isMatch else {
                continue
            }
                
            guard let provenanceValue: Int8 = loadInteger(at: locProvenanceValueIndex) else {
                continue
            }

            // Now interpret the key's ASCII bytes to categorize the provenance.
            withASCIIString(at: locProvenanceKeyIndex) { locProvenanceStringSpan in
                guard let name = try? String(copying: UTF8Span(validating: locProvenanceStringSpan)) else {
                    // Not a provenance, keep looking
                    return
                }
                let provenance = Provenance(name: name, provenanceValue)
                
                if locProvenanceStringSpan.count == languageSpan.count {
                    // This is the bare language value
                    result.languageProvenance = provenance
                } else {
                    // Strip the language off and search for the rest
                    let afterLanguageSpan = locProvenanceStringSpan.extracting(last: locProvenanceStringSpan.count - languageSpan.count)
                    
                    if afterLanguageSpan.starts(with: product.span) {
                        if afterLanguageSpan.count == product.count {
                            result.productOnlyProvenance = provenance
                        } else {
                            let afterLanguageAndProductSpan = afterLanguageSpan.extracting(last: afterLanguageSpan.count - product.count)
                            if afterLanguageAndProductSpan.contentsEqual(to: platform.span) {
                                result.productThenPlatformProvenance = provenance
                            }
                        }
                    } else if afterLanguageSpan.starts(with: platform.span) {
                        if afterLanguageSpan.count == platform.count {
                            result.platformOnlyProvenance = provenance
                        } else {
                            let afterLanguageAndPlatformSpan = afterLanguageSpan.extracting(last: afterLanguageSpan.count - platform.count)
                            if afterLanguageAndPlatformSpan.contentsEqual(to: product.span) {
                                result.platformThenProductProvenance = provenance
                            }
                        }
                    }
                }
            }
        }

        locProvenanceDictionary[language] = result
        return result
    }
    
    mutating func topLevelIndex(for language: String) -> ValidatedBPlistObjectIndex? {
        if let cached = topLevelDictionary[language] {
            return cached
        }

        let result = data.value(forKey: language.utf8Span, in: topLevelEntries)

        topLevelDictionary[language] = result
        return result
    }
    
    // MARK: -
    
    private enum SingleStringSearchResult {
        case badTable
        case missing
        case found(String)
        case foundButNotString
    }
    
    private mutating func singleString(forLanguage language: String, key searchKey: String) -> SingleStringSearchResult {
        guard bplistMetadata != nil, let stringsTableIndex = topLevelIndex(for: language) else {
            let path = self.path.string
#if canImport(os)
            Logger(bundleStringsLog).error("Malformed loctable (strings) at \(path): missing language \(language)")
#endif
            return .badTable
        }

        // We iterate every key in the strings table to see if it matches the search key.
        // This is an O(n) operation, which looks inefficient at first glance. We choose to do it this way because:
        // 1. The caller will cache the result of the search, so future callers will not repeat the search.
        // 2. The memory cost of storing all of the keys as strings (especially duplicated keys across many languages) is too high. Only their object indices are kept, and only for a language that is looked up more than once (see `LocTableLanguageTables`).
        //   2a. The savings of loctable format come from de-duplicating keys for languages, since they are inherently the same.
        let foundValueIndex: ValidatedBPlistObjectIndex?
        if let keptEntries = data.locTableLanguageTables.entries(ofTableAt: stringsTableIndex, in: data) {
            foundValueIndex = data.value(forKey: searchKey.utf8Span, in: keptEntries)
        } else {
            // The first lookup of this language: read the table from the file, and stop at the match.
            enum Walk {
                case notADictionary
                case found(ValidatedBPlistObjectIndex)
                case missing
            }
            let walk = withPrimitive(at: stringsTableIndex) { primitive -> Walk in
                guard var iter = try? primitive.dictionaryIterator else {
                    return .notADictionary
                }
                let searchSpan = searchKey.utf8Span
                while let pair = try? iter.next() {
                    if let encoded = try? pair.key.encodedString, encoded.equals(searchSpan) {
                        return .found(pair.value.objectIndex)
                    }
                }
                return .missing
            } ?? .notADictionary
            switch walk {
            case .notADictionary:
                return .badTable
            case .found(let index):
                foundValueIndex = index
            case .missing:
                foundValueIndex = nil
            }
        }

        guard let foundValueIndex else {
            return .missing
        }
        if let str = data.string(at: foundValueIndex) {
            return .found(str)
        } else {
            return .foundButNotString
        }
    }
    
    mutating func locTable(forLanguage language: String, keys: Set<String>?) -> LocTableStrings? {
        // Fast path for a single key
        if let keys, keys.count == 1, let key = keys.first {
            let singleSearchResult = singleString(forLanguage: language, key: key)
            switch singleSearchResult {
            case .badTable:
                return nil
            case .missing:
                return nil
            case .found(let result):
                return LocTableStrings(language: language, key: key, localizedString: result)
            case .foundButNotString:
                // Continue on to decode the full value
                break
            }
        }
        
        // LocProvenance is metadata that sits next to the languages at the top level of the loctable. It is not a language, so do not read it as one.
        if language == "LocProvenance" {
            return nil
        }

        // Read the table of this language straight from its object in the file, and nothing else in the loctable. Only the requested keys are read, and the others are skipped without being parsed.
        do {
            guard let metadata = bplistMetadata, let tableIndex = topLevelIndex(for: language) else {
                throw StringsDictError.invalidValue("missing language \(language)")
            }
            let table = try StringsDict(binaryTableAt: tableIndex, metadata: metadata, in: data.data, keys: keys)
            return LocTableStrings(table: table, language: language)
        } catch {
            // Malformed loctable
            let path = self.path.string
#if canImport(os)
            Logger(bundleStringsLog).error("Malformed loctable (strings) at \(path): \(String(describing: error))")
#endif
            return nil
        }
    }
    
    mutating func mostAppropriateDeviceAndPlatformSpecificVariants(for language: String) -> MostAppropriateDeviceAndPlatformSpecificVariants {
        // _CFBundleCopyLocTableProvenanceForDeviceAndPlatformVariants
        let provenances = productAndPlatformProvenances(for: language)

        let product = ProductAndPlatform.productNameWithPrefix
        let platform = ProductAndPlatform.platformNameWithPrefix

        // Include both orders of device and platform, just in case.
        let candidates: [(name: String, keyPath: WritableKeyPath<ProductAndPlatformProvenances, Provenance?>)] = [
            ("\(language)\(product)\(platform)", \.productThenPlatformProvenance),
            ("\(language)\(platform)\(product)", \.platformThenProductProvenance),
            ("\(language)\(platform)", \.platformOnlyProvenance),
            ("\(language)\(product)", \.productOnlyProvenance),
            (language, \.languageProvenance),
        ]

        // Only variants that exist at the top level count. A provenance entry for a variant that is not in the table is ignored.
        var result = ProductAndPlatformProvenances()
        var malformed = false
        for candidate in candidates where topLevelIndex(for: candidate.name) != nil {
            if let provenance = provenances[keyPath: candidate.keyPath] {
                result[keyPath: candidate.keyPath] = provenance
            } else {
                malformed = true
            }
        }

        if malformed {
            // A malformed .loctable: a variant exists at the top level with no provenance, so none of the provenance can be trusted. Assume that every variant that exists at the top level has both kinds of content, so that no content in the table is skipped.
            for candidate in candidates where topLevelIndex(for: candidate.name) != nil {
                result[keyPath: candidate.keyPath] = Provenance(name: candidate.name, strings: true, stringsDict: true)
            }
        }

        return MostAppropriateDeviceAndPlatformSpecificVariants(provenances: result)
    }
    
    mutating func noneProvenance() -> Provenance {
        if let none = productAndPlatformProvenances(for: "none").languageProvenance {
            return none
        }
        
        // Unknown kind of provenance
        return Provenance(name: "none", strings: false, stringsDict: false)
    }
}

// MARK: - Encoded Data Structures

struct Provenance : Equatable, CustomDebugStringConvertible {
    let name: String
    let strings: Bool
    let stringsDict: Bool
    
    private static let locProvenanceStringsMask: Int8 = 1 << 0
    private static let locProvenanceStringsDictMask: Int8 = 1 << 1

    init(name: String, _ value: Int8) {
        self.name = name
        strings = value & Self.locProvenanceStringsMask != 0
        stringsDict = value & Self.locProvenanceStringsDictMask != 0
    }

    init?(name: String, _ value: UInt64) {
        if value < Int8.max {
            self.init(name: name, Int8(value))
        } else {
            return nil
        }
    }
    
    init(name: String, strings: Bool, stringsDict: Bool) {
        self.name = name
        self.strings = strings
        self.stringsDict = stringsDict
    }
    
    var rawValue: Int8 {
        switch (strings, stringsDict) {
            case (true, true): return  Self.locProvenanceStringsMask | Self.locProvenanceStringsDictMask
            case (true, false): return  Self.locProvenanceStringsMask
            case (false, true): return  Self.locProvenanceStringsDictMask
            case (false, false): return 0
        }
    }
    
    var debugDescription: String {
        switch (strings, stringsDict) {
            case (true, true): return "both"
            case (true, false): return "strings"
            case (false, true): return "stringsDict"
            case (false, false): return "neither"
        }
    }
}

struct MostAppropriateDeviceAndPlatformSpecificVariants {
    let stringsVariant: String?
    let stringsDictVariant: String?
    let stringsVariantHasProduct: Bool?
    let stringsVariantHasPlatform: Bool?
    let stringsDictVariantHasProduct: Bool?
    let stringsDictVariantHasPlatform: Bool?

    init() {
        // All nil
        stringsVariant = nil
        stringsDictVariant = nil
        stringsVariantHasProduct = nil
        stringsVariantHasPlatform = nil
        stringsDictVariantHasProduct = nil
        stringsDictVariantHasPlatform = nil
    }
    
    init(provenances: LocTableStringsTableData.ProductAndPlatformProvenances) {
        // This is the order - most specific to least specific, which is the order we want to prefer setting our values
        //         WithProductWithPlatform (both kinds)
        //         NoProductWithPlatform,
        //         WithProductNoPlatform,
        //         NoProductNoPlatform,

        var mostPreferredStringsVariant: String?
        var mostPreferredStringsVariantHasProduct = false
        var mostPreferredStringsVariantHasPlatform = false
        var mostPreferredStringsDictVariant: String?
        var mostPreferredStringsDictVariantHasProduct = false
        var mostPreferredStringsDictVariantHasPlatform = false

        if let productThenPlatform = provenances.productThenPlatformProvenance {
            if productThenPlatform.strings {
                mostPreferredStringsVariant = productThenPlatform.name
                mostPreferredStringsVariantHasProduct = true
                mostPreferredStringsVariantHasPlatform = true
            }
            
            if productThenPlatform.stringsDict {
                mostPreferredStringsDictVariant = productThenPlatform.name
                mostPreferredStringsDictVariantHasProduct = true
                mostPreferredStringsDictVariantHasPlatform = true
            }
        }
        
        if let platformThenProduct = provenances.platformThenProductProvenance {
            if mostPreferredStringsVariant == nil && platformThenProduct.strings {
                mostPreferredStringsVariant = platformThenProduct.name
                mostPreferredStringsVariantHasProduct = true
                mostPreferredStringsVariantHasPlatform = true
            }
            
            if mostPreferredStringsDictVariant == nil && platformThenProduct.stringsDict {
                mostPreferredStringsDictVariant = platformThenProduct.name
                mostPreferredStringsDictVariantHasProduct = true
                mostPreferredStringsDictVariantHasPlatform = true
            }
        }
        
        if let platformOnly = provenances.platformOnlyProvenance {
            if mostPreferredStringsVariant == nil && platformOnly.strings {
                mostPreferredStringsVariant = platformOnly.name
                mostPreferredStringsVariantHasProduct = false
                mostPreferredStringsVariantHasPlatform = true
            }
            
            if mostPreferredStringsDictVariant == nil && platformOnly.stringsDict {
                mostPreferredStringsDictVariant = platformOnly.name
                mostPreferredStringsDictVariantHasProduct = false
                mostPreferredStringsDictVariantHasPlatform = true
            }
        }

        if let productOnly = provenances.productOnlyProvenance {
            if mostPreferredStringsVariant == nil && productOnly.strings {
                mostPreferredStringsVariant = productOnly.name
                mostPreferredStringsVariantHasProduct = true
                mostPreferredStringsVariantHasPlatform = false
            }
            
            if mostPreferredStringsDictVariant == nil && productOnly.stringsDict {
                mostPreferredStringsDictVariant = productOnly.name
                mostPreferredStringsDictVariantHasProduct = true
                mostPreferredStringsDictVariantHasPlatform = false
            }
        }

        if let language = provenances.languageProvenance {
            if mostPreferredStringsVariant == nil && language.strings {
                mostPreferredStringsVariant = language.name
                mostPreferredStringsVariantHasProduct = false
                mostPreferredStringsVariantHasPlatform = false
            }
            
            if mostPreferredStringsDictVariant == nil && language.stringsDict {
                mostPreferredStringsDictVariant = language.name
                mostPreferredStringsDictVariantHasProduct = false
                mostPreferredStringsDictVariantHasPlatform = false
            }
        }
        
        stringsVariant = mostPreferredStringsVariant
        stringsVariantHasProduct = mostPreferredStringsVariantHasProduct
        stringsVariantHasPlatform = mostPreferredStringsVariantHasPlatform
        stringsDictVariant = mostPreferredStringsDictVariant
        stringsDictVariantHasProduct = mostPreferredStringsDictVariantHasProduct
        stringsDictVariantHasPlatform = mostPreferredStringsDictVariantHasPlatform
    }
    
    func stringsIsMoreSpecific(than other: ProductPlatformOrder) -> Bool {
        guard stringsVariant != nil else {
            // nil is never more specific than something else
            return false
        }
        
        return stringsOrder > other
    }
        
    func stringsDictIsMoreSpecific(than other: ProductPlatformOrder) -> Bool {
        guard stringsDictVariant != nil else {
            // nil is never more specific than something else
            return false
        }
        
        return stringsDictOrder > other
    }
    
    func stringsIsLessOrSameSpecific(than other: ProductPlatformOrder) -> Bool {
        guard stringsVariant != nil else {
            // nil is always less specific than something else
            return true
        }
        
        return stringsOrder <= other
    }
    
    func stringsDictIsLessOrSameSpecific(than other: ProductPlatformOrder) -> Bool {
        guard stringsDictVariant != nil else {
            // nil is always less specific than something else
            return true
        }
        
        return stringsDictOrder <= other
    }
    
    private var stringsOrder: ProductPlatformOrder {
        ProductPlatformOrder(hasProduct: stringsVariantHasProduct ?? false, hasPlatform: stringsVariantHasPlatform ?? false)
    }
    
    private var stringsDictOrder: ProductPlatformOrder {
        ProductPlatformOrder(hasProduct: stringsDictVariantHasProduct ?? false, hasPlatform: stringsDictVariantHasPlatform ?? false)
    }
}

// MARK: - Loc Table Strings

/// The strings of one language of a loctable.
struct LocTableStrings : CustomDebugStringConvertible {
    let table: StringsDict
    let language: String

    init(table: StringsDict, language: String) {
        self.table = table
        self.language = language
    }

    init(language: String, key: String, localizedString: String) {
        self.language = language
        table = StringsDict(key: key, localizedString: localizedString)
    }
    
    // MARK: - Debug Description
    
    var debugDescription: String {
        "loctable for \(language)"
    }
}
