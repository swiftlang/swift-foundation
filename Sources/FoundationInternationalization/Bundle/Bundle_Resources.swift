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
#endif
#if canImport(os)
internal import os
#endif
#if targetEnvironment(exclaveKit)
// The dirent types are in an explicit submodule on ExclaveKit
internal import C.dirent
#endif

fileprivate let baseLProjFSRep = FileSystemRepresentation(copying: "Base.lproj")!
fileprivate let emptyFSRep = FileSystemRepresentation()
fileprivate let oldStyleResourcesFSRep = FileSystemRepresentation(copying: BundleVersion.oldStyleSupportFilesNonLocalizedResources.relativeResourcesDirectory)!

/// A map of many paths to the resources that they hold.
/// This is split out from an individual bundle because it is used for both bundle lookup and lookup of files in a loose directory "as if" it were a bundle.
extension BundleQueryTable {
    struct FileCache : ~Copyable, Sendable {
        let forceCompatibleApp: Bool
        var version: BundleVersion
        
        /// We use this to split the names of incoming searches and the entries we discover on disk.
        let productAndPlatform: ProductAndPlatform
        
        var cache: UniqueArray<DirectoryEntry>
        
        init(url: URL, base: borrowing FileSystemRepresentation, forceCompatibleApp: Bool, isMain: Bool) {
            
            productAndPlatform = ProductAndPlatform.current(forceCompatibleApp: forceCompatibleApp)
            
            self.forceCompatibleApp = forceCompatibleApp
            
            var cache = UniqueArray<DirectoryEntry>()
            
            // Fetch, and cache, the list of items at the base path. We do the search to determine our own version.
            let basePathEntries = cache.entries(base: base.contentsSpan, directory: Span(), lprojName: Span(), subdirectory: Span(), productAndPlatform: productAndPlatform)
            version = BundleVersion(url: url, basePathEntries: cache[basePathEntries].files)
            
            self.cache = cache
        }
        
        // MARK: - Search Entry Points
        
        mutating func resourcePath<T: ~Copyable>(base: borrowing FileSystemRepresentation, versionPath: borrowing FileSystemRepresentation, name: Span<UInt8>, subdirectory: Span<UInt8>, languageSearchList: BundleInner.LanguageSearchList, languages: borrowing UniqueArray<FileSystemRepresentation>, body: (_ directory: borrowing DirectoryEntry, _ entry: borrowing FileEntry) throws -> T?) rethrows -> T? {
            
            // Old-style support files get an additional lookup for 'non-localized resources'
            if version == .oldStyleSupportFiles {
                if let result = queryName(base: base, relativeResourcesDirectory: oldStyleResourcesFSRep.contentsSpan, languageSearchList: languageSearchList, languages: languages, name: name, subdirectory: subdirectory) {
                    return try body(cache[result.indexInCache], cache[result.indexInCache].files[result.indexInFiles])
                }
            }
            
            if let result = queryName(base: base, relativeResourcesDirectory: versionPath.contentsSpan, languageSearchList: languageSearchList, languages: languages, name: name, subdirectory: subdirectory) {
                return try body(cache[result.indexInCache], cache[result.indexInCache].files[result.indexInFiles])
            }
            
            // Old-style resource bundles get lookups at additional paths if the normal relative resource directory above does not return a result.
            if version == .oldStyleResources {
                if subdirectory.contentsEqual(to: BundleVersion.resourcesUTF8.span) {
                    // The subdirectory named the resources directory itself, so search it with no subdirectory.
                    if let result = queryName(base: base, relativeResourcesDirectory: versionPath.contentsSpan, languageSearchList: languageSearchList, languages: languages, name: name, subdirectory: Span()) {
                        return try body(cache[result.indexInCache], cache[result.indexInCache].files[result.indexInFiles])
                    }
                } else if subdirectory.count > BundleVersion.resourcesSlashUTF8.count && subdirectory.starts(with: BundleVersion.resourcesSlashUTF8.span) {
                    // The subdirectory starts in the resources directory. Search the resources directory with the rest of it.
                    let remainder = subdirectory.extracting(BundleVersion.resourcesSlashUTF8.count..<subdirectory.count)
                    // The caller checked the whole subdirectory from a deeper start, but this lookup starts in the resources directory itself.
                    if remainder.pathDepth(startingAt: BundleVersion.oldStyleResources.resourcesDirectoryDepth) >= 0, let result = queryName(base: base, relativeResourcesDirectory: versionPath.contentsSpan, languageSearchList: languageSearchList, languages: languages, name: name, subdirectory: remainder) {
                        return try body(cache[result.indexInCache], cache[result.indexInCache].files[result.indexInFiles])
                    }
                } else if subdirectory.pathDepth(startingAt: 0) >= 0 {
                    // Assume no resources directory. The lookup starts in the bundle itself, so unlike the lookups above it cannot go up with "..".
                    if let result = queryName(base: base, relativeResourcesDirectory: Span(), languageSearchList: languageSearchList, languages: languages, name: name, subdirectory: subdirectory) {
                        return try body(cache[result.indexInCache], cache[result.indexInCache].files[result.indexInFiles])
                    }
                }
            }
            
            return nil
        }
        
        mutating func resourcePathsByType<T>(base: borrowing FileSystemRepresentation, type: borrowing FileSystemRepresentation?, subdirectory: borrowing FileSystemRepresentation?, languageSearchList: BundleInner.LanguageSearchList, languages: borrowing UniqueArray<FileSystemRepresentation>, body: (_ directory: borrowing DirectoryEntry, _ entry: borrowing FileEntry, _ stop: inout Bool) -> T?) -> [T] {
            
            // A nil type is an oddball "all" search.
            
            var results: [T] = []
            let innerBody : (borrowing DirectoryEntry, borrowing FileEntry, inout Bool) -> Void = { directory, entry, stop in
                if let result = body(directory, entry, &stop) {
                    results.append(result)
                }
            }
                
            // Old-style support files get an additional lookup for 'non-localized resources'
            if version == .oldStyleSupportFiles {
                switch type {
                case .none:
                    queryAll(base: base, relativeResourcesDirectory: oldStyleResourcesFSRep, languageSearchList: languageSearchList, languages: languages, subdirectory: subdirectory, body: innerBody)
                case let type?:
                    queryType(base: base, relativeResourcesDirectory: oldStyleResourcesFSRep, languageSearchList: languageSearchList, languages: languages, type: type, subdirectory: subdirectory, body: innerBody)
                }
            }
            
            guard results.isEmpty else {
                return results
            }
            
            let fsResources = FileSystemRepresentation(copying: version.relativeResourcesDirectory)!
            switch type {
            case .none:
                queryAll(base: base, relativeResourcesDirectory: fsResources, languageSearchList: languageSearchList, languages: languages, subdirectory: subdirectory, body: innerBody)
            case let type?:
                queryType(base: base, relativeResourcesDirectory: fsResources, languageSearchList: languageSearchList, languages: languages, type: type, subdirectory: subdirectory, body: innerBody)
            }
            
            guard results.isEmpty else {
                return results
            }
            
            // Old-style resource bundles get lookups at additional paths if the normal relative resource directory above does not return a result.
            if version == .oldStyleResources {
                switch subdirectory {
                case let subdirectory? where (subdirectory.contentsEqual(to: BundleVersion.resourcesUTF8.span) || subdirectory.contentsEqual(to: BundleVersion.resourcesSlashUTF8.span)):
                    switch type {
                    case .none:
                        queryAll(base: base, relativeResourcesDirectory: fsResources, languageSearchList: languageSearchList, languages: languages, subdirectory: nil, body: innerBody)
                    case let type?:
                        queryType(base: base, relativeResourcesDirectory: fsResources, languageSearchList: languageSearchList, languages: languages, type: type, subdirectory: nil, body: innerBody)
                    }
                default:
                    // Assume no resources directory
                    switch type {
                    case .none:
                        queryAll(base: base, relativeResourcesDirectory: emptyFSRep, languageSearchList: languageSearchList, languages: languages, subdirectory: subdirectory, body: innerBody)
                    case let type?:
                        queryType(base: base, relativeResourcesDirectory: emptyFSRep, languageSearchList: languageSearchList, languages: languages, type: type, subdirectory: subdirectory, body: innerBody)
                    }
                }
            }
            
            return results
        }
        
        mutating func resourcePathsByPredicate<T>(base: borrowing FileSystemRepresentation, languageSearchList: BundleInner.LanguageSearchList, languages: borrowing UniqueArray<FileSystemRepresentation>, predicate: ((borrowing DirectoryEntry, borrowing FileEntry, inout Bool) -> Bool), body: (_ directory: borrowing DirectoryEntry, _ entry: borrowing FileEntry, _ stop: inout Bool) -> T?) -> [T] {
            
            var results: [T] = []
            
            // Old-style support files get an additional lookup for 'non-localized resources'
            if version == .oldStyleSupportFiles {
                queryPredicate(base: base, relativeResourcesDirectory: oldStyleResourcesFSRep, languageSearchList: languageSearchList, languages: languages, predicate: predicate) { directory, entry, stop in
                    if let result = body(directory, entry, &stop) {
                        results.append(result)
                    }
                }
            }
            
            guard results.isEmpty else {
                return results
            }
            
            let fsResources = FileSystemRepresentation(copying: version.relativeResourcesDirectory)!
            queryPredicate(base: base, relativeResourcesDirectory: fsResources, languageSearchList: languageSearchList, languages: languages, predicate: predicate) { directory, entry, stop in
                if let result = body(directory, entry, &stop) {
                    results.append(result)
                }
            }
            
            guard results.isEmpty else {
                return results
            }
            
            // Old-style resource bundles get lookups at additional paths if the normal relative resource directory above does not return a result.
            if version == .oldStyleResources {
                // Note: no subdirectory to check here unlike the other paths
                // Assume no resources directory
                queryPredicate(base: base, relativeResourcesDirectory: FileSystemRepresentation(), languageSearchList: languageSearchList, languages: languages, predicate: predicate) { directory, entry, stop in
                    if let result = body(directory, entry, &stop) {
                        results.append(result)
                    }
                }
            }
            
            return results
        }

        // MARK: - Search By All
        
        private func queryAllSearch(entries: Int, body: (borrowing DirectoryEntry, borrowing FileEntry, inout Bool) -> Void) -> Bool {
            var stop = false
            var done = false
            for i in 0..<cache[entries].files.count {
                body(cache[entries], cache[entries].files[i], &stop)
                // We've found enough files for the search - after we finish looping.
                done = true
                if stop {
                    // Caller requested stop
                    return true
                }
            }
            return done
        }
        
        private mutating func queryAll(base: borrowing FileSystemRepresentation, relativeResourcesDirectory: borrowing FileSystemRepresentation, languageSearchList: BundleInner.LanguageSearchList, languages: borrowing UniqueArray<FileSystemRepresentation>, subdirectory: borrowing FileSystemRepresentation?, body: (borrowing DirectoryEntry, borrowing FileEntry, inout Bool) -> Void) {
            // Base path
            let basePathEntries = entries(base: base, directory: relativeResourcesDirectory, lprojName: emptyFSRep, subdirectory: subdirectory)
            
            // For 'all' search, even if we are done (found entries at the unlocalized path), we continue searching for localized content below.
            let foundUnlocalizedContent = queryAllSearch(entries: basePathEntries, body: body)
            
            switch languageSearchList {
            case .unlocalized:
                return
            case .localized(let loc):
                // Search exactly one lproj, and not base
                guard var locFS = FileSystemRepresentation(copying: loc) else {
                    return
                }
                locFS.append(".lproj")
                let userLanguageEntries = entries(base: base, directory: relativeResourcesDirectory, lprojName: locFS, subdirectory: subdirectory)
                if queryAllSearch(entries: userLanguageEntries, body: body) { return }
            case .inBundle, .inDirectory:
                if !languages.isEmpty {
                    let userLanguageEntries = entries(base: base, directory: relativeResourcesDirectory, lprojName: languages[0], subdirectory: subdirectory)
                    if queryAllSearch(entries: userLanguageEntries, body: body) { return }
                }
                
                // If we have a result from the unlocalized content then we end here too
                if foundUnlocalizedContent {
                    return
                }
                
                // Base.lproj
                if languageSearchList.useBase {
                    let baseLProjEntries = entries(base: base, directory: relativeResourcesDirectory, lprojName: baseLProjFSRep, subdirectory: subdirectory)
                    if queryAllSearch(entries: baseLProjEntries, body: body) { return }
                }
                
                // Remaining languages, development language first
                guard languages.count > 1 else {
                    return
                }
                
                for i in 1..<languages.count {
                    let oneOtherLanguageEntries = entries(base: base, directory: relativeResourcesDirectory, lprojName: languages[i], subdirectory: subdirectory)
                    if queryAllSearch(entries: oneOtherLanguageEntries, body: body) { return }
                }
            }
        }
        
        // MARK: - Search By Type
        
        private func filesByTypeSearch(type: borrowing FileSystemRepresentation, directory: Int, isFirstLproj: Bool, addedTypes: inout Set<String>?, stop: inout Bool, body: (borrowing DirectoryEntry, borrowing FileEntry, inout Bool) -> Void) {
            // Someday we will figure out the purpose of the odd "addedTypes" parameter.
            
            // This is not the most efficient search, but this files by type path is extremely rare in practice.
            // If the incoming type has a `.` prefix, strip it so it matches the types we parse from the file names.
            let withoutDotStart = type.contentsSpan.starts(with: UInt8(ascii: ".")) ? 1 : 0
            guard let typeString = try? String(copying: UTF8Span(validating: type.contentsSpan.extracting(withoutDotStart..<type.contentsSpan.count))) else {
                return
            }
            
            for i in 0..<cache[directory].files.count {
                if let startType = cache[directory].files[i].startTypeString {
                    if isFirstLproj {
                        addedTypes?.insert(startType)
                    }

                    let alreadyInAddedTypes = addedTypes?.contains(startType) ?? false
                    if addedTypes == nil || !alreadyInAddedTypes || isFirstLproj {
                        if typeString == startType {
                            body(cache[directory], cache[directory].files[i], &stop)
                            if stop {
                                return
                            }
                        }
                    }
                }
                
                if let endType = cache[directory].files[i].endTypeString {
                    if isFirstLproj {
                        addedTypes?.insert(endType)
                    }
                    
                    let alreadyInAddedTypes = addedTypes?.contains(endType) ?? false
                    if addedTypes == nil || !alreadyInAddedTypes || isFirstLproj {
                        if typeString == endType {
                            body(cache[directory], cache[directory].files[i], &stop)
                            if stop {
                                return
                            }
                        }
                    }
                }
            }
        }
        
        private mutating func queryType(base: borrowing FileSystemRepresentation, relativeResourcesDirectory: borrowing FileSystemRepresentation, languageSearchList: BundleInner.LanguageSearchList, languages: borrowing UniqueArray<FileSystemRepresentation>, type: borrowing FileSystemRepresentation, subdirectory: borrowing FileSystemRepresentation?, body: (borrowing DirectoryEntry, borrowing FileEntry, inout Bool) -> Void) {
            // A set of types which have been added to filesByType or nil if we don't want to populate that for some reason
            // TODO: For now we have to copy out the data into a CoW type because otherwise we can't store it in the Set. Fortunately this path is not super common.
            var addedTypes: Set<String>?
            var stop = false
            
            // isFirstLproj is:
            // list of entries 0: false (not localized)
            // list of entries 1: true (first lproj)
            // list of entries 2: true (base.lproj)
            // list of entries 3..: false (other languages)
            
            let basePathEntries = entries(base: base, directory: relativeResourcesDirectory, lprojName: emptyFSRep, subdirectory: subdirectory)
            filesByTypeSearch(type: type, directory: basePathEntries, isFirstLproj: false, addedTypes: &addedTypes, stop: &stop, body: body)
            
            if stop { return }
            
            switch languageSearchList {
            case .unlocalized:
                return
            case .localized(let loc):
                guard var locFS = FileSystemRepresentation(copying: loc) else {
                    return
                }
                locFS.append(".lproj")
                let userLanguageEntries = entries(base: base, directory: relativeResourcesDirectory, lprojName: locFS, subdirectory: subdirectory)
                filesByTypeSearch(type: type, directory: userLanguageEntries, isFirstLproj: true, addedTypes: &addedTypes, stop: &stop, body: body)
            case .inBundle, .inDirectory:
                // added types is:
                // list of entries 0: nil
                // list of entries 1..: initialized
                addedTypes = .init()
                
                if !languages.isEmpty {
                    let userLanguageEntries = entries(base: base, directory: relativeResourcesDirectory, lprojName: languages[0], subdirectory: subdirectory)
                    filesByTypeSearch(type: type, directory: userLanguageEntries, isFirstLproj: true, addedTypes: &addedTypes, stop: &stop, body: body)
                }
                
                if stop { return }
                
                if languageSearchList.useBase {
                    let baseLProjEntries = entries(base: base, directory: relativeResourcesDirectory, lprojName: baseLProjFSRep, subdirectory: subdirectory)
                    filesByTypeSearch(type: type, directory: baseLProjEntries, isFirstLproj: true, addedTypes: &addedTypes, stop: &stop, body: body)
                    
                    if stop { return }
                }
                
                guard languages.count > 1 else {
                    return
                }
                
                // Remaining languages, development language first
                for i in 1..<languages.count {
                    let oneOtherLanguageEntries = entries(base: base, directory: relativeResourcesDirectory, lprojName: languages[i], subdirectory: subdirectory)
                    filesByTypeSearch(type: type, directory: oneOtherLanguageEntries, isFirstLproj: false, addedTypes: &addedTypes, stop: &stop, body: body)
                    
                    if stop { return }
                }
            }
        }
        
        // MARK: - Search By Predicate
        
        private mutating func queryPredicate(base: borrowing FileSystemRepresentation, relativeResourcesDirectory: borrowing FileSystemRepresentation, languageSearchList: BundleInner.LanguageSearchList, languages: borrowing UniqueArray<FileSystemRepresentation>, predicate: ((borrowing DirectoryEntry, borrowing FileEntry, inout Bool) -> Bool), body: (borrowing DirectoryEntry, borrowing FileEntry, inout Bool) -> Void) {
            
            // Resources directory
            // --
            
            let basePathEntries = entries(base: base, directory: relativeResourcesDirectory, lprojName: emptyFSRep, subdirectory: FileSystemRepresentation())
            for i in 0..<cache[basePathEntries].files.count {
                var stop = false
                if predicate(cache[basePathEntries], cache[basePathEntries].files[i], &stop) {
                    body(cache[basePathEntries], cache[basePathEntries].files[i], &stop)
                    if stop {
                        return
                    }
                }
            }
            
            switch languageSearchList {
            case .unlocalized:
                return
            case .localized(let loc):
                guard var locFS = FileSystemRepresentation(copying: loc) else {
                    return
                }
                locFS.append(".lproj")
                let userChosenLanguageEntries = entries(base: base, directory: relativeResourcesDirectory, lprojName: locFS, subdirectory: FileSystemRepresentation())
                for i in 0..<cache[userChosenLanguageEntries].files.count {
                    var stop = false
                    if predicate(cache[userChosenLanguageEntries], cache[userChosenLanguageEntries].files[i], &stop) {
                        body(cache[userChosenLanguageEntries], cache[userChosenLanguageEntries].files[i], &stop)
                        if stop {
                            return
                        }
                    }
                }
            case .inBundle, .inDirectory:
                // TODO: We don't search Base.lproj here (for predicate), unlike the others. Is that correct?
                // if we change this, make sure to skip Base.lproj for an empty language list
                
                // Search languages, user chosen language first
                for i in 0..<languages.count {
                    let userChosenLanguageEntries = entries(base: base, directory: relativeResourcesDirectory, lprojName: languages[i], subdirectory: FileSystemRepresentation())
                    for i in 0..<cache[userChosenLanguageEntries].files.count {
                        var stop = false
                        if predicate(cache[userChosenLanguageEntries], cache[userChosenLanguageEntries].files[i], &stop) {
                            body(cache[userChosenLanguageEntries], cache[userChosenLanguageEntries].files[i], &stop)
                            if stop {
                                return
                            }
                        }
                    }
                }
            }
        }
        
        // MARK: - Search By Name
        
        /// Inner function to search a particular directory for a name.
        private func filesByNameSearch(directory: Int, name: Span<UInt8>, split: SplitFileName) -> Int? {
            // For the first search, we compare the input (assumed to be a base name only, no product/platform), with the no product/platform name in the list. That is how the list of files is sorted.
            // If there are more than one entries in the search list for the base name, they are sorted so the most preferred one is first - and that is what we will find with this binary search algorithm.
            let found = cache[directory].files.binarySearchLeftmost(for: name) { entry, name in
                entry.withNoProductOrPlatform { entryNoProductNoPlatform in
                    FileSystemRepresentation.compare(entryNoProductNoPlatform, name)
                }
            }
            
            // Common case. I searched for a file named "x" and found it as a file named "x".
            // Or, I searched for a file named "x" and found it as a file named "x-prod~plat", by searching for the base name.
            if let found {
                return found
            }
            
            // If we didn't find it, perhaps the search was for the full name of the file. We only search by base name, because that's how the search list is sorted.
            // In order to find the full name, we have to split the search entry into product/platform, get the base name from that, and compare it to each entry.
            guard split.hasProduct || split.hasPlatform else {
                return nil
            }
            
            let foundWithBaseNameOfSearchInput = cache[directory].files.binarySearchLeftmost(for: name) { entry, name in
                entry.withNoProductOrPlatform { entryNoProductNoPlatform in
                    split.withNoProductOrPlatform(in: name) { searchNoProductNoPlatform in
                        FileSystemRepresentation.compare(entryNoProductNoPlatform, searchNoProductNoPlatform)
                    }
                }
            }
            
            if var foundWithBaseNameOfSearchInput {
                // We found the base name version of the input. Now compare the full name of that entry to the search.
                // This var is the index of the *first* possible match (due to the sorting). Others may exist next to it, but only until we hit the end of the list or the base name no longer matches.
                // In short, are walking through the list of duplicate base names until we find a matching _full_ name (or we run off the end of matching base names).
                while true {
                    // should be
                    if cache.span[directory].files.span[foundWithBaseNameOfSearchInput].fileName.contentsEqual(to: name) {
                        // Found an exact match
                        return foundWithBaseNameOfSearchInput
                    }
                    
                    // Look at the *base* name of the next value. If it's the same as the base name of the search, continue on to compare its full file name on the next loop.
                    // Otherwise, we are out of potential matches.
                    
                    foundWithBaseNameOfSearchInput += 1
                    guard foundWithBaseNameOfSearchInput < cache[directory].files.count else {
                        return nil
                    }
                    
                    let comparedWithBaseName = cache[directory].files[foundWithBaseNameOfSearchInput].withNoProductOrPlatform { entryNoProductNoPlatform in
                        split.withNoProductOrPlatform(in: name) { searchNoProductNoPlatform in
                            entryNoProductNoPlatform.contentsEqual(to: searchNoProductNoPlatform)
                        }
                    }
                    
                    if !comparedWithBaseName {
                        // This is a different base name. Bail.
                        return nil
                    }
                }
                
                // Ran off the end of the list
                return nil
            }
            
            // No match for the base name of the search at all
            return nil
        }
        
        private struct QueryNameResult {
            let indexInCache: Int
            let indexInFiles: Int
        }
        
        private mutating func queryName(base: borrowing FileSystemRepresentation, relativeResourcesDirectory: Span<UInt8>, languageSearchList: BundleInner.LanguageSearchList, languages: borrowing UniqueArray<FileSystemRepresentation>, name: Span<UInt8>, subdirectory: Span<UInt8>) -> QueryNameResult? {
            
            let split = SplitFileName(name: name, productAndPlatform: productAndPlatform)
            
            // Resources directory
            // --
            
            let basePathEntries = entries(base: base, directory: relativeResourcesDirectory, lprojName: Span(), subdirectory: subdirectory)
            if let found = filesByNameSearch(directory: basePathEntries, name: name, split: split) {
                return QueryNameResult(indexInCache: basePathEntries, indexInFiles: found)
            }
            
            switch languageSearchList {
            case .unlocalized:
                return nil
            case .localized(let loc):
                guard var locFS = FileSystemRepresentation(copying: loc) else {
                    return nil
                }
                locFS.append(".lproj")
                let userChosenLanguageEntries = entries(base: base, directory: relativeResourcesDirectory, lprojName: locFS.contentsSpan, subdirectory: subdirectory)
                if let found = filesByNameSearch(directory: userChosenLanguageEntries, name: name, split: split) {
                    return QueryNameResult(indexInCache: userChosenLanguageEntries, indexInFiles: found)
                }
                return nil
            case .inBundle, .inDirectory:
                // User's preferred language directory (lproj)
                // --
                
                if !languages.isEmpty {
                    let userChosenLanguageEntries = entries(base: base, directory: relativeResourcesDirectory, lprojName: languages[0].contentsSpan, subdirectory: subdirectory)
                    if let found = filesByNameSearch(directory: userChosenLanguageEntries, name: name, split: split) {
                        return QueryNameResult(indexInCache: userChosenLanguageEntries, indexInFiles: found)
                    }
                }
                
                // Base.lproj directory
                // --
                if languageSearchList.useBase {
                    let baseLProjEntries = entries(base: base, directory: relativeResourcesDirectory, lprojName: baseLProjFSRep.contentsSpan, subdirectory: subdirectory)
                    if let found = filesByNameSearch(directory: baseLProjEntries, name: name, split: split) {
                        return QueryNameResult(indexInCache: baseLProjEntries, indexInFiles: found)
                    }
                }
                
                // Remaining languages, development language first
                guard languages.count > 1 else {
                    return nil
                }
                
                for i in 1..<languages.count {
                    let oneLProjEntries = entries(base: base, directory: relativeResourcesDirectory, lprojName: languages[i].contentsSpan, subdirectory: subdirectory)
                    if let found = filesByNameSearch(directory: oneLProjEntries, name: name, split: split) {
                        return QueryNameResult(indexInCache: oneLProjEntries, indexInFiles: found)
                    }
                }
                
                return nil
            }
        }
        
        private mutating func queryName(base: borrowing FileSystemRepresentation, relativeResourcesDirectory: borrowing FileSystemRepresentation, languageSearchList: BundleInner.LanguageSearchList, languages: borrowing UniqueArray<FileSystemRepresentation>, name: borrowing FileSystemRepresentation, subdirectory: borrowing FileSystemRepresentation?) -> QueryNameResult? {
            
            let split = SplitFileName(name: name.contentsSpan, productAndPlatform: productAndPlatform)
            
            // Resources directory
            // --
            
            let basePathEntries = entries(base: base, directory: relativeResourcesDirectory, lprojName: emptyFSRep, subdirectory: subdirectory)
            if let found = filesByNameSearch(directory: basePathEntries, name: name.contentsSpan, split: split) {
                return QueryNameResult(indexInCache: basePathEntries, indexInFiles: found)
            }
            
            switch languageSearchList {
            case .unlocalized:
                return nil
            case .localized(let loc):
                guard var locFS = FileSystemRepresentation(copying: loc) else {
                    return nil
                }
                locFS.append(".lproj")
                let userChosenLanguageEntries = entries(base: base, directory: relativeResourcesDirectory, lprojName: locFS, subdirectory: subdirectory)
                if let found = filesByNameSearch(directory: userChosenLanguageEntries, name: name.contentsSpan, split: split) {
                    return QueryNameResult(indexInCache: userChosenLanguageEntries, indexInFiles: found)
                }
                return nil
            case .inBundle, .inDirectory:
                // User's preferred language directory (lproj)
                // --
                
                if !languages.isEmpty {
                    let userChosenLanguageEntries = entries(base: base, directory: relativeResourcesDirectory, lprojName: languages[0], subdirectory: subdirectory)
                    if let found = filesByNameSearch(directory: userChosenLanguageEntries, name: name.contentsSpan, split: split) {
                        return QueryNameResult(indexInCache: userChosenLanguageEntries, indexInFiles: found)
                    }
                }
                
                // Base.lproj directory
                // --
                if languageSearchList.useBase {
                    let baseLProjEntries = entries(base: base, directory: relativeResourcesDirectory, lprojName: baseLProjFSRep, subdirectory: subdirectory)
                    if let found = filesByNameSearch(directory: baseLProjEntries, name: name.contentsSpan, split: split) {
                        return QueryNameResult(indexInCache: baseLProjEntries, indexInFiles: found)
                    }
                }
                
                // Remaining languages, development language first
                guard languages.count > 1 else {
                    return nil
                }
                
                for i in 1..<languages.count {
                    let oneLProjEntries = entries(base: base, directory: relativeResourcesDirectory, lprojName: languages[i], subdirectory: subdirectory)
                    if let found = filesByNameSearch(directory: oneLProjEntries, name: name.contentsSpan, split: split) {
                        return QueryNameResult(indexInCache: oneLProjEntries, indexInFiles: found)
                    }
                }
                
                return nil
            }
        }
        
        // MARK: - Info Plist
                
        mutating func infoPlists(at base: borrowing FileSystemRepresentation, relativeInfoPlistDirectory: borrowing FileSystemRepresentation) -> InfoPlists {
            let infoPlistDirectoryEntries = cache.entries(base: base.contentsSpan, directory: relativeInfoPlistDirectory.contentsSpan, lprojName: Span(), subdirectory: Span(), productAndPlatform: productAndPlatform)
            
            var localInfoPlistEntry: FileEntry?
            
#if (os(macOS) || os(iOS)) && !targetEnvironment(exclaveKit)
            var platformInfoPlistEntry: FileEntry?
#endif
            // Look inside this directory for the platform-specific and global Info.plist
            // For compatibility reasons, we support case-insensitive versions of Info.plist. That means that we must do a search of all the file names in the directory so we can compare. Otherwise, perhaps a couple of stats would be more efficient than the readdir.
            for i in 0..<cache[infoPlistDirectoryEntries].files.count {
                // Only do the platform check on platforms where the string is different than the normal one
#if (os(macOS) || os(iOS)) && !targetEnvironment(exclaveKit)
#if os(macOS)
                let platformInfoPlistName = "Info-macos.plist"
#elseif os(iOS)
                let platformInfoPlistName = "Info-iphoneos.plist"
#endif
                
                // TODO: PERF: Look for normal-case first, then fallback to this search
                if platformInfoPlistEntry == nil && cache[infoPlistDirectoryEntries].files[i].fileNameByteCount == platformInfoPlistName.count {
                    let fileNameString = cache[infoPlistDirectoryEntries].files[i].fileNameString
                    if fileNameString?.compare(platformInfoPlistName, options: [.caseInsensitive, .anchored]) == .orderedSame {
                        platformInfoPlistEntry = cache[infoPlistDirectoryEntries].files[i].copy()
                    }
                }
#endif
                
                if localInfoPlistEntry == nil && cache.span[infoPlistDirectoryEntries].files.span[i].fileName.count == "Info.plist".count {
                    let fileNameString = cache[infoPlistDirectoryEntries].files[i].fileNameString
                    if fileNameString?.lowercased() == "info.plist" {
                        localInfoPlistEntry = cache[infoPlistDirectoryEntries].files[i].copy()
                    }
                }
                
#if (os(macOS) || os(iOS)) && !targetEnvironment(exclaveKit)
                // If by some chance we have both URLs, just bail early (or just the localInfoPlistURL on platforms that have no platform-specific name)
                if localInfoPlistEntry != nil && platformInfoPlistEntry != nil {
                    break
                }
#else
                if localInfoPlistEntry != nil {
                    break
                }
#endif
            }
            
#if (os(macOS) || os(iOS)) && !targetEnvironment(exclaveKit)
            var result = InfoPlists(localInfoPlistEntry: localInfoPlistEntry, platformInfoPlistEntry: platformInfoPlistEntry)
#else
            var result = InfoPlists(localInfoPlistEntry: localInfoPlistEntry, platformInfoPlistEntry: nil)
#endif
            
            // TODO: PERF: For some reason, need a copy here
            result.relativeInfoPlistDirectory = relativeInfoPlistDirectory.copy()
            
            return result
        }
        
        // MARK: - Borrowing Access to Cache
        
        mutating func entries(
            base: borrowing FileSystemRepresentation,
            directory: borrowing FileSystemRepresentation,
            lprojName: borrowing FileSystemRepresentation,
            subdirectory: borrowing FileSystemRepresentation?
        ) -> Int {
            switch subdirectory {
            case .none:
                cache.entries(base: base.contentsSpan, directory: directory.contentsSpan, lprojName: lprojName.contentsSpan, subdirectory: Span(), productAndPlatform: productAndPlatform)
            case let subdirectory?:
                cache.entries(base: base.contentsSpan, directory: directory.contentsSpan, lprojName: lprojName.contentsSpan, subdirectory: subdirectory.contentsSpan, productAndPlatform: productAndPlatform)
            }
        }
        
        mutating func entries(
            base: borrowing FileSystemRepresentation,
            directory: Span<UInt8>,
            lprojName: Span<UInt8>,
            subdirectory: Span<UInt8>
        ) -> Int {
            cache.entries(base: base.contentsSpan, directory: directory, lprojName: lprojName, subdirectory: subdirectory, productAndPlatform: productAndPlatform)
        }
    }
}

extension BundleQueryTable {
    struct InfoPlists : ~Copyable {
        var relativeInfoPlistDirectory: FileSystemRepresentation?
        var localInfoPlistEntry: FileEntry?
        var platformInfoPlistEntry: FileEntry?
        
        func withEntry<T: ~Copyable>(_ body: (borrowing FileSystemRepresentation, borrowing FileEntry) -> T?) -> T? {
            relativeInfoPlistDirectory.__borrowingFlatMap { relativeInfoPlistDirectory in
                let result: T? = platformInfoPlistEntry.__borrowingFlatMap {
                    body(relativeInfoPlistDirectory, $0)
                }
                
                if let result {
                    return result
                }
                
                return localInfoPlistEntry.__borrowingFlatMap {
                    body(relativeInfoPlistDirectory, $0)
                }
            }
        }
    }
}

// MARK: - Bundle Query Table

/// Wraps a BundleQueryTable with cached values.
/// This avoids overlapping access when the query table needs to be mutated. This struct caches some values, and, based on the input to the search, passes them along to the inner query table when searching.
struct BundleQueryTable : ~Copyable, Sendable {
    let url: URL

    private var queryTable: FileCache
    
    // Cache these values outside of the query table to avoid overlapping exclusive access during mutation.
    private let emptyLanguages = UniqueArray<FileSystemRepresentation>()
    private var versionPath: FileSystemRepresentation
    private var resourcesDirectoryDepth: Int
    private let basePath: FileSystemRepresentation
    
    // Ideally we could set this in init, but it causes a recursive lock issue when CFPrefs calls back into bundle. We need the user's preferred languages in order to calculate this.
    private var languagesInBundle: UniqueArray<FileSystemRepresentation>!
    private var languagesInDirectory: UniqueArray<FileSystemRepresentation>!
    
    /// All the lproj directories at the root of the resources in the table.
    private var _lprojDirectories: [String]?

    /// Cached list of languages to use, taking only the directory contents into account.
    private var _languageSearchListInDirectory: [String]?
    
    /// Cached list of localizations the bundle will use, including development region, content from Info.plist, or content from XPC if present.
    private var _bundleLocalizations: [String]?
    
    /// Cached list of languages to use, taking the directory contents and Bundle-specific behaviors into account.
    private var _languageSearchListInBundle: [String]?

    // Info dictionary content. It can be reset by the 'invalidate cache' function but is otherwise immutable. This value may not be nil; NSBundle.h declares it as nullable, but the CFBundleGetInfoDictionary API will always return a result.
    var infoDictionary: InfoDictionary
    let foundInfoDictionary: Bool
    let isMain: Bool

    init?(url: URL, forceCompatibleApp: Bool, isMain: Bool, filteredKeyPaths: Set<InfoPlistKeyPath>? = nil) {
        self.url = url
        self.isMain = isMain
        guard let basePath = FileSystemRepresentation(copying: url) else {
#if canImport(os)
            Logger(bundleResourceLog).error("init(path:) failed because the resolved path is not representable \(url, privacy: .private)")
#endif
            return nil
        }
        
        let queryTable = FileCache(url: url, base: basePath, forceCompatibleApp: forceCompatibleApp, isMain: isMain)
        
        self.queryTable = queryTable
        self.basePath = basePath
        
        versionPath = FileSystemRepresentation(copying: self.queryTable.version.relativeResourcesDirectory)!
        resourcesDirectoryDepth = self.queryTable.version.resourcesDirectoryDepth
        
        // We may not have a localized info dictionary, but we always have at least an empty info dictionary.
        // We're going to search for two files here - Info.plist and Info-macos.plist (platform specific). The platform-specific one takes precedence.
        // First, construct the path to the directory we'll search by using the passed in path as a base
        guard let relativeInfoPlistDirectoryString = self.queryTable.version.relativeInfoPlistDirectory(at: url),
              let relativeInfoPlistDirectory = FileSystemRepresentation(copying: relativeInfoPlistDirectoryString) else {
            infoDictionary = InfoDictionary()
            foundInfoDictionary = false
            return
        }
        
        let infoPlists = self.queryTable.infoPlists(at: self.basePath, relativeInfoPlistDirectory: relativeInfoPlistDirectory)
        
        if let info = InfoDictionary(at: infoPlists, base: url, filteredKeyPaths: filteredKeyPaths, forceCompatibleApp: forceCompatibleApp) {
            infoDictionary = info
            foundInfoDictionary = true
        } else {
            infoDictionary = InfoDictionary()
            foundInfoDictionary = false
        }
    }
    
    private mutating func ensureCache(for languageSearchList: BundleInner.LanguageSearchList) {
        switch languageSearchList {
        case .inBundle:
            if languagesInBundle == nil {
                let languagesInBundle = languageSearchListInBundle(considerMain: true)
                self.languagesInBundle = Self.fileSystemRepresentationsForLanguages(languagesInBundle)
            }
        case .inDirectory:
            // Ensure that we have cached languagesInDirectory
            if languagesInDirectory == nil {
                let languagesInDirectory = languageSearchListInDirectory()
                self.languagesInDirectory = Self.fileSystemRepresentationsForLanguages(languagesInDirectory)
            }
        case .unlocalized, .localized(_):
            break
        }
    }
    
    // MARK: - Search Entry Points
    
    /// Search for a single (named) result in the query table.
    mutating func withEntryByName<T>(name: String, type: String?, subdirectory: String?, languageSearchList: BundleInner.LanguageSearchList, body: (borrowing FileSystemRepresentation, borrowing BundleQueryTable.DirectoryEntry, borrowing FileEntry) throws -> T?) rethrows -> T? {
        
        ensureCache(for: languageSearchList)
        
        let result = try BundleQueryTable.withNormalizedNameAndSubdirectory(name: name, type: type, subdirectory: subdirectory, resourcesDirectoryDepth: resourcesDirectoryDepth) { nameSpan, subdirectorySpan -> T? in
            switch languageSearchList {
            case .inBundle:
                try queryTable.resourcePath(base: basePath, versionPath: versionPath, name: nameSpan, subdirectory: subdirectorySpan, languageSearchList: languageSearchList, languages: languagesInBundle) { directory, entry in
                    try body(basePath, directory, entry)
                }
            case .inDirectory:
                try queryTable.resourcePath(base: basePath, versionPath: versionPath, name: nameSpan, subdirectory: subdirectorySpan, languageSearchList: languageSearchList, languages: languagesInDirectory) { directory, entry in
                    try body(basePath, directory, entry)
                }
            case .unlocalized, .localized(_):
                // Either of these, use the empty languages list
                try queryTable.resourcePath(base: basePath, versionPath: versionPath, name: nameSpan, subdirectory: subdirectorySpan, languageSearchList: languageSearchList, languages: emptyLanguages) { directory, entry in
                    try body(basePath, directory, entry)
                }
            }
        }
                
        if let result { return result } else { return nil }
    }
    
    /// Search for a list of results in the query table. This covers type-only searches, predicate searches, and the oddball no-name, no-type search ("all"). These searches are not quite as efficient as searching by name, but they are also pretty uncommon.
    mutating func entriesByType<T>(_ type: borrowing FileSystemRepresentation?, subdirectory: borrowing FileSystemRepresentation?, languageSearchList: BundleInner.LanguageSearchList, body: (borrowing FileSystemRepresentation, borrowing BundleQueryTable.DirectoryEntry, borrowing BundleQueryTable.FileEntry, inout Bool) -> T?) -> [T] {
        switch subdirectory {
        case .none: break
        case let subdirectory?:
            if subdirectory.contentsSpan.containsPathEscape(startingAt: 0) {
                return []
            }
        }
        
        ensureCache(for: languageSearchList)

        switch languageSearchList {
        case .inBundle:
            return queryTable.resourcePathsByType(base: basePath, type: type, subdirectory: subdirectory, languageSearchList: languageSearchList, languages: languagesInBundle) { directory, file, stop in
                body(basePath, directory, file, &stop)
            }
        case .inDirectory:
            return queryTable.resourcePathsByType(base: basePath, type: type, subdirectory: subdirectory, languageSearchList: languageSearchList, languages: languagesInDirectory) { directory, file, stop in
                body(basePath, directory, file, &stop)
            }
        case .unlocalized, .localized(_):
            return queryTable.resourcePathsByType(base: basePath, type: type, subdirectory: subdirectory, languageSearchList: languageSearchList, languages: emptyLanguages) { directory, file, stop in
                body(basePath, directory, file, &stop)
            }
        }
    }

    /// Search for a list of results in the query table. This covers type-only searches, predicate searches, and the oddball no-name, no-type search ("all"). These searches are not quite as efficient as searching by name, but they are also pretty uncommon.
    mutating func entriesByPredicate<T>(_ predicate: ((borrowing DirectoryEntry, borrowing FileEntry, inout Bool) -> Bool), languageSearchList: BundleInner.LanguageSearchList, body: (borrowing FileSystemRepresentation, borrowing BundleQueryTable.DirectoryEntry, borrowing BundleQueryTable.FileEntry, inout Bool) -> T?) -> [T] {
        
        ensureCache(for: languageSearchList)

        switch languageSearchList {
        case .inBundle:
            return queryTable.resourcePathsByPredicate(base: basePath, languageSearchList: languageSearchList, languages: languagesInBundle, predicate: predicate) { directory, file, stop in
                body(basePath, directory, file, &stop)
            }
        case .inDirectory:
            return queryTable.resourcePathsByPredicate(base: basePath, languageSearchList: languageSearchList, languages: languagesInDirectory, predicate: predicate) { directory, file, stop in
                body(basePath, directory, file, &stop)
            }
        case .unlocalized, .localized(_):
            return queryTable.resourcePathsByPredicate(base: basePath, languageSearchList: languageSearchList, languages: emptyLanguages, predicate: predicate) { directory, file, stop in
                body(basePath, directory, file, &stop)
            }
        }
    }

    
    // MARK: - LProj Directories
    
    /// Get a list of lproj directories for the resource directory. Does not include any predefined localizations from an Info.plist. This function does make any attempt to localize or canonicalize the results.
    mutating func lprojDirectories() -> [String] {
        // _CFBundleCopyLProjDirectoriesForURL
        if let _lprojDirectories {
            return _lprojDirectories
        }
        
        let lprojEntries = queryTable.entries(base: basePath, directory: versionPath, lprojName: emptyFSRep, subdirectory: nil)
        
        let lprojStrings = queryTable.cache[lprojEntries].files.compactMap { entry -> String? in
            // The kind of entry does not matter here. A symbolic link to a directory, a link that points nowhere, and a plain file all count, the same as a directory.
            guard let endType = entry.endType else {
                return nil
            }
            
            guard endType.count == 5, endType[0] == UInt8(ascii: "l"), endType[1] == UInt8(ascii: "p"), endType[2] == UInt8(ascii: "r"), endType[3] == UInt8(ascii: "o"), endType[4] == UInt8(ascii: "j") else {
                return nil
            }
            
            // We need to return the part of the name without the suffix. A name that is only the suffix does not name a localization.
            guard !entry.stem.isEmpty, let lproj = try? UTF8Span(validating: entry.stem) else {
                return nil
            }
            
            return String(copying: lproj)
        }
        
        _lprojDirectories = lprojStrings
        return lprojStrings
    }

    // MARK: - Localization search list
    private static let languageSearchListInfoDictionaryKeys: Set<String> = {
        Set(["CFBundleDevelopmentRegion", "CFBundleLocalizations", "_CFBundleUseAppleLocalizations"])
    }()
    
    // This is the funnel point for looking up languages for a particular directory. The order reflects the main bundle's supported languages.
    // Note: Distinct from languageSearchListInBundle, which takes into account other factors that are bundle-specific - like Info.plist content.
    mutating func languageSearchListInDirectory() -> [String] {
        // _CFBundleCopyLanguageSearchListInDirectory
#if targetEnvironment(exclaveKit)
        // ExclaveKit has no localization, so there are no localizations to search
        return []
#else
        if let languageSearchList = _languageSearchListInDirectory {
            return languageSearchList
        }
        
        let devLang = infoDictionary.developmentRegion
        let predefinedLocalizations = infoDictionary.predefinedAndAppleLocalizations
        let useAppleLocalizations = infoDictionary.useAppleLocalizations
        
        let localizationsInPath = lprojDirectories()
        
        let localizationsInDirectory : [String] = if let predefinedLocalizations, !localizationsInPath.isEmpty {
            predefinedLocalizations + localizationsInPath
        } else if let predefinedLocalizations {
            predefinedLocalizations
        } else {
            localizationsInPath
        }
        
        let userLanguages = BundleCache.cache.bundleUserLanguages
        
        var result = BundleLocale.preferredLanguages(inList: localizationsInDirectory, developmentLanguage: devLang, userLanguages: userLanguages, considerMain: true, useAppleLocalizations: useAppleLocalizations, bundleURL: nil)
        
        if let devLang, result.firstIndex(of: devLang) == nil {
            result.append(devLang)
        }
        
        // Total backstop behavior to avoid having an empty array.
        if result.isEmpty {
            result.append("en")
        }
        
        _languageSearchListInDirectory = result
        return result
#endif
    }
    
    private func addDevelopmentRegion(_ developmentRegion: String?, to result: inout [String], onlyIfContainsBaseLProj: Bool) {
        if !result.isEmpty {
            if let developmentRegion {
                let addIt: Bool
                if onlyIfContainsBaseLProj {
                    addIt = result.contains("Base")
                } else {
                    // On/after Fall 2022 OS versions -> true always, otherwise behaves same as onlyIfContainsBaseProj
                    addIt = if Bundle.compatibility2 {
                        result.contains("Base")
                    } else {
                        true
                    }
                }
                
                if addIt {
                    // Base.lproj and strings in code contain localizations for the development region. Insert the development region into the existing array if there isn't already a match so that resource lookup doesn't default to another language.
                    // We need to make sure that we don't add "en" if "English" exists.
                    if let _ = BundleLocale.languageFoundInLocalizations(result, language: developmentRegion) {
                        // The development localization was in the result, but in some other form. We don't need to add it again.
                    } else {
                        result.append(developmentRegion)
                    }
                }
            }
        } else if let developmentRegion {
            result.append(developmentRegion)
        }
    }
    
    mutating func bundleLocalizationsAddingDevelopmentLocalizationOnlyIfContainsBaseLProj() -> [String] {
#if targetEnvironment(exclaveKit)
        // ExclaveKit has no localization, so there are no localizations to search
        return []
#else
        // Like below, but with a special case. We do not cache this result.
        if let predefinedLocalizations = infoDictionary.predefinedAndAppleLocalizations {
            return predefinedLocalizations
        }
        
        var result = lprojDirectories()
        addDevelopmentRegion(infoDictionary.developmentRegion, to: &result, onlyIfContainsBaseLProj: true)
        
        return result
#endif
    }
    
    /// A list of lproj directories present in the bundle (or equivalent Info.plist key that specifes what to use, or XPC bootstrap list).
    mutating func bundleLocalizations() -> [String] {
#if targetEnvironment(exclaveKit)
        // ExclaveKit has no localization, so there are no localizations to search
        return []
#else
        if let existing = _bundleLocalizations {
            return existing
        }
        
#if FOUNDATION_FRAMEWORK
        // Additional case (Darwin only):
        // If this is the main bundle, and CFBundleFollowParentLocalization is true, and _NSBundleXPCBootstrapMainBundleLanguages returns a value, use that.
        if isMain, let bootstrapLanguages = _NSBundleXPCBootstrapMainBundleLanguages() {
            _bundleLocalizations = bootstrapLanguages
            return bootstrapLanguages
        }
#endif
        
        //  This function returns:
        //    1. The predefined localizations in the Info.plist (CFBundleLocalizations)
        //    2. Additionally, the .lproj directories inside the bundle
        //    3. Additionally, the development region of the bundle (CFBundleDevelopmentRegion) -- although if it's already in #1, or #2, we don't append it again
        //    4. As an ultimate fallback, an empty array
        //
        // This doesn't attempt to include a list of localizations supported by a bundle by way of a fallback path; e.g., if the bundle has `en_GB` then we do not include `en_IN` (which falls back to `en_GB` if not present).
        //
        // Since the result of this is "typically passed as a parameter to either the CFBundleCopyPreferredLocalizationsFromArray or CFBundleCopyLocalizationsForPreferences function", those other functions will take into account the user prefs and pick the right lproj.
        
        var result: [String] = []
        // aka _copyBundleLocalizationsFromResources
        if let predefinedLocalizations = infoDictionary.predefinedAndAppleLocalizations {
            result.append(contentsOf: predefinedLocalizations)
        }
        
        result.append(contentsOf: lprojDirectories())
        addDevelopmentRegion(infoDictionary.developmentRegion, to: &result, onlyIfContainsBaseLProj: false)
        
        _bundleLocalizations = result
        return result
#endif
    }
    
    /// A list of languages to use as a preferred list for this bundle.
    mutating func languageSearchListInBundle(considerMain: Bool) -> [String] {
        // _CFBundleCopyLanguageSearchListInBundle
#if targetEnvironment(exclaveKit)
        // ExclaveKit has no localization, so there are no localizations to search
        return []
#else
        if let languageSearchListInBundle = _languageSearchListInBundle {
            return languageSearchListInBundle
        }
        
        // What comes from the bundle's info dictionary that influences language selection?
        let usingAppleLocs = infoDictionary.useAppleLocalizations
        let developmentRegion = infoDictionary.developmentRegion
        
        // What is actually on disk for this bundle?
        let localizationsForBundle = bundleLocalizations()
        
        // What are the user's preferred languages?
        let userLanguages = BundleCache.cache.bundleUserLanguages
        
        // Munge all of that together into a result
        var result = BundleLocale.preferredLanguages(inList: localizationsForBundle, developmentLanguage: developmentRegion, userLanguages: userLanguages, considerMain: considerMain, useAppleLocalizations: usingAppleLocs, bundleURL: url)
        
        if result.isEmpty {
            // If the user does not prefer any of our languages, and devLang is not present, try English
            result = BundleLocale.preferredLanguages(inList: localizationsForBundle, developmentLanguage: "en_US", userLanguages: userLanguages, considerMain: considerMain, useAppleLocalizations: usingAppleLocs, bundleURL: url)
        }
        
        if result.isEmpty, let first = localizationsForBundle.first {
            // if none of the preferred localizations are present, fall back on the 'first' localization that is present (order is not specified)
            result = BundleLocale.preferredLanguages(inList: localizationsForBundle, developmentLanguage: first, userLanguages: userLanguages, considerMain: considerMain, useAppleLocalizations: usingAppleLocs, bundleURL: url)
        }
        
        if let developmentRegion, !result.contains(developmentRegion) {
            // Make sure that devLang is on the list as a fallback for individual resources that are not present
            result.append(developmentRegion)
        } else if developmentRegion == nil {
            if localizationsForBundle.contains("en") && !result.contains("en") {
                result.append("en")
            } else if localizationsForBundle.contains("English") && !result.contains("English") {
                result.append("English")
            } else if localizationsForBundle.contains("en_US") && !result.contains("en_US") {
                result.append("en_US")
            }
        }
        
        if result.isEmpty {
            // Total backstop behavior to avoid having an empty array.
            if let backstop = BundleLocale.defaultLocalization() {
                result.append(backstop)
            } else {
                result.append("en")
            }
        }
        
        _languageSearchListInBundle = result
        return result
#endif
    }
    
    var productAndPlatform: ProductAndPlatform {
        queryTable.productAndPlatform
    }
    
    var version: BundleVersion {
        get {
            queryTable.version
        }
        set {
            queryTable.version = newValue
            versionPath = FileSystemRepresentation(copying: newValue.relativeResourcesDirectory)!
            resourcesDirectoryDepth = newValue.resourcesDirectoryDepth
        }
    }
    
    var forceCompatibleApp: Bool {
        queryTable.forceCompatibleApp
    }
    
    // MARK: -
    
    static func fileSystemRepresentationsForLanguages(_ languages: [String]) -> UniqueArray<FileSystemRepresentation> {
        var fsReps = UniqueArray<FileSystemRepresentation>(minimumCapacity: languages.count)
        for language in languages {
            if let fsRep = FileSystemRepresentation(copying: language + ".lproj") {
                fsReps.append(fsRep)
            }
        }
        return fsReps
    }
}

// MARK: - Cache Helpers

// Maybe someday the below code could use borrows and lifetimes instead of integers.

extension UniqueArray<BundleQueryTable.DirectoryEntry> {
    /// Find the index for a particular entry in the cache.
    func _indexForEntries(
        directory: Span<UInt8>,
        lprojName: Span<UInt8>,
        subdirectory: Span<UInt8>
    ) -> Int? {
        guard count > 0 else {
            return nil
        }
        return directory.withTemporaryConcatenation(lprojName, subdirectory, Span(), nullTerminated: false) {
            path in
            binarySearch(for: path) { cacheEntry, path in
                FileSystemRepresentation.compare(cacheEntry.path.contentsSpan, path)
            }
        }
    }
    
    /// Find a list of entries from the cache, creating if needed.
    mutating func entries(
        base: Span<UInt8>,
        directory: Span<UInt8>,
        lprojName: Span<UInt8>,
        subdirectory: Span<UInt8>,
        productAndPlatform: ProductAndPlatform
    ) -> Int {
        let foundExisting = _indexForEntries(directory: directory, lprojName: lprojName, subdirectory: subdirectory)
        if let foundExisting {
            if _foundation_swift_cfbundle_logging_enabled() {
                base.withTemporaryConcatenation(directory, lprojName, subdirectory, nullTerminated: false) { path in
                    let s = FileSystemRepresentation(copying: path).string
#if canImport(os)
                    Logger(analysisLog).debug("CFBundle Performance: File cache hit  : \(s)")
#endif
                }
            }
            return foundExisting
        }
        
        let result = base.withTemporaryConcatenation(directory, lprojName, subdirectory, nullTerminated: true) { nullTerminatedPath in
            // Otherwise, fetch from disk
            if _foundation_swift_cfbundle_logging_enabled() {
                base.withTemporaryConcatenation(directory, lprojName, subdirectory, nullTerminated: false) { path in
                    let s = FileSystemRepresentation(copying: path).string
#if canImport(os)
                    Logger(analysisLog).debug("CFBundle Performance: File cache miss : \(s)")
#endif
                }
            }

            // Critical to sort here, or we will not be able to binary search this result later
            return directoryContents(at: nullTerminatedPath, sortBy: BundleQueryTable.FileEntry.compareByBaseName) { fileName, isDirectory, fileType, stop in
                let entry = BundleQueryTable.FileEntry(fileName: fileName,
                                                          isDirectory: isDirectory,
                                                          isLink: fileType == BundleEntryType.link,
                                                          isUnknown: fileType == BundleEntryType.unknown,
                                                          productAndPlatform: productAndPlatform)
                
                return entry
            }
        }
                
        let lproj: FileSystemRepresentation? = if lprojName.isEmpty { nil } else { FileSystemRepresentation(copying: lprojName) }
        let directory = FileSystemRepresentation(copying: directory)
        let subdirectory: FileSystemRepresentation? = if subdirectory.isEmpty { nil } else { FileSystemRepresentation(copying: subdirectory) }
        let cacheMe = BundleQueryTable.DirectoryEntry(directory: directory, lproj: lproj, subdirectory: subdirectory, files: consume result)
        
        return insertSorted(cacheMe) { a, b in
            FileSystemRepresentation.compare(a.path.contentsSpan, b.path.contentsSpan)
        }
    }
}
