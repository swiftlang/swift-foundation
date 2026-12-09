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
internal import CoreFoundation_Private.CFBundle
internal import CoreFoundation_Private.CFString
internal import CoreFoundation_Private.ForFoundationOnly
#endif
internal import Synchronization

#if FOUNDATION_FRAMEWORK
internal import MachO_Private.dyld
#endif

// MARK: -


extension BundleInner {
    /// When initialized with a set of sources and some instructions, performs a load of those strings into memory taking into account strings, strings dict, loctable, and all rules about how to resolve between them.
    struct StringTableLoader : ~Copyable {
        let useCache: Bool

        // If any one data source turns out to not be mapped, implying that we're going to end up reading and caching the entire plist, we need to make sure that we do the same for ALL applicable sources, even if they are mapped. Otherwise we run the risk of calling the table "complete" when one of the sources was actually loaded lazily.
        let fullyLoadAllSources: Bool

        // If we've loaded all content for this table, then we can mark it as complete, assuming we intend to cache it.
        var markTableComplete = false

        // Which sources we'll try to load from, depending on availability.
        let loadStrings: Bool
        let loadStringsDict: Bool
        let loadLocTable: Bool

        let tableName: String

        /// This gets set during during loctable loading. It prevents redundant loading of the entire loctable for the same language, since the function is called multiple times.
        var entireLoctableLoadedLang: String? = nil

        var sourceLocalizationName: String?

        /// The localizations each kind resolved to, and whether that kind came from a file rather than the loctable. Copied out of the sources during init so the cache can be keyed on them afterwards without borrowing the sources again.
        let stringsLang: String?
        let stringsDictLang: String?
        let hasStringsFile: Bool
        let hasStringsDictFile: Bool
        let loctableStringsLang: String?
        let loctableStringsDictLang: String?
        let preferStringsDictContent: Bool

        /// After init, what the `.strings` source provided. Held apart from `stringsDictResult` because the two are cached separately; which kind wins for a given key is decided when a result is read back out.
        var stringsResult: [String : String] = [:]

        /// After init, what the `.stringsdict` source provided. See `stringsResult`.
        var stringsDictResult: [String : String] = [:]

        // Contains any stringsdict content which ended up as an unknown rule.
        var unresolved: [String : any Sendable] = [:]

        /// The two results combined, with the preferred kind winning. Used when we are not caching, where there is no cache to merge out of.
        var mergedResult: [String : String] {
            if preferStringsDictContent {
                stringsDictResult.merging(stringsResult) { existing, _ in existing }
            } else {
                stringsResult.merging(stringsDictResult) { existing, _ in existing }
            }
        }

        init(sources: inout StringsSource, tableName: String, useCache: Bool, keysToSearch: Set<String>?) {
            self.useCache = useCache
            self.tableName = tableName

            self.fullyLoadAllSources =
                (sources.stringsData != nil && !sources.stringsMapped) ||
                (sources.stringsDictData != nil && !sources.stringsDictMapped) ||
                (sources.locTableData != nil && !sources.locTableMapped)

            loadStrings = sources.stringsData != nil
            loadStringsDict = sources.stringsDictData != nil
            loadLocTable = sources.locTableData != nil

            stringsLang = sources.stringsLang
            stringsDictLang = sources.stringsDictLang
            hasStringsFile = sources.stringsPath != nil
            hasStringsDictFile = sources.stringsDictPath != nil
            loctableStringsLang = sources.loctableStringsLang
            loctableStringsDictLang = sources.loctableStringsDictLang
            preferStringsDictContent = sources.preferStringsDictContent

            loadStringsInOrder(sources: &sources, keysToSearch: keysToSearch)
        }

        // MARK: -

        private mutating func loadStringsInOrder(sources: inout StringsSource, keysToSearch: Set<String>?) {
            // _loadStringsInOrder

            // 1. If higher priority, load stringsdict content first. A file, if present, always takes precedence over the loctable.
            if sources.preferStringsDictContent {
                if loadStringsDict {
                    loadStringsDictTable(sources: sources, keys: keysToSearch)
                } else if loadLocTable {
                    loadLocTableContent(sources: &sources, language: sources.loctableStringsDictLang, keys: keysToSearch, kind: .stringsDict)
                }
            }

            // 2. Load strings strings. A file, if present, always takes precedence over the loctable.
            if loadStrings {
                loadStringsTable(sources: sources, keys: keysToSearch)
            } else if loadLocTable {
                loadLocTableContent(sources: &sources, language: sources.loctableStringsLang, keys: keysToSearch, kind: .strings)
            }

            // 3. If lower priority, load stringsdict content last. A file, if present, always takes precedence over the loctable.
            if !sources.preferStringsDictContent {
                if loadStringsDict {
                    loadStringsDictTable(sources: sources, keys: keysToSearch)
                } else if loadLocTable {
                    loadLocTableContent(sources: &sources, language: sources.loctableStringsDictLang, keys: keysToSearch, kind: .stringsDict)
                }
            }
        }

        private mutating func loadStringsTable(sources: borrowing StringsSource, keys: Set<String>?) {
            switch sources.stringsData { case nil: break
            case let data?:
                if Self.load(strings: data, keys: keys, fullyLoadAllSources: fullyLoadAllSources, useCache: useCache, into: &stringsResult, markTableComplete: &markTableComplete), sourceLocalizationName == nil {
                    // The first source to supply anything is the highest priority one, so it names the localization we report.
                    sourceLocalizationName = sources.stringsLang
                }
            }
        }

        private mutating func loadStringsDictTable(sources: borrowing StringsSource, keys: Set<String>?) {
            switch sources.stringsDictData { case nil: break
            case let data?:
                if Self.load(stringsDict: data, keys: keys, fullyLoadAllSources: fullyLoadAllSources, useCache: useCache, into: &stringsDictResult, unresolved: &unresolved, markTableComplete: &markTableComplete), sourceLocalizationName == nil {
                    sourceLocalizationName = sources.stringsDictLang
                }
            }
        }

        private mutating func loadLocTableContent(sources: inout StringsSource, language: String?, keys: Set<String>?, kind: StringsState.StringsKind) {
            // If we don't have a language for some reason, there's nothing to load.
            guard let language else {
                return
            }

            if let entireLoctableLoadedLang, language == entireLoctableLoadedLang {
                return
            }

            let loaded: Bool
            switch kind {
            case .strings:
                loaded = Self.load(locTable: &sources, language: language, keys: keys, fullyLoadAllSources: fullyLoadAllSources, useCache: useCache, into: &stringsResult, unresolved: &unresolved, markTableComplete: &markTableComplete, entireLoctableLoadedLang: &entireLoctableLoadedLang)
            case .stringsDict:
                loaded = Self.load(locTable: &sources, language: language, keys: keys, fullyLoadAllSources: fullyLoadAllSources, useCache: useCache, into: &stringsDictResult, unresolved: &unresolved, markTableComplete: &markTableComplete, entireLoctableLoadedLang: &entireLoctableLoadedLang)
            }

            if loaded && sourceLocalizationName == nil {
                sourceLocalizationName = language
            }
        }

        // MARK: - Readers

        // These are static because each writes into two or more of the loader's stored properties at once, which a mutating method could not borrow separately.

        // Returns whether this source provided any of the requested keys. Used for regular strings tables. See also the `stringsDict:` overload.
        private static func load(strings data: borrowing StringsTableData, keys inKeys: Set<String>?, fullyLoadAllSources: Bool, useCache: Bool, into result: inout [String : String], markTableComplete: inout Bool) -> Bool {
            var keys = inKeys
            if fullyLoadAllSources && useCache {
                // If we're caching strings (preferred localization), but we're unable to map for whatever reason, we should fall back to loading ALL the strings. Otherwise we're likely to hit the disk and load the entire file contents MANY times, which would be horrible for perf.
                keys = nil
            }

            // If we only need a set of specific keys, and they're already present, bail out early.
            if let keys, Set(result.keys).isSuperset(of: keys) {
                return false
            }

            let specificKeyLookup = keys != nil
            let countBefore = result.count

            data.withStrings(forKeys: keys) { localizedStringKey, localizedStringValue in
                // This dictionary holds only .strings content, so no other source is competing for these keys.
                result[localizedStringKey] = localizedStringValue
            }

            if !specificKeyLookup {
                // We loaded the entire table. Do not attempt to do any more lazy loading of this table.
                markTableComplete = true
            }

            return result.count > countBefore
        }

        // Returns whether this source provided any of the requested keys. Used for stringsdict tables. See also the `strings:` overload.
        private static func load(stringsDict data: borrowing StringsDictTableData, keys inKeys: Set<String>?, fullyLoadAllSources: Bool, useCache: Bool, into result: inout [String : String], unresolved: inout [String : any Sendable], markTableComplete: inout Bool) -> Bool {
            var keys = inKeys
            if fullyLoadAllSources && useCache {
                // See the .strings reader above.
                keys = nil
            }

            // If we only need a set of specific keys, and they're already present, bail out early.
            if let keys, Set(result.keys).isSuperset(of: keys) {
                return false
            }

            guard let stringsDict = data.stringsDict(forKeys: keys) else {
                return false
            }

            let didLoad = stringsDict.ingestResult(forKeys: keys, into: &result, unresolved: &unresolved)

            if keys == nil {
                // We loaded the entire table. Do not attempt to do any more lazy loading of this table.
                markTableComplete = true
            }

            return didLoad
        }

        // Returns whether the loctable provided any of the requested keys for this language.
        private static func load(locTable sources: inout StringsSource, language: String, keys: Set<String>?, fullyLoadAllSources: Bool, useCache: Bool, into result: inout [String : String], unresolved: inout [String : any Sendable], markTableComplete: inout Bool, entireLoctableLoadedLang: inout String?) -> Bool {
            // If the loctable got mapped, or if we're not caching this table, just load the requested keys. Otherwise, load everything so we don't re-read the entire file more times than necessary.
            if let keys, (!fullyLoadAllSources || !useCache) {
                if Set(result.keys).isSuperset(of: keys) {
                    return false
                }

                // TODO: can't use let because it consumes locTableData, can't switch because it consumes self
                guard sources.locTableData != nil, let locTable = sources.locTableData!.locTable(forLanguage: language, keys: keys) else {
                    return false
                }

                return locTable.table.ingestResult(forKeys: keys, into: &result, unresolved: &unresolved)
            } else {
                // TODO: can't use let because it consumes locTableData, can't switch because it consumes self
                guard sources.locTableData != nil, let locTable = sources.locTableData!.locTable(forLanguage: language, keys: nil) else {
                    return false
                }

                _ = locTable.table.ingestResult(forKeys: nil, into: &result, unresolved: &unresolved)

                // We loaded the entire table. Do not attempt to do any more lazy loading of this table, and no-op future calls of this block.
                markTableComplete = true
                entireLoctableLoadedLang = language
                return true
            }
        }
    }
}
