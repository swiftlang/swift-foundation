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
#if canImport(System)
import System
#endif

#if ICU
// ualoc_localizationsToUse
internal import _FoundationICU
#endif

enum BundleLocale {    
    /// Return a string as it appears in the localizations, if it matches the input language in any form.
    /// For example, if the input language is `en`, and the array contains `English`, return `English`.
    /// If the input language is `en-US`, and the array contains `en_US`, return `en_US`.
    /// If the input language is `froobleblax` and the array does not contain it, return `NULL`.
    static func languageFoundInLocalizations(_ localizations: [String], language: String) -> String? {
        // Bail early on empty input
        guard !localizations.isEmpty else {
            return nil
        }
        
        // Does the array straight-up contain this language?
        if localizations.contains(language) {
            return language
        }
        
        // Does the array contain the alternate form of this language? (en -> English, or vice versa)
        if let altLang = alternateNameForLangauge(language), localizations.contains(altLang) {
            return altLang
        }
        
        // Does the array contain a modified form of this language? (en-US -> en_US, or vice versa)
        if let modified = modifiedLocalizationName(language), localizations.contains(modified) {
            return modified
        }
        
        // Does this array contain a default form of this language? (de_DE -> de, pt_BR -> pt)
        if let defaultLanguage = defaultLanguage(language, inLocalizations: localizations) {
            return defaultLanguage
        }
        
        let canonicalLanguage = Locale.canonicalLanguageIdentifier(from: language)
        if !canonicalLanguage.isEmpty {
            if localizations.contains(canonicalLanguage) {
                return canonicalLanguage
            }
            
            // Does the array converted to canonical forms match the canonical form of this language?
            for oneLanguage in localizations {
                let canonicalOneLanguage = Locale.canonicalLanguageIdentifier(from: oneLanguage)
                if !canonicalOneLanguage.isEmpty, canonicalOneLanguage == canonicalLanguage {
                    // oneLocalization is the same as the input language, even though they are in different forms
                    return oneLanguage
                }
            }
        }
        
        // The language was not found in the array in any form
        return nil
    }
    
    // Given a list of localizations (e.g., provided as argument to API, or present as .lproj directories), return an  array of localizations in preferred order. Returns `nil` if nothing is found.
    static func fallbackLocalizations(forAvailableLocalizations availableLocalizations: [String], preferredLocalizations: [String]) -> [String]? {
#if !ICU
        // Without ICU, there is no fallback matching
        return nil
#else
        /*
         func ualoc_localizationsToUse(
         _ preferredLanguages: UnsafePointer<UnsafePointer<CChar>?>!,
         _ preferredLanguagesCount: Int32,
         _ availableLocalizations: UnsafePointer<UnsafePointer<CChar>?>!,
         _ availableLocalizationsCount: Int32,
         _ localizationsToUse: UnsafeMutablePointer<UnsafePointer<CChar>?>!,
         _ localizationsToUseCapacity: Int32,
         _ status: UnsafeMutablePointer<UErrorCode>!
         ) -> Int32
         */
        guard preferredLocalizations.count < Int32.max else { return nil }
        guard availableLocalizations.count < Int32.max else { return nil }
        
        var preferredLocalizationsPointerPlaces = [Int]()
        var preferredLanguagesBuffer = Data(capacity: availableLocalizations.count * Int(ULOC_FULLNAME_CAPACITY))
        for language in preferredLocalizations {
            preferredLocalizationsPointerPlaces.append(preferredLanguagesBuffer.count)
            preferredLanguagesBuffer.append(contentsOf: language.utf8)
            preferredLanguagesBuffer.append(contentsOf: CollectionOfOne(0)) // Null-terminate
        }
        
        if preferredLanguagesBuffer.count > (Int32(preferredLocalizations.count) * ULOC_FULLNAME_CAPACITY) {
            return nil
        }
        
        var availableLocalizationsPointerPlaces = [Int]()
        var availableLocalizationsBuffer = UniqueArray<UInt8>()
        for language in availableLocalizations {
            availableLocalizationsPointerPlaces.append(availableLocalizationsBuffer.count)
            availableLocalizationsBuffer.append(copying: language.utf8)
            availableLocalizationsBuffer.append(copying: CollectionOfOne(0)) // Null-terminate
        }
        
        if availableLocalizationsBuffer.count > (Int32(availableLocalizations.count) * ULOC_FULLNAME_CAPACITY) {
            return nil
        }
        
        var results: [String]?
        withUnsafeTemporaryAllocation(of: UnsafePointer<CChar>?.self, capacity: 512) { outputBuffer in            
            preferredLanguagesBuffer.withUnsafeBytes { preferredRaw in
                preferredRaw.withMemoryRebound(to: CChar.self) { preferredTyped in
                    var preferredLanguagesPointers: [UnsafePointer<CChar>?] = preferredLocalizationsPointerPlaces.map {
                        preferredTyped.baseAddress!.advanced(by: $0)
                    }
                    preferredLanguagesPointers.append(UnsafePointer<CChar>(bitPattern: 0))
                    
                    
                    availableLocalizationsBuffer.span.withUnsafeBytes { availableRaw in
                        availableRaw.withMemoryRebound(to: CChar.self) { availableTyped in
                            var availableLanguagesPointers: [UnsafePointer<CChar>?] = availableLocalizationsPointerPlaces.map {
                                availableTyped.baseAddress!.advanced(by: $0)
                            }
                            availableLanguagesPointers.append(UnsafePointer<CChar>(bitPattern: 0))
                            
                            
                            // We can finally call ualoc_localizationsToUse
                            
                            
                            var status: UErrorCode = U_ZERO_ERROR
                            let numberOfResults = ualoc_localizationsToUse(
                                preferredLanguagesPointers, Int32(preferredLocalizations.count),
                                availableLanguagesPointers, Int32(availableLocalizations.count),
                                outputBuffer.baseAddress, Int32(outputBuffer.count),
                                &status)
                            
                            if status != U_ZERO_ERROR {
                                return
                            }
                            
                            // Build the result array here, because the pointer values given back to us are inside of our temporary allocation and are not valid beyond the end of the scope.
                            results = []
                            for i in 0..<numberOfResults {
                                if let stringPointer = outputBuffer.baseAddress!.advanced(by: Int(i)).pointee {
                                    results?.append(String(cString: stringPointer))
                                }
                            }
                        }
                    }
                }
            }
            
            outputBuffer.deinitialize()
        }
        
        // Don't return an empty array
        guard let results, !results.isEmpty else {
            return nil
        }
        
        return results
#endif
    }
    
    static func alternateNameForLangauge(_ language: String) -> String? {
        // _CFBundleGetAlternateNameForLanguage
        // These are not necessarily common localizations per se, but localizations for which the full language name is still in common use.
        // These are used to provide a fast path for it (other localizations usually use the abbreviation, which is even faster).
        switch language {
        case "English": "en"
        case "French": "fr"
        case "German": "de"
        case "Italian": "it"
        case "Dutch": "nl"
        case "Spanish": "es"
        case "Japanese": "ja"
        case "en": "English"
        case "fr": "French"
        case "de": "German"
        case "it": "Italian"
        case "nl": "Dutch"
        case "es": "Spanish"
        case "ja": "Japanese"
        default: nil
        }
    }
    
    // Swaps `-` for `_`, or `_` for `-` in a localization name. Returns `nil` if no swap has been done, (e.g. the - is in the wrong place).
    static func modifiedLocalizationName(_ localizationName: String) -> String? {
        // _CFBundleCopyModifiedLocalization
        guard localizationName.count >= 4 else {
            return nil
        }
        
        let sep = localizationName.dropFirst(2).first!
        
        if sep == "-" {
            let firstPart = localizationName.prefix(2)
            let lastPart = localizationName.dropFirst(3)
            return firstPart + "_" + lastPart
        } else if sep == "_" {
            let firstPart = localizationName.prefix(2)
            let lastPart = localizationName.dropFirst(3)
            return firstPart + "-" + lastPart
        } else {
            return nil
        }
    }
    
    // If the provided language is equivalent to any other language contained in the list of known localizations, the known equivalent is returned.
    // This applies to "de_DE", which can be shortened to "de", or "pt_BR", which is equivalent to saying "pt".
    
    // 1. Expand the input language to its maximum (de -> de_Latn_DE)
    // 2. Compare that with the maximized versions of all other known languages to find a match (de_Latn_DE == (de_DE -> de_Latn_DE))
    // 3. If the language has an alternate name (German -> de), compare that with the expanded version of the known languages (and vice versa)
    private static func identifierWithLikelySubtags(_ identifier: String) -> String {
#if FOUNDATION_FRAMEWORK
        LocaleCache.cache.localeIdentifierWithLikelySubtags(identifier, cacheResult: true)
#elseif ICU
        Locale.localeIdentifierWithLikelySubtags(identifier)
#else
        // Without ICU there are no likely subtags, so only identical identifiers match
        identifier
#endif
    }
    
    static func defaultLanguage(_ language: String, inLocalizations localizations: [String]) -> String? {
        // _CFBundleGetDefaultLanguageInLocalizations
        let languageAlt = alternateNameForLangauge(language)
        
        // _CFBundleIsLanguageDefaultLanguageOfOther
        let languageIsDefaultLanguageOfOther: (String?, String?) -> Bool = { (language1, language2) in
            // Expands both languages to their maximum (de -> de_Latn_DE) by adding likely subtags, then compares both.
            guard let language1, let language2 else {
                return false
            }
            
            let language1WithLikelySubtags = identifierWithLikelySubtags(language1)
            let language2WithLikelySubtags = identifierWithLikelySubtags(language2)
            
            // Specifically a case-insensitive comparison here
            return language1WithLikelySubtags.lowercased() == language2WithLikelySubtags.lowercased()
        }
        
        for knownLocalization in localizations {
            if languageIsDefaultLanguageOfOther(language, knownLocalization) {
                return knownLocalization
            } else if languageIsDefaultLanguageOfOther(languageAlt, knownLocalization) {
                return knownLocalization
            } else {
                let knownLocalizationAlt = alternateNameForLangauge(knownLocalization)
                if languageIsDefaultLanguageOfOther(language, knownLocalizationAlt) {
                    return knownLocalization
                }
            }
        }
        
        return nil
    }
        
    // _CFBundleCopyPreferredLanguagesInList
    /// Funnel point for figuring out the language search order for resource lookup and other functions.
    ///
    /// The input to the search is the list of searchLanguages, a development language, and the list of user-preferred languages.
    ///
    /// The output is a mutable array. The result will add elements in order of the preferred languages specified. Returns an empty array if nothing is found.
    /// The users list can contain region names (like `en_US` for US English).  In this case, if the region lproj exists, it will be added, and, if the region's associated language lproj exists that will be added.
    ///
    /// The `useAppleLocalizations` is only used for debug purposes.
    static func preferredLanguages(inList searchLanguages: [String], developmentLanguage: String?, userLanguages: [String], considerMain: Bool, useAppleLocalizations: Bool, bundleURL: URL?) -> [String] {
        var result: [String]?
        var mainBundleLanguages: [String] = []
        
        // If CFBundleAllowMixedLocalizations is set, then we do not check the main bundle. If considerMain is not set (we've entered through the API that specifically ignores the main bundle), then do not check the main bundle.
        if considerMain && !BundleCache.cache.allowMixedLocalizations {
            if BundleCache.cache.followParentLocalization {
#if FOUNDATION_FRAMEWORK
                // If CFBundleFollowParentLocalization is set, then we refer to a XPC bootstrap dictionary to get the list of lproj directories present in the parent process. This means that a service localized into more localizations than its parent that is displaying localized content in the parent process will not mix localizations with the other content in the parent.
                // NOTE: Behavior with CFBundleAllowMixedLocalizations AND CFBundleFollowParentLocalization is that CFBundleFollowParentLocalization does not take effect.
                mainBundleLanguages = _NSBundleXPCBootstrapMainBundleLanguages() ?? []
#endif
            } else {
                // Get, but do not create, the main bundle (avoiding a recurisve lock with preferences calling back into the main bundle).
                if let main = BundleCache.cache.existingMain {
                    if let bundleURL, bundleURL != main.inner.url {
                        // If there is a main bundle, and it isn't this one, try to use the language it prefers.
                        mainBundleLanguages = main.inner.languageSearchListIgnoringMainBundle
                    } else if bundleURL == nil {
                        // still use the main bundle
                        mainBundleLanguages = main.inner.languageSearchListIgnoringMainBundle
                    }
                }
            }
        }
        
        if !mainBundleLanguages.isEmpty {
            result = fallbackLocalizations(forAvailableLocalizations: searchLanguages, preferredLocalizations: mainBundleLanguages)
        }
        
        if result == nil {
            // If we didn't find the main bundle's preferred language, look at the users' prefs again and find the best one.
            if userLanguages.count > 0 {
                result = fallbackLocalizations(forAvailableLocalizations: searchLanguages, preferredLocalizations: userLanguages)
            }
            
            // use development region and U.S. English as backstops
            if result == nil, let developmentLanguage {
                result = fallbackLocalizations(forAvailableLocalizations: searchLanguages, preferredLocalizations: [developmentLanguage])
            }
            
            if result == nil {
                result = fallbackLocalizations(forAvailableLocalizations: searchLanguages, preferredLocalizations: ["en_US"])
            }
        }
        
#if canImport(os)
        if bundleResourceLog.isEnabled(type: .debug) {
            languageLookupDebug(url: bundleURL, useAppleLocalizations: useAppleLocalizations, localizations: searchLanguages, devLang: developmentLanguage, userLanguages: userLanguages, mainBundleLanguages: mainBundleLanguages, result: result ?? [])
        }
#endif

        return result ?? []
    }
    
    static func defaultLocalization() -> String? {
        // CFBundle has this feature, along with a way to set it. For now we do not allow it here.
        nil
    }
    
    // MARK: - Localization Lists
    
    static private func _localizationsForPreferences(_ localizations: [String], preferredLocalizations: [String], considerMain: Bool) -> [String] {
        // _CFBundleCopyLocalizationsForPreferences
        
        if !localizations.isEmpty {
            let result = preferredLanguages(inList: localizations, developmentLanguage: nil, userLanguages: preferredLocalizations, considerMain: considerMain, useAppleLocalizations: false, bundleURL: nil)
            
            if result.isEmpty && !localizations.isEmpty {
                // Additional backstop behavior: use first entry as backstop
                return [localizations.first!]
            } else if result.isEmpty {
                // Total backstop behavior to avoid having an empty array.
                return ["en"]
            } else {
                return result
            }
        }
        
        // Total backstop behavior to avoid having an empty array.
        return ["en"]
    }
    
    /// Given an array of possible localizations, returns the one or more of them that CFBundle would use in the current application context.
    /// To determine the localizations that would be used for a particular bundle in the current application context, apply this function to the result of `Bundle.localizations`.
    static func preferredLocalizations(from localizations: [String]) -> [String] {
        /// aka `CFBundleCopyPreferredLocalizationsFromArray`
#if targetEnvironment(exclaveKit)
        // ExclaveKit has no user language preferences, so the result is the input
        return localizations
#else
        // Given an array of possible localizations, returns the one or more of them that CFBundle would use in the current application context. To determine the localizations that would be used for a particular bundle in the current application context, apply this function to the result of CFBundleCopyBundleLocalizations().
        // NOTE: Current application context refers to both using the main bundle and also using the preferred languages for the user
        let preferredLocalizations = BundleCache.cache.bundleUserLanguages
        return _localizationsForPreferences(localizations, preferredLocalizations: preferredLocalizations, considerMain: true)
#endif
    }
    
    /// Given an array of possible localizations, returns the one or more of them that CFBundle would use, without reference to the current application context, if the user's preferred localizations were given by `preferredLocalizations`.
    /// If `preferredLocalizations` is `nil`, the current user's actual preferred localizations will be used. This is not the same as `preferredLocalizations(from:)`, because that function takes the current application context into account.
    /// To determine the localizations that another application would use, apply this function to the result of `Bundle.localizations`.
    static func localizationsForPreferences(_ localizations: [String], preferredLocalizations: [String]?) -> [String] {
        /// aka `CFBundleCopyLocalizationsForPreferences`
#if targetEnvironment(exclaveKit)
        // ExclaveKit has no localization
        return []
#else
        // NOTE: This function has an interesting side effect; passing NULL for preferredLocalizations will still use the user's current set of preferences, but it will ignore the main bundle for the purposes of matching languages. This is something that people rely upon.
        // Given an array of possible localizations, returns the one or more of them that CFBundle would use, without reference to the current application context, if the user's preferred localizations were given by prefArray. If prefArray is NULL, the current user's actual preferred localizations will be used. This is not the same as CFBundleCopyPreferredLocalizationsFromArray(), because that function takes the current application context into account. To determine the localizations that another application would use, apply this function to the result of CFBundleCopyBundleLocalizations().
        if let preferredLocalizations {
            return _localizationsForPreferences(localizations, preferredLocalizations: preferredLocalizations, considerMain: false)
        } else {
            let defaultPreferredLocalizations = BundleCache.cache.bundleUserLanguages
            return _localizationsForPreferences(localizations, preferredLocalizations: defaultPreferredLocalizations, considerMain: false)
        }
#endif
    }
}

// MARK: - Debug

func languageLookupDebug(url: URL?, useAppleLocalizations: Bool, localizations: [String], devLang: String?, userLanguages: [String], mainBundleLanguages: [String], result: [String]) {
    
    guard let url else {
        // Not so interesting to log, just a call to the API without a bundle
        return
    }
    
    let pathInfo = url.fileSystemPath()
    let localizationsInfo = "[\(localizations.joined(separator: ", "))]"
    let devLangInfo = if let devLang { devLang } else { "(null)" }
    let userLanguagesInfo = "[\(userLanguages.joined(separator: ", "))]"
    let mainBundleLanguagesInfo = "[\(mainBundleLanguages.joined(separator: ", "))]"
    let allowMixed = BundleCache.cache.allowMixedLocalizations
    let resultInfo = "[\(result.joined(separator: ", "))]"
    
#if canImport(os)
    Logger(bundleResourceLog).debug("Language lookup at \(pathInfo, privacy: .private)\n\tLocalizations : \(localizationsInfo)\n\tDev language  : \(devLangInfo)\n\tUser prefs    : \(userLanguagesInfo)\n\tMain bundle   : \(mainBundleLanguagesInfo)\n\tAllow mixed   : \(allowMixed ? "true" : "false") \(useAppleLocalizations ? "(use Apple Locs)" : "")\n\tResult        : \(resultInfo)\n")
#endif
}
