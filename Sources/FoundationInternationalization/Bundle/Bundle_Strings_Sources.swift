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
internal let bundleStringsLog: OSLog = {
    OSLog(subsystem: "com.apple.CFBundle", category: "strings")
}()
#endif

#if FOUNDATION_FRAMEWORK
internal import CoreFoundation_Private.CFBundle
internal import CoreFoundation_Private.CFString
internal import CoreFoundation_Private.ForFoundationOnly
internal import _ForSwiftFoundation
#endif

/// Holds a collection of data sources for the various kinds of files where localized strings can be found.
struct StringsSource : ~Copyable {
    let tableName: String
    let localizationNames: [String]?
    
    /// Full path, including base URL.
    var stringsPath: FileSystemRepresentation?
    var stringsOrder: ProductPlatformOrder?
    var stringsLang: String?
    var stringsData: StringsTableData?
    
    /// Full path, including base URL.
    var stringsDictPath: FileSystemRepresentation?
    var stringsDictOrder: ProductPlatformOrder?
    var stringsDictLang: String?
    var stringsDictData: StringsDictTableData?
    
    /// Full path, including base URL.
    var locTablePath: FileSystemRepresentation?
    var locTableData: LocTableStringsTableData?
    
    /// The sub-table to read `.strings` content from inside the loctable, when the loctable is the source. May differ from `stringsLang` because loctable language names carry product and platform suffixes.
    var loctableStringsLang: String?

    /// The sub-table to read `.stringsdict` content from inside the loctable, when the loctable is the source. See `loctableStringsLang`.
    var loctableStringsDictLang: String?

    var stringsMapped: Bool {
        stringsData._borrowingMap { $0.isMapped } ?? false
    }
    
    var stringsDictMapped: Bool {
        stringsDictData._borrowingMap { $0.isMapped } ?? false
    }
    
    var locTableMapped: Bool {
        locTableData._borrowingMap { $0.isMapped } ?? false
    }
    
    var preferStringsDictContent = true
    var locTableIgnoredForPreferredLanguage = false
    
    var isReadFromLoctable: Bool {
        stringsPath == nil && locTablePath != nil
    }
    
    /// What reading the `.strings` file gave. `stringsData` is dropped when it is not mapped, so the result of the read is kept here.
    enum StringsFileState {
        case notRead
        case empty
        case hasContent
        case unreadable
    }
    
    var stringsFileState = StringsFileState.notRead
    
    /// True if there is a `.strings` file for the table that can be read and is not zero bytes long, whether or not it has any entries. A file of zero bytes is not a property list, and a file that cannot be read is no source.
    var isReadFromStringsFile: Bool {
        stringsPath != nil && stringsFileState != .empty && stringsFileState != .unreadable
    }
    
    // MARK: -
    
    init(tableName: String, localizationNames: [String]?) {
        self.tableName = tableName
        // The order of these names is significant. Don't attempt to sort them.
        self.localizationNames = localizationNames
    }
    
    // For reinitializing self, until we can partially consume.
    private init(tableName: String, localizationNames: [String]?, stringsPath: consuming FileSystemRepresentation?, stringsOrder: consuming ProductPlatformOrder?, stringsLang: String?, stringsData: consuming StringsTableData?, stringsDictPath: consuming FileSystemRepresentation?, stringsDictOrder: ProductPlatformOrder?, stringsDictLang: String?, stringsDictData: consuming StringsDictTableData?, locTablePath: consuming FileSystemRepresentation?, locTableData: consuming LocTableStringsTableData?, loctableStringsLang: String?, loctableStringsDictLang: String?, preferStringsDictContent: Bool, locTableIgnoredForPreferredLanguage: Bool, stringsFileState: StringsFileState) {
        self.tableName = tableName
        self.localizationNames = localizationNames
        self.stringsPath = stringsPath
        self.stringsOrder = stringsOrder
        self.stringsLang = stringsLang
        self.stringsData = stringsData
        self.stringsDictPath = stringsDictPath
        self.stringsDictOrder = stringsDictOrder
        self.stringsDictLang = stringsDictLang
        self.stringsDictData = stringsDictData
        self.locTablePath = locTablePath
        self.locTableData = locTableData
        self.loctableStringsLang = loctableStringsLang
        self.loctableStringsDictLang = loctableStringsDictLang
        self.preferStringsDictContent = preferStringsDictContent
        self.locTableIgnoredForPreferredLanguage = locTableIgnoredForPreferredLanguage
        self.stringsFileState = stringsFileState
    }
    
    // MARK: -
    
    // _CFBundleLoadLoctableData
    private mutating func loadLoctableData(bundle: BundleInner, tableName: String, hadPreviouslyCachedResult: Bool, cacheImmortally: Bool, tryMappingEvenIfNotCached: Bool, languages: [String]?, dataCache: inout StringsFileDataCache) {

        guard locTableData == nil else {
            // We've already loaded it.
            return
        }

        // As above, if we have a previously cached result and failed to retain a mmap'd object, then don't re-attempt to map (unless specifically requested).
        let attemptToMap = !hadPreviouslyCachedResult && (cacheImmortally || tryMappingEvenIfNotCached)

        do {
            if hadPreviouslyCachedResult {
                switch locTablePath { case nil: break
                case let path?:
                    locTableData = try LocTableStringsTableData(at: path, map: attemptToMap, dataCache: &dataCache)
                }
            } else {
                // The body of withEntry runs with the bundle locked, so only find the path there. Load the file after.
                var found: FileSystemRepresentation? = nil
                _ = bundle.withEntry(name: tableName, type: ".loctable", languageSearchList: .inBundle) { basePath, directory, entry in
                    found = entry.fileSystemRepresentation(at: basePath, relativeDirectory: directory.path)
                    return true
                }
                switch consume found { case nil: break
                case let path?:
                    locTableData = try LocTableStringsTableData(at: path, map: attemptToMap, dataCache: &dataCache)
                    locTablePath = consume path
                }
            }
        } catch {
            // Don't use the regular machinery, or we could end up in an infinite loop here due to error attempting to localize the strings in the error.
#if FOUNDATION_FRAMEWORK
            let unlocalizedError = _CFErrorCreateUnlocalizedDebugDescription(error as! CFError) as String
#else
#if hasFeature(Embedded)
            // Embedded Swift cannot describe an error
            let unlocalizedError = "unknown error"
#else
            let unlocalizedError = String(describing: error)
#endif
#endif
#if canImport(os)
            Logger(bundleStringsLog).error("loctable failed to load for bundle: \(bundle.path): table: \(tableName): \(unlocalizedError)")
#endif
        }
    }
        
    /// The localization name of `directory`, or nil if its lproj name is not valid.
    private static func localizationName(of directory: borrowing BundleQueryTable.DirectoryEntry) -> String? {
        guard let localizationName = directory.localizationName else {
            // Content in the resources root rather than an lproj. Name it so caches keyed by localization have something to key on.
            return BundleInner.rootDirectoryLocalizationName
        }
        // A name which is somehow not valid UTF-8 cannot hold any localization, because localization names are strings.
        return try? String(copying: UTF8Span(validating: localizationName))
    }

    // _CFBundleFindFirstNonLoctableFilesForLocalizations
    private mutating func findFirstNonLoctableFilesForLocalizations(bundle: BundleInner, tableName: String, localizationNames: [String]) {
        // This is easy. The caller is asking for specific localizations, so we just look up the files and determine whether we use the loctable at all.
        // IGNORE the cachedResult in this case, as it only applies to the preferred localization.
        for name in localizationNames {
            let foundStrings = bundle.withEntry(name: tableName, type: ".strings", languageSearchList: .localized(name)) { basePath, directory, entry in
                stringsOrder = entry.order
                stringsLang = name
                stringsPath = entry.fileSystemRepresentation(at: basePath, relativeDirectory: directory.path)
                return true
            } ?? false
            
            let foundStringsDict = bundle.withEntry(name: tableName, type: ".stringsdict", languageSearchList: .localized(name)) { basePath, directory, entry in
                stringsDictOrder = entry.order
                stringsDictLang = name
                stringsDictPath = entry.fileSystemRepresentation(at: basePath, relativeDirectory: directory.path)
                return true
            } ?? false
            
            if foundStrings || foundStringsDict {
                // Both kinds are for this localization, even if only one of the files exists. The loctable can supply the other kind, and the cache records contents for a kind only if it has a localization.
                stringsLang = name
                stringsDictLang = name
                break
            }
        }
    }
    
    // _CFBundleFindLoctableContentsForLocalizationsIfNecessary
    private mutating func findLoctableContentsForLocalizationsIfNecessary(localizationNames: [String]) {
        guard stringsLang == nil && stringsDictLang == nil else {
            return
        }
        
        // TODO: can't use let because it consumes, can't use _borrowingMap because we reinitialize self
        if locTableData != nil {
            // We found no matching strings or stringsdict files for any of the provided localizations, so look for these localizations in the loctable (if present)
            if !localizationNames.isEmpty {
                for name in localizationNames {
                    let mostAppropriate = locTableData!.mostAppropriateDeviceAndPlatformSpecificVariants(for: name)
                    
                    if mostAppropriate.stringsVariant != nil || mostAppropriate.stringsDictVariant != nil {
                        // The requested localization is what we resolved to; the variants are the sub-tables to read inside the loctable.
                        stringsLang = name
                        loctableStringsLang = mostAppropriate.stringsVariant
                        stringsDictLang = name
                        loctableStringsDictLang = mostAppropriate.stringsDictVariant
                        
                        // Stop the search here, we found something
                        break
                    }
                }
            }
        }
        
        if stringsLang == nil && stringsDictLang == nil {
            // We found no matching localizations in the loctable either, so proceed with the first localization provided (lookup will fail and a lack of sources will cause bundle to use the default value)
            stringsLang = localizationNames.first
            stringsDictLang = localizationNames.first
        }
    }
        
    // _CFBundleResolveOverlaidLoctableAndNonLoctableSources
    private mutating func resolveOverlaidLoctableAndNonLoctableSources(bundle: BundleInner, tableName: String) {
        // It's rare, but possible, for a loctable to contain BOTH .strings and .stringsdict content, but a root that was installed has only one or the other. This ensures that we use the loctable for the data that it provides in addition to the one file that's on disk.
        // Or if both files exist, then we completely ignore the loctable.
        
        // TODO: can't use guard let because it consumes, can't use _borrowingMap because we reinitialize self
        // See force unwrap a few lines down
        if locTableData == nil {
            return
        }
        
        guard let languageToChoose = stringsLang ?? stringsDictLang else {
            return
        }

        let appropriate = locTableData!.mostAppropriateDeviceAndPlatformSpecificVariants(for: languageToChoose)
        
        // We may choose to use the loctable if we find a more appropriate language variant in it than the actual file on disk.
        let useLocTableForStrings: Bool
        if let stringsVariant = appropriate.stringsVariant {
            useLocTableForStrings = stringsOrder.map {
                // Is the loctable variant name more specific and appropriate for the current context than the .strings or .stringsdict file on disk?

                appropriate.stringsIsMoreSpecific(than: $0)
            } ?? true
            
            if useLocTableForStrings {
                // If we're using the loctable, then clear out the fileURL we aren't using, and record the variant to read inside the loctable. `stringsLang` stays as the localization we resolved to.
                // TODO: awaiting "Partial reinitialization of noncopyable values"
                self = StringsSource(tableName: tableName, localizationNames: localizationNames, stringsPath: nil, stringsOrder: nil, stringsLang: stringsLang, stringsData: stringsData, stringsDictPath: stringsDictPath, stringsDictOrder: stringsDictOrder, stringsDictLang: stringsDictLang, stringsDictData: stringsDictData, locTablePath: locTablePath, locTableData: locTableData, loctableStringsLang: loctableStringsLang, loctableStringsDictLang: loctableStringsDictLang, preferStringsDictContent: preferStringsDictContent, locTableIgnoredForPreferredLanguage: locTableIgnoredForPreferredLanguage, stringsFileState: stringsFileState)
                loctableStringsLang = stringsVariant
            }
        } else {
            useLocTableForStrings = false
        }

        let useLocTableForStringsDict: Bool
        if let stringsDictVariant = appropriate.stringsDictVariant {
            useLocTableForStringsDict = stringsDictOrder.map {
                appropriate.stringsDictIsMoreSpecific(than: $0)
            } ?? true
            
            if useLocTableForStringsDict {
                // If we're using the loctable, then clear out the fileURL we aren't using, and record the variant to read inside the loctable.
                self = StringsSource(tableName: tableName, localizationNames: localizationNames, stringsPath: stringsPath, stringsOrder: stringsOrder, stringsLang: stringsLang, stringsData: stringsData, stringsDictPath: nil, stringsDictOrder: nil, stringsDictLang: stringsDictLang, stringsDictData: stringsDictData, locTablePath: locTablePath, locTableData: locTableData, loctableStringsLang: loctableStringsLang, loctableStringsDictLang: loctableStringsDictLang, preferStringsDictContent: preferStringsDictContent, locTableIgnoredForPreferredLanguage: locTableIgnoredForPreferredLanguage, stringsFileState: stringsFileState)
                loctableStringsDictLang = stringsDictVariant
            }
        } else {
            useLocTableForStringsDict = false
        }

        if !useLocTableForStrings && !useLocTableForStringsDict {
            self = StringsSource(tableName: tableName, localizationNames: localizationNames, stringsPath: stringsPath, stringsOrder: stringsOrder, stringsLang: stringsLang, stringsData: stringsData, stringsDictPath: stringsDictPath, stringsDictOrder: stringsDictOrder, stringsDictLang: stringsDictLang, stringsDictData: stringsDictData, locTablePath: locTablePath /* we keep the path but nil out the data */, locTableData: nil, loctableStringsLang: loctableStringsLang, loctableStringsDictLang: loctableStringsDictLang, preferStringsDictContent: preferStringsDictContent, locTableIgnoredForPreferredLanguage: locTableIgnoredForPreferredLanguage, stringsFileState: stringsFileState)
        }
        
        if (stringsPath != nil && !useLocTableForStrings) || (stringsDictPath != nil && !useLocTableForStringsDict) {
            let lang = stringsLang ?? "nil"
#if canImport(os)
            Logger(bundleStringsLog).debug("loctable overridden by installed files. Bundle: \(bundle.path), table: \(tableName), language: \(lang)")
#endif
        }
    }
     
    // _CFBundleLoadNonLocTableData
    private mutating func loadNonLocTableData(bundle: BundleInner, tableName: String, cacheMapping: Bool, dataCache: inout StringsFileDataCache) {
        var cacheMapping = cacheMapping
        if bundle.unique {
            // Refuse to cache mappings for bundles that are unique and are therefore likely temporary.
            cacheMapping = false
        }

        switch stringsPath { case nil: break
        case let stringsPath?:
            if stringsData == nil {
                do {
                    // `cacheMapping` decides whether to map, which reads backwards but matches `_CFBundleLoadNonLocTableData`: it passes its own `cacheMapping` as the `attemptToMap` argument of `_CFBundleCreateMappedOrLoadedPlistData`.
                    stringsData = try StringsTableData(at: stringsPath, map: cacheMapping, dataCache: &dataCache, tableName: tableName)
                    stringsFileState = stringsData._borrowingMap { $0.data.data.isEmpty } == true ? .empty : .hasContent
                } catch {
                    stringsFileState = .unreadable
                    // Be sure to use unlocalized descriptions here, otherwise we will recursively enter Bundle
#if canImport(os)
                    Logger(bundleStringsLog).error("Unable to load .strings file: \(bundle.path) / \(tableName): \(unlocalizedDescription(of: error))")
#endif
                    // Continue on
                }
            }
        }

        switch stringsDictPath { case nil: break
        case let stringsDictPath?:
            if stringsDictData == nil {
                do {
                    stringsDictData = try StringsDictTableData(at: stringsDictPath, map: cacheMapping, dataCache: &dataCache, tableName: tableName)
                } catch {
#if canImport(os)
                    Logger(bundleStringsLog).error("Unable to load .stringsdict file: \(bundle.path) / \(tableName): \(unlocalizedDescription(of: error))")
#endif
                }
            }
        }
    }
        
    // _CFBundleDetermineDefaultLocalizationStringSources
    private mutating func determineDefaultLocalizationStringSources(bundle: BundleInner, tableName: String) {
        // Decode the provenance only from the loc table. No strings.
        // TODO: can't use let because it consumes, can't use _borrowingMap because we reinitialize self
        if locTableData != nil {
            let preferredLocs = bundle.languageSearchList
            var foundStrings = false
            var foundStringsDict = false
            var emitMappingData = false

            // We have a .loctable, but we may or may not have .strings/.stringsdict content. In either case, we need to identify which language is the highest priority for both .strings source and .stringsdict source, each of which could come from an actual file on disk, or a .loctable's language sub-table, depending on its provenance.
            
            // LocProvenance has an extra key that tells us whether an entire loctable has absolutely no .strings content or no .stringsdict content.
            let noLocTableProvenance = locTableData!.noneProvenance()
            let noLocTableLangHasStrings = noLocTableProvenance.strings
            let noLocTableLangHasStringsDict = noLocTableProvenance.stringsDict

            for lang in preferredLocs {
                // Parse the loctable data for the provenance of the current language's loctable content, but only if we know there's potential data to be found.
                let mostAppropriate = locTableData!.mostAppropriateDeviceAndPlatformSpecificVariants(for: lang)
                
                var foundStringsTableLoc = false
                var foundStringsDictTableLoc = false
                
                // First look for .stringsdict content in this language, either from a file, or from the .loctable.
                if !foundStringsDict {
                    bundle.withEntry(name: tableName, type: ".stringsdict", languageSearchList: .inBundle) { basePath, directory, entry in
                        foundStringsDictTableLoc = directory.localizationName != nil
                        
                        // If we have a strings dict split name, and it's "more specific" than the loctable, use it
                        let stringsDictWins = mostAppropriate.stringsDictIsLessOrSameSpecific(than: entry.order)
                        
                        let directoryHasLocalizationName = directory.localizationName?.contentsEqual(to: lang.utf8Span.span) ?? false
                        
                        if directoryHasLocalizationName && stringsDictWins {
                            foundStringsDict = true
                            self.stringsDictPath = entry.fileSystemRepresentation(at: basePath, relativeDirectory: directory.path)
                            self.stringsDictLang = lang
                        }
                    }
                    
                    if !foundStringsDict, let mostAppropriateStringsDictVariant = mostAppropriate.stringsDictVariant {
                        foundStringsDict = true
                        emitMappingData = true
                        // We found the stringsdict content in the loctable
                        stringsDictPath = nil
                        self.stringsDictLang = lang
                        self.loctableStringsDictLang = mostAppropriateStringsDictVariant
                    }
                }
                
                // Next look for .strings content in the same way.
                if !foundStrings {
                    bundle.withEntry(name: tableName, type: ".strings", languageSearchList: .inBundle) { basePath, directory, entry in
                        foundStringsTableLoc = directory.localizationName != nil
                        
                        // If we have a strings split name, and it's "more specific" than the loctable, use it
                        let stringsWins = mostAppropriate.stringsIsLessOrSameSpecific(than: entry.order)
                        
                        let directoryHasLang = directory.localizationName?.contentsEqual(to: lang.utf8Span.span) ?? false
                        
                        if directoryHasLang && stringsWins {
                            foundStrings = true
                            self.stringsPath = entry.fileSystemRepresentation(at: basePath, relativeDirectory: directory.path)
                            self.stringsLang = lang
                        }
                    }
                    
                    if !foundStrings, let mostAppropriateStringsVariant = mostAppropriate.stringsVariant {
                        foundStrings = true
                        emitMappingData = true
                        stringsPath = nil
                        self.stringsLang = lang
                        self.loctableStringsLang = mostAppropriateStringsVariant
                    }
                    
                    // If we found a higher-priority .strings content source, prefer it.
                    if foundStrings && !foundStringsDict {
                        self.preferStringsDictContent = false
                    }
                }
                
                // It's very common for a table to consist of only .strings files. These checks ensure that if we have already found .strings content, and there isn't ANY .stringsdict to find, we stop the enumeration.
                let noMoreStringsToLookFor = foundStrings || (noLocTableLangHasStrings && !foundStringsTableLoc)
                let noMoreStringsDictToLookFor = foundStringsDict || (noLocTableLangHasStringsDict && !foundStringsDictTableLoc)
                if noMoreStringsToLookFor && noMoreStringsDictToLookFor {
                    break
                }
            }
            
            if !emitMappingData {
#if canImport(os)
                Logger(bundleStringsLog).debug("loctable overridden by installed files. Bundle: \(bundle.path), table: \(tableName)")
#endif
                locTableIgnoredForPreferredLanguage = true
            }
        } else {
            // locTableData == nil
            bundle.withEntry(name: tableName, type: ".strings", languageSearchList: .inBundle) { basePath, directory, entry in
                guard let lang = Self.localizationName(of: directory) else {
                    return
                }
                stringsPath = entry.fileSystemRepresentation(at: basePath, relativeDirectory: directory.path)
                stringsOrder = entry.order
                stringsLang = lang
            }
            
            bundle.withEntry(name: tableName, type: ".stringsdict", languageSearchList: .inBundle) { basePath, directory, entry in
                guard let lang = Self.localizationName(of: directory) else {
                    return
                }
                stringsDictPath = entry.fileSystemRepresentation(at: basePath, relativeDirectory: directory.path)
                stringsDictOrder = entry.order
                stringsDictLang = lang
            }

            // Fast-path the external app/framework case where there is no .loctable.
            if let stringsLang = self.stringsLang, let stringsDictLang = self.stringsDictLang, stringsLang != stringsDictLang {
                // If the langauges are not the same, then determine which one to prioritize based on the preferred language index.
                // Note: the root localization name is never in the search list, so a source found in the resources root leaves the preference alone. Bundle instead treats "not in the list" as a better position than any real language.
                let langs = bundle.languageSearchList
                if let stringsIdx = langs.firstIndex(of: stringsLang), let stringsDictIdx = langs.firstIndex(of: stringsDictLang) {
                    if stringsIdx < stringsDictIdx {
                        self.preferStringsDictContent = false
                    }
                }
            }
        }
    }
    
    // MARK: -
    
    mutating func load(from bundle: BundleInner, tryMappingEvenIfNotCached: Bool, hasPreviouslyCachedResult: Bool, dataCache: inout StringsFileDataCache) {
        // If we're in the common path of loading the preferred localization for a long-living (e.g. not unique) bundle let's map the loctable, if possible, and cache it immortally so we can generate the tagged pointer strings.
        let cacheLoctableImmortally = !bundle.unique && localizationNames == nil
        loadLoctableData(bundle: bundle, tableName: tableName, hadPreviouslyCachedResult: hasPreviouslyCachedResult, cacheImmortally: cacheLoctableImmortally, tryMappingEvenIfNotCached: tryMappingEvenIfNotCached, languages: localizationNames, dataCache: &dataCache)

        if let localizationNames {
            findFirstNonLoctableFilesForLocalizations(bundle: bundle, tableName: tableName, localizationNames: localizationNames)
            findLoctableContentsForLocalizationsIfNecessary(localizationNames: localizationNames)
            resolveOverlaidLoctableAndNonLoctableSources(bundle: bundle, tableName: tableName)
            loadNonLocTableData(bundle: bundle, tableName: tableName, cacheMapping: false, dataCache: &dataCache)
        } else if stringsLang != nil || stringsDictLang != nil {
            // We've already calculated some results, just adopt it all.
            if locTableIgnoredForPreferredLanguage && locTableData != nil {
                locTableData = nil
            }

            // If we have a cached result, but no cached strings data, then we know mapping failed earlier. Read them in directly for this attempt only.
            loadNonLocTableData(bundle: bundle, tableName: tableName, cacheMapping: false, dataCache: &dataCache)
        } else {
            determineDefaultLocalizationStringSources(bundle: bundle, tableName: tableName)
            loadNonLocTableData(bundle: bundle, tableName: tableName, cacheMapping: true, dataCache: &dataCache)

            // After caching this result, we might need to clear out the loctable data if it was overridden.
            if locTableIgnoredForPreferredLanguage && locTableData != nil {
                locTableData = nil
            }
        }
    }
    
    consuming func cache(into cache: inout UniqueArray<StringsSource>) {
        // Prepare self for going into a cache, by clearing unmapped data (we do not want to bloat memory by keeping it around).
        if !stringsMapped {
            stringsData = nil
        }
        
        if !stringsDictMapped {
            stringsDictData = nil
        }
        
        if !locTableMapped {
            locTableData = nil
        }
        
        cache.insertSorted(self) { a, b in
            StringsSource.compare(a, b)
        }
    }
    
    func compare(tableName otherTableName: String, localizationNames otherLocalizationNames: [String]?) -> ComparisonResult {
        if tableName < otherTableName {
            return .orderedAscending
        } else if tableName > otherTableName {
            return .orderedDescending
        } else {
            switch (localizationNames, otherLocalizationNames) {
            case (nil, nil): return .orderedSame
            case (nil, _): return .orderedAscending
            case (_, nil): return .orderedDescending
            case (.some(let al), .some(let bl)):
                // This comparison turns somewhat expensive at this point
                // n.b. that two localizationNames that have the same entries but in a different order are not considered equal.
                if al.count < bl.count { return .orderedAscending }
                if al.count > bl.count { return .orderedDescending }
                
                // Same count... what about the contents
                for (a, b) in zip(al, bl) {
                    if a < b { return .orderedAscending }
                    if a > b { return .orderedDescending }
                    // else continue
                }
                
                // At this point they are the same
                return .orderedSame
            }
        }

    }
    
    static func compare(_ lhs: borrowing StringsSource, _ rhs: borrowing StringsSource) -> ComparisonResult {
        lhs.compare(tableName: rhs.tableName, localizationNames: rhs.localizationNames)
    }
}

/// A description of `error` that does not look up localized strings, so that logging an error from inside Bundle does not enter Bundle again.
fileprivate func unlocalizedDescription(of error: any Error) -> String {
#if FOUNDATION_FRAMEWORK
    (error as NSError)._unlocalizedDescription
#else
    String(describing: error)
#endif
}
