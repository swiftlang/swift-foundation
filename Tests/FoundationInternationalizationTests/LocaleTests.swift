//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2023 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//

import Testing

#if canImport(TestSupport)
import TestSupport
#endif

#if FOUNDATION_FRAMEWORK
@_spi(Localization) @testable import Foundation
#elseif canImport(FoundationInternationalization)
@_spi(Localization) @testable import FoundationEssentials
@testable import FoundationInternationalization
#endif // FOUNDATION_FRAMEWORK

#if ICU
@Suite("Locale", .tags(.locale))
private struct LocaleTests {

    @Test func equality() {
        let autoupdating = Locale.autoupdatingCurrent
        let autoupdating2 = Locale.autoupdatingCurrent

        #expect(autoupdating == autoupdating2)

        let current = Locale.current

        #expect(autoupdating != current)
    }

    @Test func localizedStringFunctions() {
        let locale = Locale(identifier: "en")

        #expect("English" == locale.localizedString(forIdentifier: "en"))
        #expect("France" == locale.localizedString(forRegionCode: "fr"))
        #expect("Spanish" == locale.localizedString(forLanguageCode: "es"))
        #expect("Simplified Han" == locale.localizedString(forScriptCode: "Hans"))
        #expect("Computer" == locale.localizedString(forVariantCode: "POSIX"))
        #expect("Buddhist Calendar" == locale.localizedString(for: .buddhist))
        #expect("US Dollar" == locale.localizedString(forCurrencyCode: "USD"))
        #expect("Phonebook Sort Order" == locale.localizedString(forCollationIdentifier: "phonebook"))
        // Need to find a good test case for collator identifier
        // #expect("something" == locale.localizedString(forCollatorIdentifier: "en"))
    }

    @available(macOS, deprecated: 13)
    @available(iOS, deprecated: 16)
    @available(tvOS, deprecated: 16)
    @available(watchOS, deprecated: 9)
    @Test func properties_complexIdentifiers() {
        struct S {
            var identifier: String
            var countryCode: String?
            var languageCode: String?
            var script: String?
            var calendar: Calendar.Identifier?
            var currency: Locale.Currency?
            var collation: Locale.Collation?
        }

        let tests = [
            S(identifier: "zh-Hant_JP@calendar=japanese;currency=EUR;collation=stroke", countryCode: "JP", languageCode: "zh", script: "Hant", calendar: .japanese, currency: .init("EUR"), collation: .init("stroke")),
            S(identifier: "en_US@calendar=hebrew", countryCode: "US", languageCode: "en", script: nil, calendar: .hebrew, currency: .init("USD"), collation: .standard),
            S(identifier: "hi_AU@collation=standard;currency=CHF;calendar=islamic", countryCode: "AU", languageCode: "hi", script: nil, calendar: .islamic, currency: .init("CHF"), collation: .init("standard")),
            S(identifier: "yue-Hans@collation=phonebook", countryCode: nil, languageCode: "yue", script: "Hans", calendar: .gregorian, currency: nil, collation: Locale.Collation("phonebook")),
            S(identifier: "en_GB@numbers=hanidec", countryCode: "GB", languageCode: "en", script: nil, calendar: .gregorian, currency: .init("GBP"), collation: .standard)]

        for t in tests {
            let l = Locale(identifier: t.identifier)
            #expect(t.countryCode == l.regionCode, "Failure for id \(t.identifier)")
            #expect(t.languageCode == l.languageCode, "Failure for id \(t.identifier)")
            #expect(t.script == l.scriptCode, "Failure for id \(t.identifier)")
            #expect(t.calendar == l.calendar.identifier, "Failure for id \(t.identifier)")
            #expect(t.currency == l.currency, "Failure for id \(t.identifier)")
            #expect(t.collation == l.collation, "Failure for id \(t.identifier)")
        }
    }

    @Test func anyHashableContainingLocale() {
        let values: [Locale] = [
            Locale(identifier: "en"),
            Locale(identifier: "uk"),
            Locale(identifier: "uk"),
        ]
        let anyHashables = values.map(AnyHashable.init)
        #expect(Locale.self == type(of: anyHashables[0].base))
        #expect(Locale.self == type(of: anyHashables[1].base))
        #expect(Locale.self == type(of: anyHashables[2].base))
        #expect(anyHashables[0] != anyHashables[1])
        #expect(anyHashables[1] == anyHashables[2])
    }

    func decodeHelper(_ l: Locale) throws -> Locale {
        let je = JSONEncoder()
        let data = try je.encode(l)
        let jd = JSONDecoder()
        return try jd.decode(Locale.self, from: data)
    }

    @Test func serializationOfCurrent() async throws {
        try await usingCurrentInternationalizationPreferences {
            let current = Locale.current
            let decodedCurrent = try decodeHelper(current)
            #expect(decodedCurrent == current)
            
            let autoupdatingCurrent = Locale.autoupdatingCurrent
            let decodedAutoupdatingCurrent = try decodeHelper(autoupdatingCurrent)
            #expect(decodedAutoupdatingCurrent == autoupdatingCurrent)
            
            #expect(decodedCurrent != decodedAutoupdatingCurrent)
            #expect(current != autoupdatingCurrent)
            #expect(decodedCurrent != autoupdatingCurrent)
            #expect(current != decodedAutoupdatingCurrent)
            
            do {
                // Locale does not decode the current as a sentinel value
                var prefs = LocalePreferences()
                prefs.languages = ["en-US"]
                prefs.locale = "en_US"
                prefs.minDaysInFirstWeek = [.gregorian : 5]
                LocaleCache.cache.resetCurrent(to: prefs)
                CalendarCache.cache.reset()
                
                let encodedCurrent = try JSONEncoder().encode(Locale.current)
                let encodedAutoupdatingCurrent = try JSONEncoder().encode(Locale.autoupdatingCurrent)
                
                prefs = LocalePreferences()
                prefs.languages = ["es-ES"]
                prefs.locale = "es_ES"
                prefs.minDaysInFirstWeek = [.gregorian : 3]
                LocaleCache.cache.resetCurrent(to: prefs)
                CalendarCache.cache.reset()
                
                let decodedCurrent = try JSONDecoder().decode(Locale.self, from: encodedCurrent)
                let decodedAutoupdatingCurrent = try JSONDecoder().decode(Locale.self, from: encodedAutoupdatingCurrent)
                
                #expect(decodedCurrent.identifier == "en_US")
                #expect(decodedCurrent.prefs?.minDaysInFirstWeek?[.gregorian] == 5)
                #expect(decodedAutoupdatingCurrent.identifier == "es_ES")
                #expect(decodedAutoupdatingCurrent.prefs?.minDaysInFirstWeek?[.gregorian] == 3)
            }
        }
    }

    @Test func identifierWithCalendar() throws {
        #expect(Calendar.localeIdentifierWithCalendar(localeIdentifier: "en_US", calendarIdentifier: .islamicTabular) == "en_US@calendar=islamic-tbla")
        #expect(Calendar.localeIdentifierWithCalendar(localeIdentifier: "zh-Hant-TW@calendar=japanese;collation=pinyin;numbers=arab", calendarIdentifier: .islamicTabular) == "zh-Hant_TW@calendar=islamic-tbla;collation=pinyin;numbers=arab")
    }

    @Test func identifierTypesFromComponents() throws {

        func verify(cldr: String, bcp47: String, icu: String, sourceLocation: SourceLocation = #_sourceLocation, _ components: () -> Locale.Components) {
            let loc = Locale(components: components())
            let types: [Locale.IdentifierType] = [.cldr, .bcp47, .icu]
            let expected = [cldr, bcp47, icu]
            for (idx, type) in types.enumerated() {
                #expect(loc.identifier(type) == expected[idx], "type: \(type)", sourceLocation: sourceLocation)
            }
        }

        verify(cldr: "en_US", bcp47: "en-US", icu: "en_US") {
            Locale.Components(locale: Locale(identifier: "en_US"))
        }

        verify(cldr: "en_US", bcp47: "en-US", icu: "en_US") {
            var localeComponents = Locale.Components(identifier: "")
            localeComponents.languageComponents = Locale.Language.Components(languageCode: .english, region: .unitedStates)
            return localeComponents
        }

        verify(cldr: "de_DE_u_co_phonebk", bcp47: "de-DE-u-co-phonebk", icu: "de_DE@collation=phonebook") {
            var localeComponents = Locale.Components(identifier: "")
            localeComponents.languageComponents = Locale.Language.Components(languageCode: .german, region: .germany)
            localeComponents.collation = .init("phonebook")
            return localeComponents
        }

        verify(cldr: "root", bcp47: "und", icu: "") {
            return Locale.Components(identifier: "")
        }

        verify(cldr: "root", bcp47: "und", icu: "") {
            return Locale.Components(languageCode: "", script: "", languageRegion: "")
        }

        verify(cldr: "root", bcp47: "und", icu: "") {
            return Locale.Components(languageCode: nil, script: nil, languageRegion: nil)
        }

        verify(cldr: "und_US", bcp47: "und-US", icu: "_US") {
            return Locale.Components(languageRegion: .unitedStates)
        }

        verify(cldr: "und_US", bcp47: "und-US", icu: "und_US") {
            return Locale.Components(languageCode: .unidentified ,languageRegion: .unitedStates)
        }

        verify(cldr: "und_Latn_DE", bcp47: "und-Latn-DE", icu: "_Latn_DE") {
            return Locale.Components(script: .latin, languageRegion: .germany)
        }

        verify(cldr: "und_Latn_DE", bcp47: "und-Latn-DE", icu: "und_Latn_DE") {
            return Locale.Components(languageCode: .unidentified, script: .latin, languageRegion: .germany)
        }

        verify(cldr: "en_u_ca_gregory", bcp47: "en-u-ca-gregory", icu: "en@calendar=gregorian") {
            var localeComponents = Locale.Components(languageCode: .english)
            localeComponents.calendar = .gregorian
            return localeComponents
        }

        verify(cldr: "fr_u_cu_eur_nu_latn", bcp47: "fr-u-cu-eur-nu-latn", icu: "fr@currency=eur;numbers=latn") {
            var localeComponents = Locale.Components(languageCode: .french)
            localeComponents.currency = "eur"
            localeComponents.numberingSystem = .latn
            return localeComponents
        }

        verify(cldr: "en_u_va_posix", bcp47: "en-u-va-posix", icu: "en@va=posix") {
            var localeComponents = Locale.Components(languageCode: .english)
            localeComponents.variant = .posix
            return localeComponents
        }

        verify(cldr: "und_u_ca_islamic_civil", bcp47: "und-u-ca-islamic-civil", icu: "@calendar=islamic-civil") {
            var localeComponents = Locale.Components(identifier: "")
            localeComponents.calendar = .islamicCivil
            return localeComponents
        }

        // Unrecognized components

        verify(cldr: "root", bcp47: "und", icu: "123") {
            return Locale.Components(languageCode: "123")
        }

        verify(cldr: "und_123", bcp47: "und-123", icu: "_123") {
            return Locale.Components(languageRegion: "123")
        }

        verify(cldr: "hello_123", bcp47: "hello-123", icu: "hello_123") {
            Locale.Components(languageCode: "hello", languageRegion: "123")
        }

        verify(cldr: "de_123", bcp47: "de-123", icu: "de_123") {
            Locale.Components(languageCode: .german, languageRegion: "123")
        }

        verify(cldr: "de_123_u_va_5678", bcp47: "de-123-u-va-5678", icu: "de_123@va=5678") {
            var c = Locale.Components(languageCode: .german, languageRegion: "123")
            c.variant = "5678"
            return c
        }

        verify(cldr: "und_u_co_foo_nu_blah", bcp47: "und-u-co-foo-nu-blah", icu: "@collation=foo;numbers=blah") {
            var localeComponents = Locale.Components(identifier: "")
            localeComponents.numberingSystem = "BLAH"
            localeComponents.collation = "FOO"
            return localeComponents
        }
    }

    func verify(_ locID: String, cldr: String, bcp47: String, icu: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let loc = Locale(identifier: locID)
        let types: [Locale.IdentifierType] = [.cldr, .bcp47, .icu]
        let expected = [cldr, bcp47, icu]
        for (idx, type) in types.enumerated() {
            #expect(loc.identifier(type) == expected[idx], "type: \(type)", sourceLocation: sourceLocation)
        }
    }
    
    func comps(language: String? = nil, script: String? = nil, country: String? = nil, variant: String? = nil) -> [String: String] {
        var result: [String: String] = [:]
        if let language { result["kCFLocaleLanguageCodeKey"] = language }
        if let script { result["kCFLocaleScriptCodeKey"] = script }
        if let country { result["kCFLocaleCountryCodeKey"] = country }
        if let variant { result["kCFLocaleVariantCodeKey"] = variant }
        return result
    }

    @Test func identifierFromComponents() {
        var c: [String: String] = [:]
        
        c = comps(language: "zh", script: "Hans", country: "TW")
        #expect(Locale.identifier(fromComponents: c) == "zh_Hans_TW")
        
        // Set some keywords
        c["CuRrEnCy"] = "qqq"
        #expect(Locale.identifier(fromComponents: c) == "zh_Hans_TW@currency=qqq")

        // Set some more keywords, check order
        c["d"] = "d"
        c["0"] = "0"
        #expect(Locale.identifier(fromComponents: c) == "zh_Hans_TW@0=0;currency=qqq;d=d")
        
        // Add some non-ASCII keywords
        c["ê"] = "ê"
        #expect(Locale.identifier(fromComponents: c) == "zh_Hans_TW@0=0;currency=qqq;d=d")
        
        // And some non-ASCII values
        c["n"] = "ñ"
        #expect(Locale.identifier(fromComponents: c) == "zh_Hans_TW@0=0;currency=qqq;d=d")
        
        // And some values with other letters
        c["z"] = "Ab09_-+/"
        #expect(Locale.identifier(fromComponents: c) == "zh_Hans_TW@0=0;currency=qqq;d=d;z=Ab09_-+/")

        // And some really short keys
        c[""] = "hi"
        #expect(Locale.identifier(fromComponents: c) == "zh_Hans_TW@0=0;currency=qqq;d=d;z=Ab09_-+/")

        // And some really short values
        c["q"] = ""
        #expect(Locale.identifier(fromComponents: c) == "zh_Hans_TW@0=0;currency=qqq;d=d;z=Ab09_-+/")
        
        // All the valid stuff
        c["abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"] = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-+/"
        #expect(Locale.identifier(fromComponents: c) == "zh_Hans_TW@0=0;abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyz0123456789=abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-+/;currency=qqq;d=d;z=Ab09_-+/")
        
        // POSIX
        let p = comps(language: "en", script: nil, country: "US", variant: "POSIX")
        #expect(Locale.identifier(fromComponents: p) == "en_US_POSIX")
        
        // Odd combos
        #expect(Locale.identifier(fromComponents: comps(language: "en", variant: "POSIX")) == "en__POSIX")

        #expect(Locale.identifier(fromComponents: comps(variant: "POSIX")) == "__POSIX")

        #expect(Locale.identifier(fromComponents: comps(language: "en", script: "Hans", country: "US", variant: "POSIX")) == "en_Hans_US_POSIX")

        #expect(Locale.identifier(fromComponents: comps(language: "en")) == "en")
        #expect(Locale.identifier(fromComponents: comps(country: "US", variant: "POSIX")) == "_US_POSIX")
    }
    
    #if FOUNDATION_FRAMEWORK
    @Test func identifierFromAnyComponents() {
        // This internal Foundation-specific version allows for a Calendar entry
        let comps = comps(language: "zh", script: "Hans", country: "TW")
        #expect(Locale.identifier(fromComponents: comps) == "zh_Hans_TW")

        var anyComps : [String : Any] = [:]
        anyComps.merge(comps) { a, b in a }
        
        anyComps["kCFLocaleCalendarKey"] = Calendar(identifier: .gregorian)
        #expect(Locale.identifier(fromAnyComponents: anyComps) == "zh_Hans_TW@calendar=gregorian")

        // Verify what happens if we have the key in here under two different (but equivalent) names
        anyComps["calendar"] = "buddhist"
        #expect(Locale.identifier(fromAnyComponents: anyComps) == "zh_Hans_TW@calendar=gregorian")

        anyComps["currency"] = "xyz"
        #expect(Locale.identifier(fromAnyComponents: anyComps) == "zh_Hans_TW@calendar=gregorian;currency=xyz")
        
        anyComps["AaA"] = "bBb"
        #expect(Locale.identifier(fromAnyComponents: anyComps) == "zh_Hans_TW@aaa=bBb;calendar=gregorian;currency=xyz")
    }
    #endif

    @Test func identifierCapturingPreferences() async {
        await usingCurrentInternationalizationPreferences {
            // This test requires that no additional Locale preferences be set for the current locale
            var prefs = LocalePreferences()
            prefs.languages = ["en-US"]
            prefs.locale = "en_US"
            LocaleCache.cache.resetCurrent(to: prefs)
            
            func expectIdentifier(_ localeIdentifier: String, preferences: LocalePreferences, expectedFullIdentifier: String, sourceLocation: SourceLocation = #_sourceLocation) {
                let locale = Locale.localeAsIfCurrent(name: localeIdentifier, overrides: preferences)
                #expect(locale.identifier == localeIdentifier, sourceLocation: sourceLocation)
                #expect(locale.identifierCapturingPreferences == expectedFullIdentifier, sourceLocation: sourceLocation)
            }
            
            expectIdentifier("en_US", preferences: .init(metricUnits: true, measurementUnits: .centimeters), expectedFullIdentifier: "en_US@measure=metric")
            expectIdentifier("en_US", preferences: .init(metricUnits: true, measurementUnits: .inches), expectedFullIdentifier: "en_US@measure=uksystem")
            expectIdentifier("en_US", preferences: .init(metricUnits: false, measurementUnits: .inches), expectedFullIdentifier: "en_US@measure=ussystem")
            // We treat it as US system as long as `metricUnits` is false
            expectIdentifier("en_US", preferences: .init(metricUnits: false, measurementUnits: .centimeters), expectedFullIdentifier: "en_US@measure=ussystem")
            
            // 112778892: Country pref is intentionally ignored
            expectIdentifier("en_US", preferences: .init(country: "GB"), expectedFullIdentifier: "en_US")
            expectIdentifier("en_US", preferences: .init(country: "US"), expectedFullIdentifier: "en_US")
            
            expectIdentifier("en_US", preferences: .init(firstWeekday: [.gregorian : 3]), expectedFullIdentifier: "en_US@fw=tue")
            // en_US locale doesn't use islamic calendar; preference is ignored
            expectIdentifier("en_US", preferences: .init(firstWeekday: [.islamic : 3]), expectedFullIdentifier: "en_US")
            
            expectIdentifier("en_US", preferences: .init(force24Hour: true), expectedFullIdentifier: "en_US@hours=h23")
            expectIdentifier("en_US", preferences: .init(force12Hour: true), expectedFullIdentifier: "en_US@hours=h12")
            
            // Preferences not representable by locale identifier are ignored
            expectIdentifier("en_US", preferences: .init(minDaysInFirstWeek: [.gregorian: 7]), expectedFullIdentifier: "en_US")
#if FOUNDATION_FRAMEWORK
            expectIdentifier("en_US", preferences: .init(dateFormats: [.abbreviated: "custom style"]), expectedFullIdentifier: "en_US")
#endif
        }
    }
    
    @Test func badWindowsLocaleID() {
        // Negative values are invalid
        let result = Locale.identifier(fromWindowsLocaleCode: -1)
        #expect(result == nil)
    }

    @Test func emptyComponents() throws {

        let emptyLocale = Locale(identifier: "")
        #expect(emptyLocale.language.languageCode == nil)
        #expect(emptyLocale.language.script == nil)
        #expect(emptyLocale.language.region == nil)
        #expect(emptyLocale.language.maximalIdentifier == "")
        #expect(emptyLocale.language.minimalIdentifier == "")
        #expect(emptyLocale.identifier == "")

        let localeFromEmptyComp = Locale(components: Locale.Components(identifier: ""))
        #expect(localeFromEmptyComp.language.languageCode == nil)
        #expect(localeFromEmptyComp.language.script == nil)
        #expect(localeFromEmptyComp.language.region == nil)
        #expect(localeFromEmptyComp.language.maximalIdentifier == "")
        #expect(localeFromEmptyComp.language.minimalIdentifier == "")
        #expect(localeFromEmptyComp.identifier == "")

        let localeFromEmptyLanguageComponent = Locale(languageComponents: .init(identifier: ""))
        #expect(localeFromEmptyLanguageComponent.language.languageCode == nil)
        #expect(localeFromEmptyLanguageComponent.language.script == nil)
        #expect(localeFromEmptyLanguageComponent.language.region == nil)
        #expect(localeFromEmptyLanguageComponent.language.maximalIdentifier == "")
        #expect(localeFromEmptyLanguageComponent.language.minimalIdentifier == "")
        #expect(localeFromEmptyLanguageComponent.identifier == "")

        let localeFromEmptyLanguageComponentIndividual = Locale(languageComponents: .init(languageCode: "", script: "", region: ""))
        #expect(localeFromEmptyLanguageComponentIndividual.language.languageCode == nil)
        #expect(localeFromEmptyLanguageComponentIndividual.language.script == nil)
        #expect(localeFromEmptyLanguageComponentIndividual.language.region == nil)
        #expect(localeFromEmptyLanguageComponentIndividual.language.maximalIdentifier == "")
        #expect(localeFromEmptyLanguageComponentIndividual.language.minimalIdentifier == "")
        #expect(localeFromEmptyLanguageComponentIndividual.identifier == "")

        let localeFromEmptyIndividualLanguageComponent = Locale(languageCode: "", script: "", languageRegion: "")
        #expect(localeFromEmptyIndividualLanguageComponent.language.languageCode == nil)
        #expect(localeFromEmptyIndividualLanguageComponent.language.script == nil)
        #expect(localeFromEmptyIndividualLanguageComponent.language.region == nil)
        #expect(localeFromEmptyIndividualLanguageComponent.language.maximalIdentifier == "")
        #expect(localeFromEmptyIndividualLanguageComponent.language.minimalIdentifier == "")
        #expect(localeFromEmptyIndividualLanguageComponent.identifier == "")

        // Locale.Component
        let compFromEmptyLocale = Locale.Components(locale: emptyLocale)
        #expect(compFromEmptyLocale.languageComponents.languageCode == nil)
        #expect(compFromEmptyLocale.languageComponents.script == nil)
        #expect(compFromEmptyLocale.languageComponents.region == nil)

        let emptyComp = Locale.Components(identifier: "")
        #expect(emptyComp.languageComponents.languageCode == nil)
        #expect(emptyComp.languageComponents.script == nil)
        #expect(emptyComp.languageComponents.region == nil)

        // Language
        let emptyLanguage = Locale.Language(identifier: "")
        #expect(emptyLanguage.languageCode == nil)
        #expect(emptyLanguage.script == nil)
        #expect(emptyLanguage.region == nil)
        #expect(emptyLanguage.maximalIdentifier == "")
        #expect(emptyLanguage.minimalIdentifier == "")

        let languageFromEmptyComponents = Locale.Language(components: .init(identifier: ""))
        #expect(languageFromEmptyComponents.languageCode == nil)
        #expect(languageFromEmptyComponents.script == nil)
        #expect(languageFromEmptyComponents.region == nil)
        #expect(languageFromEmptyComponents.maximalIdentifier == "")
        #expect(languageFromEmptyComponents.minimalIdentifier == "")

        let languageFromEmptyComponents2 = Locale.Language(components: .init(languageCode: "", script: "", region: ""))
        #expect(languageFromEmptyComponents2.languageCode == "")
        #expect(languageFromEmptyComponents2.script == "")
        #expect(languageFromEmptyComponents2.region == "")
        #expect(languageFromEmptyComponents2.maximalIdentifier == "")
        #expect(languageFromEmptyComponents2.minimalIdentifier == "")

        // Language.Component
        let languageCompFromEmptyLanguage = Locale.Language.Components(language: Locale.Language(identifier: ""))
        #expect(languageCompFromEmptyLanguage.languageCode == nil)
        #expect(languageCompFromEmptyLanguage.script == nil)
        #expect(languageCompFromEmptyLanguage.region == nil)

        let emptyLanguageComponents = Locale.Language.Components(identifier: "")
        #expect(emptyLanguageComponents.languageCode == nil)
        #expect(emptyLanguageComponents.script == nil)
        #expect(emptyLanguageComponents.region == nil)

        let emptyLanguageComponents2 = Locale.Language.Components(languageCode: "", script: "", region: "")
        #expect(emptyLanguageComponents2.languageCode == "")
        #expect(emptyLanguageComponents2.script == "")
        #expect(emptyLanguageComponents2.region == "")
    }

    func test_nilComponents() {
        let nilLanguageComponents = Locale.Language.Components(languageCode: nil, script: nil, region: nil)
        #expect(nilLanguageComponents.languageCode == nil)
        #expect(nilLanguageComponents.script == nil)
        #expect(nilLanguageComponents.region == nil)

        let nilLanguage = Locale.Language(languageCode: nil, script: nil, region: nil)
        #expect(nilLanguage.languageCode == nil)
        #expect(nilLanguage.script == nil)
        #expect(nilLanguage.region == nil)
    }
    
    @Test func keyValueNormalization() {
        func verify(id: String, expected: String, sourceLocation: SourceLocation = #_sourceLocation) {
            #expect(_LocaleImpl(identifier: id).identifier == expected, sourceLocation: sourceLocation)
        }

        // Check the case and separator normalization of a regular identifier.
        // `_LocaleImpl` canonicalizes like `_LocaleICU`, which strips the default script for the language.
        verify(id: "en-latn-us", expected: "en-US")
        
        // Keep each key as written. For example, "ca" stays "ca".
        verify(id: "en_US@calendar=gregorian", expected: "en_US@calendar=gregorian")
        verify(id: "en_US@ca=gregory",         expected: "en_US@ca=gregory")
        
        // Check that `_LocaleImpl` keeps and sorts multiple key-value pairs.
        verify(id: "en_US@calendar=gregorian;hours=h12;numbers=latn", expected: "en_US@calendar=gregorian;hours=h12;numbers=latn")
        verify(id: "en_US@nu=latn;hc=h12;ca=gregory",                 expected: "en_US@ca=gregory;hc=h12;nu=latn")
        verify(id: "en_US@numbers=latn;hours=h12;calendar=gregorian", expected: "en_US@calendar=gregorian;hours=h12;numbers=latn")
    }
    
    @Test(arguments: [
        (identifier: "en_US", expected: ""),
        (identifier: "en_US@calendar=gregorian", expected: "@calendar=gregorian"),
        (identifier: "en_US@ca=gregory", expected: "@ca=gregory"),
        (identifier: "en_US@calendar=gregorian;hours=h12;numbers=latn", expected: "@calendar=gregorian;hours=h12;numbers=latn"),
        (identifier: "en_US@nu=latn;hc=h12;ca=gregory", expected: "@ca=gregory;hc=h12;nu=latn"),
    ])
    func keyValueNormalizationSpan(testCase: (identifier: String, expected: String)) {
        // Read the "@key=value;..." section of the canonical identifier.
        let canonical = Locale.CanonicalizedIdentifier(canonicalizing: testCase.identifier)
        var actual = ""
        // The section starts with the "@" before the first key, and ends with the last value.
        if let first = canonical.keywordRanges.first, let last = canonical.keywordRanges.last {
            actual = Locale.CanonicalizedIdentifier.string(from: canonical.identifier.utf8Span.span.extracting((first.key.lowerBound - 1)..<last.value.upperBound))
        }
        #expect(actual == testCase.expected, "input \"\(testCase.identifier)\"")
    }

    @Test(arguments: [
        (identifier: "en-latn-us", expected: "en_US", forLocalizationMatching: "en_Latn_US"),
        (identifier: "zh-Hans_CN", expected: "zh_CN", forLocalizationMatching: "zh_Hans_CN"),
        (identifier: "ko-Kore-KR", expected: "ko_KR", forLocalizationMatching: "ko_Kore_KR"),
        (identifier: "sr-Cyrl-RS", expected: "sr_RS", forLocalizationMatching: "sr_Cyrl_RS"),
        (identifier: "no", expected: "nb", forLocalizationMatching: "no"),
        // "no-NO" is an old Apple identifier, which is replaced as a whole. "no_NO" is not one.
        (identifier: "no-NO", expected: "nb_NO", forLocalizationMatching: "no_NO"),
        (identifier: "no_NO", expected: "nb_NO", forLocalizationMatching: "no_NO"),
        (identifier: "nob", expected: "nb", forLocalizationMatching: "nb"),
        (identifier: "nor-NO", expected: "nb_NO", forLocalizationMatching: "no_NO"),
        (identifier: "iw-IL", expected: "he_IL", forLocalizationMatching: "iw_IL"),
        (identifier: "alb", expected: "sq", forLocalizationMatching: "alb"),
        (identifier: "deu-DE", expected: "de_DE", forLocalizationMatching: "de_DE"),
        (identifier: "en_UK", expected: "en_GB", forLocalizationMatching: "en_UK"),
        // CLDR language aliases
        (identifier: "mo-MD", expected: "ro_MD", forLocalizationMatching: "mo_MD"),
        (identifier: "mol", expected: "ro", forLocalizationMatching: "mo"),
        (identifier: "tl_PH", expected: "fil_PH", forLocalizationMatching: "tl_PH"),
        (identifier: "bih", expected: "bho", forLocalizationMatching: "bih"),
        // An alias with a script or a region fills in only what the identifier doesn't have
        (identifier: "sh", expected: "sr_Latn", forLocalizationMatching: "sh"),
        // "Cyrl" is kept, and then removed without the flag because it is the default script of "sr".
        (identifier: "sh-Cyrl-RS", expected: "sr_RS", forLocalizationMatching: "sh_Cyrl_RS"),
        (identifier: "prs", expected: "fa_AF", forLocalizationMatching: "prs"),
        (identifier: "prs_IR", expected: "fa_IR", forLocalizationMatching: "prs_IR"),
        (identifier: "sh_RS", expected: "sr_Latn_RS", forLocalizationMatching: "sh_RS"),
        (identifier: "sh_HR", expected: "sr_Latn_HR", forLocalizationMatching: "sh_HR"),
        (identifier: "sh_CS", expected: "sr_Latn_RS", forLocalizationMatching: "sh_CS"),
    ])
    func canonicalizingForLocalizationMatching(testCase: (identifier: String, expected: String, forLocalizationMatching: String)) {
        // The default script of the region is removed only when the region follows an underscore, as in "zh-Hans_CN".
        #expect(Locale.CanonicalizedIdentifier(canonicalizing: testCase.identifier).icuBaseName == testCase.expected)
        #expect(Locale.CanonicalizedIdentifier(canonicalizing: testCase.identifier, forLocalizationMatching: true).icuBaseName == testCase.forLocalizationMatching)
    }

    @Test func complexComponentsFromIdentifier() {
        struct ExpectedResult {
            let value: String?
            let showsInComponents: Bool
            
            init(_ value: String?, showsInComponents: Bool = true) { self.value = value; self.showsInComponents = showsInComponents }
        }
        
        func verify(id: String, language: ExpectedResult? = nil, script: ExpectedResult? = nil, languageRegion: ExpectedResult? = nil, region: ExpectedResult? = nil, calendar: ExpectedResult? = nil, numberingSystem: ExpectedResult? = nil, sourceLocation: SourceLocation = #_sourceLocation) {
            let locale = Locale(identifier: id)
            if let language = language?.value { #expect(locale.language.languageCode?.identifier == language, sourceLocation: sourceLocation) }
            if let script = script?.value { #expect(locale.language.script?.identifier == script, sourceLocation: sourceLocation) }
            if let languageRegion = languageRegion?.value { #expect(locale.language.region?.identifier == languageRegion, sourceLocation: sourceLocation) }
            if let region = region?.value { #expect(locale.region?.identifier == region, sourceLocation: sourceLocation) }
            if let calendar = calendar?.value { #expect(locale._calendarIdentifier.cldrIdentifier == calendar, sourceLocation: sourceLocation) }
            if let numberingSystem = numberingSystem?.value { #expect(locale.numberingSystem.identifier == numberingSystem, sourceLocation: sourceLocation) }

            let components = Locale.Components(identifier: id)
            if let language, language.showsInComponents { #expect(components.languageComponents.languageCode?.identifier == language.value, sourceLocation: sourceLocation) }
            if let script, script.showsInComponents { #expect(components.languageComponents.script == nil || components.languageComponents.script?.identifier == script.value, sourceLocation: sourceLocation) }
            if let languageRegion, languageRegion.showsInComponents { #expect(components.languageComponents.region?.identifier == languageRegion.value, sourceLocation: sourceLocation) }
            if let region, region.showsInComponents { #expect(components.region?.identifier == region.value, sourceLocation: sourceLocation) }
            if let calendar, calendar.showsInComponents { #expect(components.calendar?.cldrIdentifier == calendar.value, sourceLocation: sourceLocation) }
            if let numberingSystem, numberingSystem.showsInComponents { #expect(components.numberingSystem?.identifier == numberingSystem.value, sourceLocation: sourceLocation) }
        }
        
        verify(id: "en_US",           language: ExpectedResult("en"), languageRegion: ExpectedResult("US"), region: ExpectedResult("US", showsInComponents: false))
        verify(id: "en@rg=uszzzz",    language: ExpectedResult("en"), languageRegion: nil,      region: ExpectedResult("US"))
        verify(id: "en_US@rg=gbzzzz", language: ExpectedResult("en"), languageRegion: ExpectedResult("US"), region: ExpectedResult("GB"))
        verify(id: "en_GB@rg=uszzzz", language: ExpectedResult("en"), languageRegion: ExpectedResult("GB"), region: ExpectedResult("US"))
        
        verify(id: "en_US",                           language: ExpectedResult("en"), languageRegion: ExpectedResult("US"), calendar: ExpectedResult("gregorian", showsInComponents: false))
        verify(id: "en_US@calendar=gregorian",        language: ExpectedResult("en"), languageRegion: ExpectedResult("US"), calendar: ExpectedResult("gregorian"))
        verify(id: "en_US@calendar=buddhist",         language: ExpectedResult("en"), languageRegion: ExpectedResult("US"), calendar: ExpectedResult("buddhist"))
        verify(id: "ar_SA",                           language: ExpectedResult("ar"), languageRegion: ExpectedResult("SA"), calendar: ExpectedResult("islamic-umalqura", showsInComponents: false))
        verify(id: "ar_SA@calendar=islamic-umalqura", language: ExpectedResult("ar"), languageRegion: ExpectedResult("SA"), calendar: ExpectedResult("islamic-umalqura"))
        verify(id: "ar_SA@calendar=gregorian",        language: ExpectedResult("ar"), languageRegion: ExpectedResult("SA"), calendar: ExpectedResult("gregorian"))

        // The default numbering system comes from the language, script and region. It is not in the
        // identifier, so it does not show up in Locale.Components.
        verify(id: "en_US",   language: ExpectedResult("en"),  numberingSystem: ExpectedResult("latn",    showsInComponents: false)) // default fallback
        verify(id: "ff_Adlm", language: ExpectedResult("ff"),  numberingSystem: ExpectedResult("adlm",    showsInComponents: false)) // script-specific
        verify(id: "ar_BH",   language: ExpectedResult("ar"),  numberingSystem: ExpectedResult("arab",    showsInComponents: false)) // region-specific
        verify(id: "ar_SA",   language: ExpectedResult("ar"),  numberingSystem: ExpectedResult("arab",    showsInComponents: false)) // region-specific
        verify(id: "ar_AE",   language: ExpectedResult("ar"),  numberingSystem: ExpectedResult("latn",    showsInComponents: false)) // region not listed -> default
        verify(id: "ckb",     language: ExpectedResult("ckb"), numberingSystem: ExpectedResult("arab",    showsInComponents: false)) // language-only
        verify(id: "fa",      language: ExpectedResult("fa"),  numberingSystem: ExpectedResult("arabext", showsInComponents: false)) // language-only
        verify(id: "ccp",     language: ExpectedResult("ccp"), numberingSystem: ExpectedResult("cakm",    showsInComponents: false)) // language-only
        verify(id: "my",      language: ExpectedResult("my"),  numberingSystem: ExpectedResult("mymr",    showsInComponents: false)) // language-only
        verify(id: "nqo",     language: ExpectedResult("nqo"), numberingSystem: ExpectedResult("nkoo",    showsInComponents: false)) // language-only
        verify(id: "dz",      language: ExpectedResult("dz"),  numberingSystem: ExpectedResult("tibt",    showsInComponents: false)) // language-only

        // In each pair, the default for the script must take precedence over the default for the language only.
        verify(id: "mni",      language: ExpectedResult("mni"), numberingSystem: ExpectedResult("beng", showsInComponents: false))
        verify(id: "mni_Mtei", language: ExpectedResult("mni"), numberingSystem: ExpectedResult("mtei", showsInComponents: false))
        verify(id: "sat",      language: ExpectedResult("sat"), numberingSystem: ExpectedResult("olck", showsInComponents: false))
        verify(id: "sat_Deva", language: ExpectedResult("sat"), numberingSystem: ExpectedResult("deva", showsInComponents: false))

        // If the identifier has a numbering system, `Locale` uses it in place of the default, and it shows up in Components.
        verify(id: "ff_Adlm@numbers=latn", language: ExpectedResult("ff"), numberingSystem: ExpectedResult("latn"))
    }

#if !FOUNDATION_FRAMEWORK
    @Test(arguments: [
        // (language tag, Locale.current.identifier, Locale.preferredLanguages)
        ("ru-RU", "ru_RU", ["ru-RU"]),
        ("de-CH", "de_CH", ["de-CH"]),
        ("es-419", "es_419", ["es-419"]),
        ("sr-Latn-RS", "sr-Latn_RS", ["sr-Latn-RS"]),
        ("zh-Hant-TW", "zh_TW", ["zh-Hant-TW"]),
        ("zh-Hans-CN", "zh_CN", ["zh-Hans-CN"]),
        ("iw-IL", "he_IL", ["he-IL"]),
        ("en-US-u-fw-mon", "en_US@fw=mon", ["en-US-u-fw-mon"]),
    ])
    func currentFromLanguageTag(tag: String, identifier: String, languages: [String]) {
        let prefs = LocalePreferences(languageTag: tag)
        #expect(prefs.languages == languages)
        let locale = Locale.localeAsIfCurrent(name: nil, overrides: prefs, disableBundleMatching: true)
        #expect(locale.identifier == identifier)
    }

    @Test(arguments: [
        // (system properties, device language tag)
        (["persist.sys.locale": "ru-RU", "persist.sys.language": "de", "ro.product.locale": "en-US"], "ru-RU"),
        // The factory default applies until the user picks a language.
        (["ro.product.locale": "en-US"], "en-US"),
        // A device upgraded from Android 5 that kept its language.
        (["persist.sys.language": "de", "persist.sys.country": "CH", "ro.product.locale": "en-US"], "de-CH"),
        (["persist.sys.language": "es", "ro.product.locale": "en-US"], "es"),
        (["ro.product.locale.language": "fr", "ro.product.locale.region": "CA"], "fr-CA"),
        ([:], "en-US"),
    ])
    func androidLanguageTagOrder(properties: [String: String], tag: String) {
        #expect(LocaleCache.androidLanguageTag { properties[$0] } == tag)
    }
#endif

    /// One call to `Locale.fallbackLocalizations(forAvailableLocalizations:preferredLocalizations:)` with a single preferred language, and the result it should produce.
    ///
    /// The cases are not written out one by one. Each `TestSet` below is a table that is expanded into many cases by `all`:
    ///
    /// - `available` holds six lists of available localizations.
    /// - `rows` has one row per preferred language. Each row holds six expected results, one for each list in `available`, in the same order. A `nil` result means no localization should be chosen.
    ///
    /// So the cell in row R, column N of a table is the expected result for preferring R's language when only list N is available. Reading across a row shows how one language behaves as the available localizations change.
    ///
    /// For example, in this row of a table
    ///
    ///     ("es-MX", [["Spanish"], ["es_MX", "es"], ["es_419", "es"], ...])
    ///
    /// the first cell says that with the first available list, preferring "es-MX" gives ["Spanish"]. The second cell says that with the second list, it gives ["es_MX", "es"].
    ///
    /// The `base`, `A` and `B` tables use different available lists and different preferred languages. Comments within a table's `rows` say where its cases came from, and a trailing comment on a row applies to that row only.
    fileprivate struct SingleFallbackTestCase: CustomTestStringConvertible, Sendable {
        /// The name of the table this case came from: "base", "A" or "B".
        let testSet: String
        /// The 1-based position of `available` within its table's six lists. It is also the 1-based column of the expected result within each row.
        let localeList: Int
        let available: [String]
        /// The only preferred language.
        let language: String
        /// The expected result, or nil if no localization should be chosen.
        let expected: [String]?

        /// Identifies the case in test output, for example "A set, list 3, zh_HK".
        var testDescription: String {
            "\(testSet) set, list \(localeList), \(language)"
        }

        private typealias Row = (language: String, expected: [[String]?])

        /// A table of cases that share the same six available lists. `rows[i].expected[j]` is the expected result for preferring `rows[i].language` with only `available[j]` available.
        private struct TestSet {
            let name: String
            let available: [[String]]
            let rows: [Row]
        }

        /// Every cell of every table, as an individual test case. The order is table, then available list, then language.
        static let all: [SingleFallbackTestCase] = [baseSet, aSet, bSet].flatMap { testSet in
            testSet.available.indices.flatMap { list in
                testSet.rows.map { row in
                    SingleFallbackTestCase(testSet: testSet.name, localeList: list + 1, available: testSet.available[list], language: row.language, expected: row.expected[list])
                }
            }
        }

        private static let baseSet = TestSet(
            name: "base",
            available: [
                ["Arabic", "Danish", "Dutch", "English", "Finnish", "French", "German", "Italian", "Japanese", "Korean", "Norwegian", "Polish", "Portuguese", "Russian", "Spanish", "Swedish", "Thai", "Turkish", "ca", "cs", "el", "he", "hr", "hu", "id", "ms", "ro", "sk", "uk", "vi", "zh_CN", "zh_TW"],
                ["ar", "ca", "cs", "da", "de", "el", "en", "en_AU", "en_GB", "es", "es_MX", "fi", "fr", "fr_CA", "he", "hr", "hu", "id", "it", "ja", "ko", "ms", "nl", "no", "pl", "pt", "pt_PT", "ro", "ru", "sk", "sv", "th", "tr", "uk", "vi", "zh_CN", "zh_HK", "zh_TW"],
                ["ar", "ca", "cs", "da", "de", "el", "en", "en_AU", "en_CA", "en_GB", "es", "es_419", "fi", "fr", "fr_CA", "fr_FR", "he", "hr", "hu", "id", "it", "it_CH", "ja", "ko", "ms", "nb", "nl", "pl", "pt", "pt_BR", "pt_PT", "ro", "ru", "sk", "sv", "th", "tr", "uk", "vi", "zh_CN", "zh_HK", "zh_MO", "zh_TW"],
                ["en", "en_AU", "en_CA", "en_GB", "en_IN", "en_US", "es", "es_419", "es_MX", "fr", "fr_CA", "fr_CH", "fr_FR", "it", "it_CH", "it_IT", "nl", "nl_BE", "nl_NL", "pt", "pt_BR", "ro", "ro_MD", "ro_RO", "zh_Hans", "zh_Hant", "zh_Hant_HK"],
                ["en", "en_001", "en_AU", "en_GB", "es", "es_ES", "es_MX", "zh_CN", "zh_Hans", "zh_Hant", "zh_TW", "yi", "fil", "haw", "tlh", "sr", "sr-Latn"],
                ["en", "en_001", "en_150", "en_AU", "en_GB", "es", "es_419", "es_ES", "es_MX", "zh_CN", "zh_Hans", "zh_Hant", "zh_Hant_HK", "zh_HK", "zh_TW", "iw", "in", "mo", "tl"],
            ],
            rows: [
                ("zh",                 [["zh_CN"],      ["zh_CN"],                ["zh_CN"],                   ["zh_Hans"],               ["zh_Hans"],                        ["zh_Hans"]]),
                ("zh-Hans",            [["zh_CN"],      ["zh_CN"],                ["zh_CN"],                   ["zh_Hans"],               ["zh_Hans"],                        ["zh_Hans"]]),
                ("zh-Hant",            [["zh_TW"],      ["zh_TW"],                ["zh_TW"],                   ["zh_Hant"],               ["zh_Hant"],                        ["zh_Hant"]]),
                ("zh-Hans-CN",         [["zh_CN"],      ["zh_CN"],                ["zh_CN"],                   ["zh_Hans"],               ["zh_CN", "zh_Hans"],               ["zh_CN", "zh_Hans"]]),
                ("zh-Hans-SG",         [["zh_CN"],      ["zh_CN"],                ["zh_CN"],                   ["zh_Hans"],               ["zh_Hans"],                        ["zh_Hans"]]),
                ("zh-Hant-TW",         [["zh_TW"],      ["zh_TW"],                ["zh_TW"],                   ["zh_Hant"],               ["zh_TW", "zh_Hant"],               ["zh_TW", "zh_Hant"]]),
                ("zh-Hant-HK",         [["zh_TW"],      ["zh_HK", "zh_TW"],       ["zh_HK", "zh_TW"],          ["zh_Hant_HK", "zh_Hant"], ["zh_Hant"],                        ["zh_Hant_HK", "zh_HK", "zh_TW", "zh_Hant"]]),
                ("zh-Hant-MO",         [["zh_TW"],      ["zh_HK", "zh_TW"],       ["zh_MO", "zh_HK", "zh_TW"], ["zh_Hant_HK", "zh_Hant"], ["zh_Hant"],                        ["zh_Hant_HK", "zh_HK", "zh_TW", "zh_Hant"]]),
                ("zh-Hans-HK",         [["zh_CN"],      ["zh_CN"],                ["zh_CN"],                   ["zh_Hans"],               ["zh_Hans"],                        ["zh_Hans"]]),
                ("zh-CN",              [["zh_CN"],      ["zh_CN"],                ["zh_CN"],                   ["zh_Hans"],               ["zh_CN", "zh_Hans"],               ["zh_CN", "zh_Hans"]]),
                ("zh-SG",              [["zh_CN"],      ["zh_CN"],                ["zh_CN"],                   ["zh_Hans"],               ["zh_Hans"],                        ["zh_Hans"]]),
                ("zh-TW",              [["zh_TW"],      ["zh_TW"],                ["zh_TW"],                   ["zh_Hant"],               ["zh_TW", "zh_Hant"],               ["zh_TW", "zh_Hant"]]),
                ("zh-HK",              [["zh_TW"],      ["zh_HK", "zh_TW"],       ["zh_HK", "zh_TW"],          ["zh_Hant_HK", "zh_Hant"], ["zh_Hant"],                        ["zh_HK", "zh_Hant_HK", "zh_TW", "zh_Hant"]]),
                ("zh-MO",              [["zh_TW"],      ["zh_HK", "zh_TW"],       ["zh_MO", "zh_HK", "zh_TW"], ["zh_Hant_HK", "zh_Hant"], ["zh_Hant"],                        ["zh_Hant_HK", "zh_HK", "zh_TW", "zh_Hant"]]),
                ("yue-CN",             [["zh_CN"],      ["zh_CN"],                ["zh_CN"],                   ["zh_Hans"],               ["zh_Hans"],                        ["zh_Hans"]]), // rdar://30671866 should 5/6 be zh_CN?
                ("yue-HK",             [["zh_TW"],      ["zh_HK", "zh_TW"],       ["zh_HK", "zh_TW"],          ["zh_Hant_HK", "zh_Hant"], ["zh_Hant"],                        ["zh_Hant_HK", "zh_HK", "zh_TW", "zh_Hant"]]),
                ("yue-Hans",           [["zh_CN"],      ["zh_CN"],                ["zh_CN"],                   ["zh_Hans"],               ["zh_Hans"],                        ["zh_Hans"]]),
                ("yue-Hant",           [["zh_TW"],      ["zh_HK", "zh_TW"],       ["zh_HK", "zh_TW"],          ["zh_Hant_HK", "zh_Hant"], ["zh_Hant"],                        ["zh_Hant_HK", "zh_HK", "zh_TW", "zh_Hant"]]),
                ("en",                 [["English"],    ["en"],                   ["en"],                      ["en"],                    ["en"],                             ["en"]]),
                ("en-US",              [["English"],    ["en"],                   ["en"],                      ["en_US", "en"],           ["en"],                             ["en"]]),
                ("en_US",              [["English"],    ["en"],                   ["en"],                      ["en_US", "en"],           ["en"],                             ["en"]]),
                ("en-CN",              [["English"],    ["en"],                   ["en"],                      ["en"],                    ["en"],                             ["en"]]),
                ("en-JP",              [["English"],    ["en"],                   ["en"],                      ["en"],                    ["en"],                             ["en"]]),
                ("en-TW",              [["English"],    ["en"],                   ["en"],                      ["en"],                    ["en"],                             ["en"]]),
                ("en-TR",              [["English"],    ["en"],                   ["en"],                      ["en"],                    ["en"],                             ["en"]]),
                ("en-001",             [["English"],    ["en"],                   ["en"],                      ["en"],                    ["en_001", "en"],                   ["en_001", "en"]]),
                ("en-CA",              [["English"],    ["en"],                   ["en_CA", "en"],             ["en_CA", "en"],           ["en"],                             ["en"]]),
                ("en-IL",              [["English"],    ["en"],                   ["en"],                      ["en"],                    ["en_001", "en"],                   ["en_001", "en"]]),
                ("en-GB",              [["English"],    ["en_GB", "en"],          ["en_GB", "en"],             ["en_GB", "en"],           ["en_GB", "en_001", "en"],          ["en_GB", "en_001", "en"]]),
                ("en-IN",              [["English"],    ["en_GB", "en"],          ["en_GB", "en"],             ["en_IN", "en_GB", "en"],  ["en_GB", "en_001", "en"],          ["en_GB", "en_001", "en"]]),
                ("en-BD",              [["English"],    ["en_GB", "en"],          ["en_GB", "en"],             ["en_GB", "en"],           ["en_GB", "en_001", "en"],          ["en_GB", "en_001", "en"]]),
                ("en-LK",              [["English"],    ["en_GB", "en"],          ["en_GB", "en"],             ["en_GB", "en"],           ["en_GB", "en_001", "en"],          ["en_GB", "en_001", "en"]]),
                ("en-GG",              [["English"],    ["en_GB", "en"],          ["en_GB", "en"],             ["en_GB", "en"],           ["en_GB", "en_001", "en"],          ["en_GB", "en_001", "en"]]),
                ("en-HK",              [["English"],    ["en_GB", "en"],          ["en_GB", "en"],             ["en_GB", "en"],           ["en_GB", "en_001", "en"],          ["en_GB", "en_001", "en"]]),
                ("en-IE",              [["English"],    ["en_GB", "en"],          ["en_GB", "en"],             ["en_GB", "en"],           ["en_GB", "en_001", "en"],          ["en_GB", "en_001", "en"]]),
                ("en-JM",              [["English"],    ["en_GB", "en"],          ["en_GB", "en"],             ["en_GB", "en"],           ["en_GB", "en_001", "en"],          ["en_GB", "en_001", "en"]]),
                ("en-MO",              [["English"],    ["en_GB", "en"],          ["en_GB", "en"],             ["en_GB", "en"],           ["en_GB", "en_001", "en"],          ["en_GB", "en_001", "en"]]),
                ("en-MT",              [["English"],    ["en_GB", "en"],          ["en_GB", "en"],             ["en_GB", "en"],           ["en_GB", "en_001", "en"],          ["en_GB", "en_001", "en"]]),
                ("en-PK",              [["English"],    ["en_GB", "en"],          ["en_GB", "en"],             ["en_GB", "en"],           ["en_GB", "en_001", "en"],          ["en_GB", "en_001", "en"]]),
                ("en-SG",              [["English"],    ["en_GB", "en"],          ["en_GB", "en"],             ["en_GB", "en"],           ["en_GB", "en_001", "en"],          ["en_GB", "en_001", "en"]]),
                ("en-VG",              [["English"],    ["en_GB", "en"],          ["en_GB", "en"],             ["en_GB", "en"],           ["en_GB", "en_001", "en"],          ["en_GB", "en_001", "en"]]),
                ("en-ZA",              [["English"],    ["en_GB", "en"],          ["en_GB", "en"],             ["en_GB", "en"],           ["en_GB", "en_001", "en"],          ["en_GB", "en_001", "en"]]),
                ("en-AU",              [["English"],    ["en_AU", "en_GB", "en"], ["en_AU", "en_GB", "en"],    ["en_AU", "en_GB", "en"],  ["en_AU", "en_GB", "en_001", "en"], ["en_AU", "en_GB", "en_001", "en"]]),
                ("en-NZ",              [["English"],    ["en_AU", "en_GB", "en"], ["en_AU", "en_GB", "en"],    ["en_AU", "en_GB", "en"],  ["en_AU", "en_GB", "en_001", "en"], ["en_AU", "en_GB", "en_001", "en"]]),
                ("en-WS",              [["English"],    ["en_AU", "en_GB", "en"], ["en_AU", "en_GB", "en"],    ["en_AU", "en_GB", "en"],  ["en_AU", "en_GB", "en_001", "en"], ["en_AU", "en_GB", "en_001", "en"]]),
                ("en-150",             [["English"],    ["en_GB", "en"],          ["en_GB", "en"],             ["en_GB", "en"],           ["en_GB", "en_001", "en"],          ["en_150", "en_GB", "en_001", "en"]]),
                ("en-FR",              [["English"],    ["en_GB", "en"],          ["en_GB", "en"],             ["en_GB", "en"],           ["en_GB", "en_001", "en"],          ["en_150", "en_GB", "en_001", "en"]]),
                ("en-BE",              [["English"],    ["en_GB", "en"],          ["en_GB", "en"],             ["en_GB", "en"],           ["en_GB", "en_001", "en"],          ["en_150", "en_GB", "en_001", "en"]]),
                ("en-Latn",            [["English"],    ["en"],                   ["en"],                      ["en"],                    ["en"],                             ["en"]]),
                ("en-Latn-US",         [["English"],    ["en"],                   ["en"],                      ["en"],                    ["en"],                             ["en"]]),
                ("en-US-POSIX",        [["English"],    ["en"],                   ["en"],                      ["en_US", "en"],           ["en"],                             ["en"]]),
                ("en-Latn-US-POSIX",   [["English"],    ["en"],                   ["en"],                      ["en"],                    ["en"],                             ["en"]]),
                ("en-u-ca-hebrew",     [["English"],    ["en"],                   ["en"],                      ["en"],                    ["en"],                             ["en"]]),
                ("en@calendar=hebrew", [["English"],    ["en"],                   ["en"],                      ["en"],                    ["en"],                             ["en"]]),
                ("en-",                [["English"],    ["en"],                   ["en"],                      ["en"],                    ["en"],                             ["en"]]),
                ("en_",                [["English"],    ["en"],                   ["en"],                      ["en"],                    ["en"],                             ["en"]]),
                ("es",                 [["Spanish"],    ["es"],                   ["es"],                      ["es"],                    ["es"],                             ["es"]]),
                ("es-ES",              [["Spanish"],    ["es"],                   ["es"],                      ["es"],                    ["es_ES", "es"],                    ["es_ES", "es"]]),
                ("es-419",             [["Spanish"],    ["es"],                   ["es_419", "es"],            ["es_419", "es"],          ["es"],                             ["es_419", "es"]]),
                ("es-MX",              [["Spanish"],    ["es_MX", "es"],          ["es_419", "es"],            ["es_MX", "es_419", "es"], ["es_MX", "es"],                    ["es_MX", "es_419", "es"]]),
                ("es-AR",              [["Spanish"],    ["es"],                   ["es_419", "es"],            ["es_419", "es"],          ["es"],                             ["es_419", "es"]]),
                ("es-BO",              [["Spanish"],    ["es"],                   ["es_419", "es"],            ["es_419", "es"],          ["es"],                             ["es_419", "es"]]), // rdar://34459988
                ("es-BR",              [["Spanish"],    ["es"],                   ["es_419", "es"],            ["es_419", "es"],          ["es"],                             ["es_419", "es"]]),
                ("es-BZ",              [["Spanish"],    ["es"],                   ["es_419", "es"],            ["es_419", "es"],          ["es"],                             ["es_419", "es"]]),
                ("es-AG",              [["Spanish"],    ["es"],                   ["es_419", "es"],            ["es_419", "es"],          ["es"],                             ["es_419", "es"]]),
                ("es-AW",              [["Spanish"],    ["es"],                   ["es_419", "es"],            ["es_419", "es"],          ["es"],                             ["es_419", "es"]]),
                ("es-CA",              [["Spanish"],    ["es"],                   ["es_419", "es"],            ["es_419", "es"],          ["es"],                             ["es_419", "es"]]),
                ("es-CW",              [["Spanish"],    ["es"],                   ["es_419", "es"],            ["es_419", "es"],          ["es"],                             ["es_419", "es"]]),
                ("es-SX",              [["Spanish"],    ["es"],                   ["es_419", "es"],            ["es_419", "es"],          ["es"],                             ["es_419", "es"]]),
                ("es-TT",              [["Spanish"],    ["es"],                   ["es_419", "es"],            ["es_419", "es"],          ["es"],                             ["es_419", "es"]]),
                ("es-Latn",            [["Spanish"],    ["es"],                   ["es"],                      ["es"],                    ["es"],                             ["es"]]),
                ("es-Latn-MX",         [["Spanish"],    ["es"],                   ["es"],                      ["es"],                    ["es"],                             ["es"]]),
                ("pt",                 [["Portuguese"], ["pt"],                   ["pt"],                      ["pt"],                    nil,                                nil]),
                ("pt-BR",              [["Portuguese"], ["pt"],                   ["pt_BR", "pt"],             ["pt_BR", "pt"],           nil,                                nil]),
                ("pt-PT",              [["Portuguese"], ["pt_PT", "pt"],          ["pt_PT", "pt"],             ["pt"],                    nil,                                nil]),
                ("pt-MO",              [["Portuguese"], ["pt_PT", "pt"],          ["pt_PT", "pt"],             ["pt"],                    nil,                                nil]),
                ("pt-CH",              [["Portuguese"], ["pt_PT", "pt"],          ["pt_PT", "pt"],             ["pt"],                    nil,                                nil]),
                ("pt-FR",              [["Portuguese"], ["pt_PT", "pt"],          ["pt_PT", "pt"],             ["pt"],                    nil,                                nil]),
                ("pt-GQ",              [["Portuguese"], ["pt_PT", "pt"],          ["pt_PT", "pt"],             ["pt"],                    nil,                                nil]),
                ("pt-LU",              [["Portuguese"], ["pt_PT", "pt"],          ["pt_PT", "pt"],             ["pt"],                    nil,                                nil]),
                ("fr",                 [["French"],     ["fr"],                   ["fr"],                      ["fr"],                    nil,                                nil]),
                ("fr-FR",              [["French"],     ["fr"],                   ["fr_FR", "fr"],             ["fr_FR", "fr"],           nil,                                nil]),
                ("fr-CA",              [["French"],     ["fr_CA", "fr"],          ["fr_CA", "fr"],             ["fr_CA", "fr"],           nil,                                nil]),
                ("fr-CH",              [["French"],     ["fr"],                   ["fr"],                      ["fr_CH", "fr"],           nil,                                nil]),
                ("ar",                 [["Arabic"],     ["ar"],                   ["ar"],                      nil,                       nil,                                nil]),
                ("da",                 [["Danish"],     ["da"],                   ["da"],                      nil,                       nil,                                nil]),
                ("nl",                 [["Dutch"],      ["nl"],                   ["nl"],                      ["nl"],                    nil,                                nil]),
                ("nl-BE",              [["Dutch"],      ["nl"],                   ["nl"],                      ["nl_BE", "nl"],           nil,                                nil]),
                ("fi",                 [["Finnish"],    ["fi"],                   ["fi"],                      nil,                       nil,                                nil]),
                ("de",                 [["German"],     ["de"],                   ["de"],                      nil,                       nil,                                nil]),
                ("it",                 [["Italian"],    ["it"],                   ["it"],                      ["it"],                    nil,                                nil]),
                ("it_CH",              [["Italian"],    ["it"],                   ["it_CH", "it"],             ["it_CH", "it"],           nil,                                nil]), // rdar://35829322
                ("it_IT",              [["Italian"],    ["it"],                   ["it"],                      ["it_IT", "it"],           nil,                                nil]), // rdar://35829322
                ("it_VA",              [["Italian"],    ["it"],                   ["it"],                      ["it"],                    nil,                                nil]), // rdar://35829322
                ("ja",                 [["Japanese"],   ["ja"],                   ["ja"],                      nil,                       nil,                                nil]),
                ("ko",                 [["Korean"],     ["ko"],                   ["ko"],                      nil,                       nil,                                nil]),
                ("nb",                 [["Norwegian"],  ["no"],                   ["nb"],                      nil,                       nil,                                nil]),
                ("no",                 [["Norwegian"],  ["no"],                   ["nb"],                      nil,                       nil,                                nil]),
                ("pl",                 [["Polish"],     ["pl"],                   ["pl"],                      nil,                       nil,                                nil]),
                ("ru",                 [["Russian"],    ["ru"],                   ["ru"],                      nil,                       nil,                                nil]),
                ("sv",                 [["Swedish"],    ["sv"],                   ["sv"],                      nil,                       nil,                                nil]),
                ("th",                 [["Thai"],       ["th"],                   ["th"],                      nil,                       nil,                                nil]),
                ("tr",                 [["Turkish"],    ["tr"],                   ["tr"],                      nil,                       nil,                                nil]),
                ("ca",                 [["ca"],         ["ca"],                   ["ca"],                      nil,                       nil,                                nil]),
                ("cs",                 [["cs"],         ["cs"],                   ["cs"],                      nil,                       nil,                                nil]),
                ("el",                 [["el"],         ["el"],                   ["el"],                      nil,                       nil,                                nil]),
                ("he",                 [["he"],         ["he"],                   ["he"],                      nil,                       nil,                                ["iw"]]),
                ("iw",                 [["he"],         ["he"],                   ["he"],                      nil,                       nil,                                ["iw"]]),
                ("hr",                 [["hr"],         ["hr"],                   ["hr"],                      nil,                       nil,                                nil]),
                ("hu",                 [["hu"],         ["hu"],                   ["hu"],                      nil,                       nil,                                nil]),
                ("id",                 [["id"],         ["id"],                   ["id"],                      nil,                       nil,                                ["in"]]),
                ("in",                 [["id"],         ["id"],                   ["id"],                      nil,                       nil,                                ["in"]]),
                ("ms",                 [["ms"],         ["ms"],                   ["ms"],                      nil,                       nil,                                nil]),
                ("ro",                 [["ro"],         ["ro"],                   ["ro"],                      ["ro"],                    nil,                                ["mo"]]),
                ("mo",                 [["ro"],         ["ro"],                   ["ro"],                      ["ro"],                    nil,                                ["mo"]]),
                ("sk",                 [["sk"],         ["sk"],                   ["sk"],                      nil,                       nil,                                nil]),
                ("uk",                 [["uk"],         ["uk"],                   ["uk"],                      nil,                       nil,                                nil]),
                ("vi",                 [["vi"],         ["vi"],                   ["vi"],                      nil,                       nil,                                nil]),
                ("yi",                 [nil,            nil,                      nil,                         nil,                       ["yi"],                             nil]),
                ("ji",                 [nil,            nil,                      nil,                         nil,                       ["yi"],                             nil]),
                ("fil",                [nil,            nil,                      nil,                         nil,                       ["fil"],                            ["tl"]]),
                ("tl",                 [nil,            nil,                      nil,                         nil,                       ["fil"],                            ["tl"]]),
                ("haw",                [nil,            nil,                      nil,                         nil,                       ["haw"],                            nil]),
                ("sr",                 [nil,            nil,                      nil,                         nil,                       ["sr"],                             nil]),
                ("sr-Cyrl",            [nil,            nil,                      nil,                         nil,                       ["sr"],                             nil]),
                ("sr-Latn",            [nil,            nil,                      nil,                         nil,                       ["sr-Latn"],                        nil]),
                ("tlh",                [nil,            nil,                      nil,                         nil,                       ["tlh"],                            nil]),
                ("Default@2x",         [nil,            nil,                      nil,                         nil,                       nil,                                nil]),
                ("default",            [nil,            nil,                      nil,                         nil,                       nil,                                nil]),
                ("root",               [nil,            nil,                      nil,                         nil,                       nil,                                nil]),
                ("",                   [nil,            nil,                      nil,                         nil,                       nil,                                nil]),
                ("_US",                [nil,            nil,                      nil,                         nil,                       nil,                                nil]),
                ("-US",                [nil,            nil,                      nil,                         nil,                       nil,                                nil]),
                ("-u-ca-hebrew",       [nil,            nil,                      nil,                         nil,                       nil,                                nil]),
                ("-u-ca-hebrew",       [nil,            nil,                      nil,                         nil,                       nil,                                nil]),
                ("@calendar=hebrew",   [nil,            nil,                      nil,                         nil,                       nil,                                nil]),
            ]
        )

        // tests from rdar://21518031
        private static let aSet = TestSet(
            name: "A",
            available: [
                ["en", "fr", "no", "zh-Hant"],
                ["en", "fr", "nb", "zh_TW", "zh_CN", "zh-Hant"],
                ["en", "en_IN", "en_GB", "fr", "de", "zh_TW"],
                ["Spanish", "es_MX", "English", "en_GB"],
                ["en", "fr", "de", "pt", "pt_PT"],
                ["en", "no", "no_NO", "pt_PT"],
            ],
            rows: [
                ("zh-Hant", [["zh-Hant"], ["zh-Hant"], ["zh_TW"],                nil,                  nil,             nil]),
                ("zh_Hant", [["zh-Hant"], ["zh-Hant"], ["zh_TW"],                nil,                  nil,             nil]),
                ("zh_HK",   [["zh-Hant"], ["zh-Hant"], ["zh_TW"],                nil,                  nil,             nil]),
                ("en_IN",   [["en"],      ["en"],      ["en_IN", "en_GB", "en"], ["en_GB", "English"], ["en"],          ["en"]]),
                ("es_MX",   [nil,         nil,         nil,                      ["es_MX", "Spanish"], nil,             nil]),
                ("pt_PT",   [nil,         nil,         nil,                      nil,                  ["pt_PT", "pt"], ["pt_PT"]]),
                ("pt",      [nil,         nil,         nil,                      nil,                  ["pt"],          ["pt_PT"]]),
                ("no",      [["no"],      ["nb"],      nil,                      nil,                  nil,             ["no"]]),
                ("no_NO",   [["no"],      ["nb"],      nil,                      nil,                  nil,             ["no_NO", "no"]]),
                ("nb",      [["no"],      ["nb"],      nil,                      nil,                  nil,             ["no_NO", "no"]]),
                ("nb_NO",   [["no"],      ["nb"],      nil,                      nil,                  nil,             ["no_NO", "no"]]),
            ]
        )

        // tests from log attached to rdar://21682790
        private static let bSet = TestSet(
            name: "B",
            available: [
                ["ar", "Base", "ca", "cs", "da", "Dutch", "el", "English", "es_MX", "fi", "French", "German", "he", "hr", "hu", "id", "Italian", "Japanese", "ko", "ms", "no", "pl", "pt", "pt_PT", "ro", "ru", "sk", "Spanish", "sv", "th", "tr", "uk", "vi", "zh_CN", "zh_TW"],
                ["ar", "ca", "cs", "da", "Dutch", "el", "English", "es_MX", "fi", "French", "German", "he", "hr", "hu", "id", "Italian", "Japanese", "ko", "ms", "no", "pl", "pt", "pt_PT", "ro", "ru", "sk", "Spanish", "sv", "th", "tr", "uk", "vi", "zh_CN", "zh_TW"],
                ["ar", "ca", "cs", "da", "de", "el", "en", "es", "es_MX", "fi", "French", "he", "hr", "hu", "id", "Italian", "ja", "ko", "ms", "nl", "no", "pl", "pt", "pt_PT", "ro", "ru", "sk", "sv", "th", "tr", "uk", "vi", "zh_CN", "zh_TW"],
                ["ar", "ca", "cs", "da", "de", "el", "en", "es", "es_MX", "fi", "fr", "he", "hr", "hu", "id", "it", "ja", "ko", "ms", "nl", "no", "pl", "pt", "pt_PT", "ro", "ru", "sk", "sv", "th", "tr", "uk", "vi", "zh_CN", "zh_TW"],
                ["en"],
                ["English"],
            ],
            rows: [
                // Prefs 1, logged with sets B1-B3
                ("en",      [["English"], ["English"], ["en"], ["en"], ["en"], ["English"]]),
                ("es",      [["Spanish"], ["Spanish"], ["es"], ["es"], nil,    nil]),
                // Prefs 2, logged with sets B1-B6
                ("English", [["English"], ["English"], ["en"], ["en"], ["en"], ["English"]]),
                ("Spanish", [["Spanish"], ["Spanish"], ["es"], ["es"], nil,    nil]),
            ]
        )
    }

    @Test(arguments: SingleFallbackTestCase.all)
    func fallbackLocalizationsSingle(testCase: SingleFallbackTestCase) {
        #expect(Locale.fallbackLocalizations(forAvailableLocalizations: testCase.available, preferredLocalizations: [testCase.language]) == testCase.expected)
    }

    @Test(arguments: [
        // tests for multiple prefs sets
        (available: ["en", "en_GB", "pt", "pt_PT", "zh_CN", "zh_Hant"], preferred: ["tlh", "zh_HK", "zh_SG", "zh_Hans", "pt_BR", "pt_PT", "en_IN", "en"], expected: ["zh_Hant"]),
        // tests from first pass at rdar://22012864, 2015-11-18
        (available: ["fr-FR", "en-US", "en-GB"], preferred: ["fr-CH"],                expected: ["fr-FR"]),
        (available: ["es-es", "fr-fr"],          preferred: ["fr-US", "fr", "en-US"], expected: ["fr-fr"]),
        (available: ["es-es", "fr-fr", "fr"],    preferred: ["fr-US", "fr", "en-US"], expected: ["fr"]),
        // tests from second pass at rdar://22012864, 2015-12-08
        (available: ["en-US", "fr-FR", "de-DE", "es-ES", "es-419", "pt-PT", "pt-BR", "zh-CN", "zh-TW", "zh-HK", "ja-JP", "ko-KR"], preferred: ["fr-US", "en-US"], expected: ["fr-FR"]),
        // expected result changed from "en-US" to "de-CH" per rdar://26559053
        (available: ["de-CH", "en-US"],                                                       preferred: ["de-DE", "en-US"], expected: ["de-CH"]),
        (available: ["de-DE", "en-AU", "es-ES", "fr-FR", "hi-IN", "pt-BR", "zh-HK", "zh-TW"], preferred: ["fr-ES", "en-AU"], expected: ["fr-FR"]),
        (available: ["de-DE", "en-AU", "es-ES", "fr-FR", "hi-IN", "pt-BR", "zh-HK", "zh-TW"], preferred: ["de-IT", "en-AU"], expected: ["de-DE"]),
        (available: ["de-DE", "en-AU", "es-ES", "fr-FR", "hi-IN", "pt-BR", "zh-HK", "zh-TW"], preferred: ["hi-US", "en-AU"], expected: ["hi-IN"]),
        (available: ["de-DE", "en-AU", "es-ES", "fr-FR", "hi-IN", "pt-BR", "zh-HK", "zh-TW"], preferred: ["en-IN", "zh-HK"], expected: ["en-AU"]),
        (available: ["de-DE", "en-AU", "es-ES", "fr-FR", "hi-IN", "pt-BR", "zh-HK", "zh-TW"], preferred: ["pt-PT", "en-AU"], expected: ["en-AU"]),
        (available: ["de-DE", "en-AU", "es-ES", "fr-FR", "hi-IN", "pt-BR", "zh-HK", "zh-TW"], preferred: ["pt-PT", "ar"],    expected: ["pt-BR"]),
        (available: ["de-DE", "en-AU", "es-ES", "fr-FR", "hi-IN", "pt-BR", "zh-HK", "zh-TW"], preferred: ["zh-CN", "en-AU"], expected: ["en-AU"]),
        (available: ["de-DE", "en-AU", "es-ES", "fr-FR", "hi-IN", "pt-BR", "zh-CN", "zh-HK"], preferred: ["zh-TW", "en-AU"], expected: ["zh-HK"]),
        // rdar://22012864 and rdar://23815194
        (available: ["en", "en-GB", "fr", "es"], preferred: ["en-IN", "en-GB", "de", "fr"], expected: ["en-GB", "en"]),
        // rdar://23982460
        (available: ["zh-Hans", "zh-Hant", "zh-HK"], preferred: ["zh-Hans-US", "zh-HK", "en-US"], expected: ["zh-Hans"]),
        // rdar://25903891
        (available: ["zh-TW", "zh-CN", "zh-HK"], preferred: ["zh-Hans-HK", "zh-HK", "en"], expected: ["zh-CN"]),
        // rdar://26559053
        (available: ["unk", "en-US", "ar-SA"], preferred: ["ar-US"], expected: ["ar-SA"]),
        // rdar://30501523: first for comparison with zh, then the real test
        (available: ["zh-CN", "en-US"], preferred: ["zh", "zh_AC"], expected: ["zh-CN"]),
        // "yue" must not match "yue-CN": the default script for "yue" is Hant, and cross-script matching isn't allowed (rdar://66938404)
        (available: ["yue-CN", "en-US"], preferred: ["yue", "yue_AC"], expected: Optional<[String]>.none),
        // "yue-CN" still matches "yue_Hans" and "yue_CN", even with the change for rdar://66938404
        (available: ["yue-CN", "en-US"], preferred: ["yue", "yue_Hans"], expected: ["yue-CN"]),
        (available: ["yue-CN", "en-US"], preferred: ["yue", "yue_CN"],   expected: ["yue-CN"]),
        // Per rdar://30433534
        (
            available: ["nl_NL", "es_MX", "fr_FR", "zh_TW", "it_IT", "vi_VN", "fr_CH", "es_CL", "en_ZA", "ko_KR", "ca_ES", "ro_RO", "en_PH", "en_CA", "en_SG", "en_IN", "en_NZ", "it_CH", "fr_CA", "da_DK", "de_AT", "pt_BR", "yue_CN", "zh_CN", "sv_SE", "es_ES", "ar_SA", "hu_HU", "fr_BE", "en_GB", "ja_JP", "zh_HK", "fi_FI", "tr_TR", "nb_NO", "en_ID", "en_SA", "pl_PL", "ms_MY", "cs_CZ", "el_GR", "id_ID", "hr_HR", "en_AE", "he_IL", "ru_RU", "wuu_CN", "de_DE", "de_CH", "en_AU", "nl_BE", "th_TH", "pt_PT", "sk_SK", "en_US", "en_IE", "es_CO", "uk_UA", "es_US"],
            preferred: ["en-JP"],
            expected: ["en_US"]
        ),
        // Per rdar://30671866
        // should we also get "zh-CN" as a second option?
        (
            available: ["nl_NL", "es_MX", "fr_FR", "zh_TW", "it_IT", "vi_VN", "fr_CH", "es_CL", "en_ZA", "ko_KR", "ca_ES", "ro_RO", "en_PH", "en_CA", "en_SG", "en_IN", "en_NZ", "it_CH", "fr_CA", "da_DK", "de_AT", "pt_BR", "yue_CN", "zh_CN", "sv_SE", "es_ES", "ar_SA", "hu_HU", "fr_BE", "en_GB", "ja_JP", "zh_HK", "fi_FI", "tr_TR", "nb_NO", "en_ID", "en_SA", "pl_PL", "ms_MY", "cs_CZ", "el_GR", "id_ID", "hr_HR", "en_AE", "he_IL", "ru_RU", "wuu_CN", "de_DE", "de_CH", "en_AU", "nl_BE", "th_TH", "pt_PT", "sk_SK", "en_US", "en_IE", "es_CO", "uk_UA", "es_US"],
            preferred: ["yue-CN", "zh-CN"],
            expected: ["yue_CN"]
        ),
        (
            available: ["nl_NL", "es_MX", "fr_FR", "zh_TW", "it_IT", "vi_VN", "fr_CH", "es_CL", "en_ZA", "ko_KR", "ca_ES", "ro_RO", "en_PH", "en_CA", "en_SG", "en_IN", "en_NZ", "it_CH", "fr_CA", "da_DK", "de_AT", "pt_BR", "yue_CN", "zh_CN", "sv_SE", "es_ES", "ar_SA", "hu_HU", "fr_BE", "en_GB", "ja_JP", "zh_HK", "fi_FI", "tr_TR", "nb_NO", "en_ID", "en_SA", "pl_PL", "ms_MY", "cs_CZ", "el_GR", "id_ID", "hr_HR", "en_AE", "he_IL", "ru_RU", "wuu_CN", "de_DE", "de_CH", "en_AU", "nl_BE", "th_TH", "pt_PT", "sk_SK", "en_US", "en_IE", "es_CO", "uk_UA", "es_US"],
            preferred: ["yue-Hans", "zh-Hans"],
            expected: ["yue_CN"]
        ),
        // Per rdar://32421203
        (available: ["pt-PT"],                preferred: ["pt-PT"],       expected: ["pt-PT"]),
        (available: ["pt-BR"],                preferred: ["pt-PT"],       expected: ["pt-BR"]),
        (available: ["pt-PT", "pt-BR"],       preferred: ["pt-PT"],       expected: ["pt-PT"]),
        (available: ["en", "pt-PT"],          preferred: ["pt-PT"],       expected: ["pt-PT"]),
        (available: ["en", "pt-BR"],          preferred: ["pt-PT"],       expected: ["pt-BR"]),
        (available: ["en", "pt-PT", "pt-BR"], preferred: ["pt-PT"],       expected: ["pt-PT"]),
        (available: ["pt-PT"],                preferred: ["pt-BR"],       expected: ["pt-PT"]),
        (available: ["pt-BR"],                preferred: ["pt-BR"],       expected: ["pt-BR"]),
        (available: ["pt-PT", "pt-BR"],       preferred: ["pt-BR"],       expected: ["pt-BR"]),
        (available: ["en", "pt-PT"],          preferred: ["pt-BR"],       expected: ["pt-PT"]),
        (available: ["en", "pt-BR"],          preferred: ["pt-BR"],       expected: ["pt-BR"]),
        (available: ["en", "pt-PT", "pt-BR"], preferred: ["pt-BR"],       expected: ["pt-BR"]),
        (available: ["pt-PT"],                preferred: ["pt"],          expected: ["pt-PT"]),
        (available: ["pt-BR"],                preferred: ["pt"],          expected: ["pt-BR"]),
        (available: ["pt-PT", "pt-BR"],       preferred: ["pt"],          expected: ["pt-BR"]),
        (available: ["en", "pt-PT"],          preferred: ["pt"],          expected: ["pt-PT"]),
        (available: ["en", "pt-BR"],          preferred: ["pt"],          expected: ["pt-BR"]),
        (available: ["en", "pt-PT", "pt-BR"], preferred: ["pt"],          expected: ["pt-BR"]),
        (available: ["pt-PT"],                preferred: ["pt-PT", "en"], expected: ["pt-PT"]),
        (available: ["pt-BR"],                preferred: ["pt-PT", "en"], expected: ["pt-BR"]),
        (available: ["pt-PT", "pt-BR"],       preferred: ["pt-PT", "en"], expected: ["pt-PT"]),
        (available: ["en", "pt-PT"],          preferred: ["pt-PT", "en"], expected: ["pt-PT"]),
        // want en, see rdar://22012864
        (available: ["en", "pt-BR"],          preferred: ["pt-PT", "en"], expected: ["en"]),
        (available: ["en", "pt-PT", "pt-BR"], preferred: ["pt-PT", "en"], expected: ["pt-PT"]),
        (available: ["pt-PT"],                preferred: ["pt-BR", "en"], expected: ["pt-PT"]),
        (available: ["pt-BR"],                preferred: ["pt-BR", "en"], expected: ["pt-BR"]),
        (available: ["pt-PT", "pt-BR"],       preferred: ["pt-BR", "en"], expected: ["pt-BR"]),
        (available: ["en", "pt-PT"],          preferred: ["pt-BR", "en"], expected: ["pt-PT"]),
        (available: ["en", "pt-BR"],          preferred: ["pt-BR", "en"], expected: ["pt-BR"]),
        (available: ["en", "pt-PT", "pt-BR"], preferred: ["pt-BR", "en"], expected: ["pt-BR"]),
        (available: ["pt-PT"],                preferred: ["pt", "en"],    expected: ["pt-PT"]),
        (available: ["pt-BR"],                preferred: ["pt", "en"],    expected: ["pt-BR"]),
        (available: ["pt-PT", "pt-BR"],       preferred: ["pt", "en"],    expected: ["pt-BR"]),
        (available: ["en", "pt-PT"],          preferred: ["pt", "en"],    expected: ["pt-PT"]),
        (available: ["en", "pt-BR"],          preferred: ["pt", "en"],    expected: ["pt-BR"]),
        (available: ["en", "pt-PT", "pt-BR"], preferred: ["pt", "en"],    expected: ["pt-BR"]),
        // Per rdar://32658828
        (available: ["en-US", "en-GB"], preferred: ["en-KR"], expected: ["en-US"]),
        (available: ["en-US", "en-GB"], preferred: ["en-SA"], expected: ["en-US"]),
        (available: ["en-US", "en-GB"], preferred: ["en-TW"], expected: ["en-US"]),
        (available: ["en-US", "en-GB"], preferred: ["en-JP"], expected: ["en-US"]),
        // Per rdar://36010857
        (
            available: ["Dutch", "French", "German", "Italian", "Japanese", "Spanish", "ar", "ca", "cs", "da", "el", "en_AU", "en_GB", "en_IN", "es_419", "fi", "fr_CA", "he", "hi", "hr", "hu", "id", "ko", "ms", "no", "pl", "pt", "pt_PT", "ro", "ru", "sk", "sv", "th", "tr", "uk", "vi", "zh_CN", "zh_HK", "zh_TW"],
            preferred: ["en-US"],
            expected: ["en_GB"]
        ),
        // Per rdar://47494729
        (available: ["en-IN", "hi-IN"], preferred: ["hi-Latn-IN", "en-IN"], expected: ["en-IN"]),
        // Per rdar://34459988&35829322
        (available: ["en_AU", "en_IE", "en_IN", "en_SA", "en_UK", "en_US", "es_AR", "es_CO", "es_ES", "es_MX", "fr_CA", "fr_FR", "it_CH", "it_IT", "zh_CN", "zh_HK", "zh_TW"], preferred: ["es-BO"], expected: ["es_MX"]),
        (available: ["en_AU", "en_IE", "en_IN", "en_SA", "en_UK", "en_US", "es_AR", "es_CO", "es_ES", "es_MX", "fr_CA", "fr_FR", "it_CH", "it_IT", "zh_CN", "zh_HK", "zh_TW"], preferred: ["it-VA"], expected: ["it_IT"]),
        (available: ["en_AU", "en_IE", "en_IN", "en_SA", "en_UK", "en", "es_AR", "es_CO", "es", "es_MX", "fr_CA", "fr", "it_CH", "it", "zh_CN", "zh_HK", "zh_TW"],             preferred: ["it-VA"], expected: ["it"]),
        // Per rdar://50913699
        (available: ["en", "hi"],            preferred: ["hi_Latn_IN", "en_IN", "hi_IN"], expected: ["en"]),
        (available: ["en", "hi", "hi_Latn"], preferred: ["hi_Latn_IN", "en_IN", "hi_IN"], expected: ["hi_Latn", "en"]),
        (available: ["en", "hi"],            preferred: ["hi_Latn", "en", "hi"],          expected: ["en"]),
        (available: ["en", "hi", "hi_Latn"], preferred: ["hi_Latn", "en", "hi"],          expected: ["hi_Latn", "en"]),
        // For rdar://50280505
        (available: ["en", "en_GB"],          preferred: ["en_NZ"],          expected: ["en_GB", "en"]),
        (available: ["en", "en_GB"],          preferred: ["en_NZ", "en_AU"], expected: ["en_GB", "en"]),
        (available: ["en", "en_GB", "en_AU"], preferred: ["en_NZ"],          expected: ["en_AU", "en_GB", "en"]),
        (available: ["en", "en_GB", "en_AU"], preferred: ["en_NZ", "en_AU"], expected: ["en_AU", "en_GB", "en"]),
        // For rdar://55885283
        (
            available: ["ca-ES", "fi", "nl", "en-US", "hu", "pt-BR", "pl-PL", "it", "ru", "el", "el-GR", "ca", "de-DE", "sv-SE", "tr", "pl", "sv", "tr-TR", "da", "en", "nb", "pt-PT", "nb-NO", "es-ES@collation=traditional", "sl-SI", "cs", "hu-HU", "cs-CZ", "sk", "sl", "de", "da-DK", "es-MX", "vi", "nl-NL", "es", "fi-FI", "fr", "it-IT", "es-ES", "fr-CA", "vi-VN", "pt", "sk-SK", "eu-ES", "ru-RU", "eu", "fr-FR", "unk"],
            preferred: ["en"],
            expected: ["en"]
        ),
        (
            available: ["ca-ES", "fi", "nl", "en-US", "hu", "pt-BR", "pl-PL", "it", "ru", "el", "el-GR", "ca", "de-DE", "sv-SE", "tr", "pl", "sv", "tr-TR", "da", "en", "nb", "pt-PT", "nb-NO", "es-ES@collation=traditional", "sl-SI", "cs", "hu-HU", "cs-CZ", "sk", "sl", "de", "da-DK", "es-MX", "vi", "nl-NL", "es", "fi-FI", "fr", "it-IT", "es-ES", "fr-CA", "vi-VN", "pt", "sk-SK", "eu-ES", "ru-RU", "eu", "fr-FR", "unk"],
            preferred: ["he"],
            expected: Optional<[String]>.none
        ),
        // For rdar://64350332
        (available: ["hi", "en-IN"], preferred: ["en-US"], expected: ["en-IN"]),
        // For rdar://59520369
        (available: ["zh", "zh-Hans", "zh-Hant"], preferred: ["zh-Hans-US"], expected: ["zh-Hans", "zh"]),
        (available: ["zh-Hans", "zh", "zh-Hant"], preferred: ["zh-Hans-US"], expected: ["zh-Hans", "zh"]),
        (available: ["zh", "zh-Hans", "zh-Hant"], preferred: ["zh-Hans"],    expected: ["zh-Hans", "zh"]),
        // comment in Developer Forums, not made into a Radar
        (available: ["fr-CA", "pt-BR", "es-MX", "en-US", "en"], preferred: ["es-ES"], expected: ["es-MX"]),
        // For rdar://64811575
        (available: ["en", "fr", "de", "zh_CN", "zh_TW", "zh-Hant"], preferred: ["zh_HK"], expected: ["zh-Hant"]),
        // For rdar://59520369
        (available: ["en", "ars", "ar"],           preferred: ["ars_SA"], expected: ["ars", "ar"]),
        (available: ["en", "ar"],                  preferred: ["ars_SA"], expected: ["ar"]),
        (available: ["en", "ars"],                 preferred: ["ars_SA"], expected: ["ars"]),
        (available: ["en", "ars", "ar"],           preferred: ["ar_SA"],  expected: ["ar"]),
        (available: ["en", "ar"],                  preferred: ["ar_SA"],  expected: ["ar"]),
        (available: ["en", "ars"],                 preferred: ["ar_SA"],  expected: ["ars"]),
        (available: ["en", "wuu-Hans", "zh-Hans"], preferred: ["wuu_CN"], expected: ["wuu-Hans", "zh-Hans"]),
        (available: ["en", "zh-Hans"],             preferred: ["wuu_CN"], expected: ["zh-Hans"]),
        (available: ["en", "wuu-Hans"],            preferred: ["wuu_CN"], expected: ["wuu-Hans"]),
        (available: ["en", "wuu-Hans", "zh-Hans"], preferred: ["zh_CN"],  expected: ["zh-Hans"]),
        (available: ["en", "zh-Hans"],             preferred: ["zh_CN"],  expected: ["zh-Hans"]),
        (available: ["en", "wuu-Hans"],            preferred: ["zh_CN"],  expected: ["wuu-Hans"]),
        // For rdar://64916132
        (available: ["fr-CH", "ja-JP", "fr-CA"], preferred: ["fr-FR", "ja-JP", "fr-CA"], expected: ["fr-CA"]),
        // For rdar://65843542
        (available: ["en", "yue", "yue-Hans", "zh-CN", "zh-HK"], preferred: ["zh-Hans-US"], expected: ["zh-CN"]),
        // For rdar://66729600
        (available: ["en", "en-AU", "en-GB"], preferred: ["en-US", "en-GB"],          expected: ["en"]),
        (available: ["en", "zh-CN", "en-AU"], preferred: ["en-CN", "zh-CN", "en-AU"], expected: ["en"]),
        // For rdar://66403688
        (available: ["unk", "zh-Hant", "yue"], preferred: ["zh-Hans"], expected: Optional<[String]>.none),
        // For rdar://68146613
        (available: ["zxx", "en_HK", "en_MO"], preferred: ["th_TH"], expected: ["zxx"]),
        // For rdar://69272236
        (available: ["en_US", "en_GB"], preferred: ["en_BN"], expected: ["en_GB"]),
        // For rdar://67469388
        (available: ["en", "zh-CN", "zh-TW", "zh-HK"], preferred: ["yue-Hant-HK"], expected: ["zh-HK", "zh-TW"]),
        (available: ["en", "zh-CN", "zh-TW", "zh-HK"], preferred: ["zh-Hant-HK"],  expected: ["zh-HK", "zh-TW"]),
        // For rdar://70677637 (and rdar://69336571)
        (available: ["zh-Hans", "en_GB"],       preferred: ["hi-Latn"], expected: ["en_GB"]),
        (available: ["zh-Hans", "en", "en_GB"], preferred: ["hi-Latn"], expected: ["en_GB", "en"]),
        // For rdar://79163271
        (available: ["en", "tl"],            preferred: ["tl"],     expected: ["tl"]),
        (available: ["en", "tl"],            preferred: ["tl_PH"],  expected: ["tl"]),
        (available: ["en", "tl"],            preferred: ["fil"],    expected: ["tl"]),
        (available: ["en", "tl"],            preferred: ["fil_PH"], expected: ["tl"]),
        (available: ["en", "tl_PH"],         preferred: ["tl"],     expected: ["tl_PH"]),
        (available: ["en", "tl_PH"],         preferred: ["tl_PH"],  expected: ["tl_PH"]),
        (available: ["en", "tl_PH"],         preferred: ["fil"],    expected: ["tl_PH"]),
        (available: ["en", "tl_PH"],         preferred: ["fil_PH"], expected: ["tl_PH"]),
        (available: ["en", "fil"],           preferred: ["tl"],     expected: ["fil"]),
        (available: ["en", "fil"],           preferred: ["tl_PH"],  expected: ["fil"]),
        (available: ["en", "fil"],           preferred: ["fil"],    expected: ["fil"]),
        (available: ["en", "fil"],           preferred: ["fil_PH"], expected: ["fil"]),
        (available: ["en", "fil_PH"],        preferred: ["tl"],     expected: ["fil_PH"]),
        (available: ["en", "fil_PH"],        preferred: ["tl_PH"],  expected: ["fil_PH"]),
        (available: ["en", "fil_PH"],        preferred: ["fil"],    expected: ["fil_PH"]),
        (available: ["en", "fil_PH"],        preferred: ["fil_PH"], expected: ["fil_PH"]),
        (available: ["en_US", "sr_Latn_RS"], preferred: ["sh_RS"],  expected: ["sr_Latn_RS"]),
        (available: ["en_US", "fa_AF"],      preferred: ["prs_AF"], expected: ["fa_AF"]),
        // For rdar://99195843
        (available: ["en", "no"], preferred: ["nn"], expected: ["no"]),
        (available: ["en", "no"], preferred: ["nb"], expected: ["no"]),
        // For rdar://120006679
        (
            available: ["ar", "bg", "cs", "en-AU", "en-GB", "en-IN", "hi", "ja", "pt", "zh-Hans", "zh-Hant"],
            preferred: ["en", "en-GB", "en-AU", "en-IN", "zh-Hans", "zh-Hant", "zh-HK", "ja", "es", "es-419", "fr", "fr-CA", "de", "ru", "pt-BR", "pt-PT", "it", "ko", "tr", "nl", "ar", "th", "sv", "da", "vi", "nb", "pl", "fi", "id", "he", "el", "ro", "hu", "cs", "ca", "sk", "uk", "hr", "ms", "hi", "kk-Cyrl", "bg"],
            expected: ["en-GB"]
        ),
        // For rdar://143084229
        (
            available: ["zxx", "Bali", "Buhd", "Hano", "Ital", "Java", "Tagb", "applesymbols", "ar", "bg", "bn", "bo", "braille", "chr", "cs", "cy", "da", "de", "dingbats", "el", "emoji", "en", "es", "fi", "gez", "gu", "haw", "he", "hi", "hr", "hy", "iu", "ja", "ka", "km", "kn", "ko", "lo", "mi", "ml", "my", "nb", "or", "ornaments", "pa", "pl", "ro", "ru", "si", "sr", "sv", "symbol", "ta", "te", "th", "tl", "tr", "uk", "ur", "vi", "webdings", "zh-Hans", "zh-Hant"],
            preferred: ["en-US"],
            expected: ["en"]
        ),
        // For rdar://151735904
        (available: ["zh-Hans_CN", "zh-Hant_HK"], preferred: ["yue_CN"], expected: ["zh-Hans_CN"]),
        (available: ["zh-Hans_CN", "zh-Hant_HK"], preferred: ["yue_HK"], expected: ["zh-Hant_HK"]),
        // Locales that differ only in their keywords match as the same locale, so a later preferred language does not outrank an earlier one.
        (available: ["en_US", "fr"], preferred: ["en_US@calendar=hebrew", "fr"], expected: ["en_US"]),
        (available: ["en_US@calendar=hebrew", "fr"], preferred: ["en_US", "fr"], expected: ["en_US@calendar=hebrew"]),
        (available: ["en_US@calendar=hebrew", "fr"], preferred: ["en_US@calendar=buddhist", "fr"], expected: ["en_US@calendar=hebrew"]),
        // Any single-word legacy language name that `Locale` knows matches, in any case.
        (available: ["English", "Vietnamese"], preferred: ["vi"], expected: ["Vietnamese"]),
        (available: ["en", "vietnamese"], preferred: ["vi-VN"], expected: ["vietnamese"]),
        (available: ["en", "VIETNAMESE"], preferred: ["vi"], expected: ["VIETNAMESE"]),
        // A BCP 47 extension or private use is not part of the base name, so it doesn't keep an exact match from being exact.
        (available: ["fr_FR", "fr_CA"], preferred: ["fr-CA-u-ca-gregory", "fr-FR"], expected: ["fr_CA"]),
        (available: ["pt", "pt_PT", "pt_BR"], preferred: ["pt-BR-u-nu-latn"], expected: ["pt_BR", "pt"]),
        (available: ["de", "de_AT", "de_DE"], preferred: ["de-DE-x-private"], expected: ["de_DE", "de"]),
        (available: ["en_US", "en_GB"], preferred: ["en_US_u_ca_gregory"], expected: ["en_US"]),
    ])
    func fallbackLocalizationsMulti(testCase: (available: [String], preferred: [String], expected: [String]?)) {
        #expect(Locale.fallbackLocalizations(forAvailableLocalizations: testCase.available, preferredLocalizations: testCase.preferred) == testCase.expected)
    }
}

@Suite("Locale Properties", .tags(.locale))
private struct LocalePropertiesTests {

    func _verify(locale: Locale, expectedLanguage language: Locale.LanguageCode? = nil, script: Locale.Script? = nil, languageRegion: Locale.Region? = nil, region: Locale.Region? = nil, subdivision: Locale.Subdivision? = nil, measurementSystem: Locale.MeasurementSystem? = nil, calendar: Calendar.Identifier? = nil, hourCycle: Locale.HourCycle? = nil, currency: Locale.Currency? = nil, numberingSystem: Locale.NumberingSystem? = nil, numberingSystems: Set<Locale.NumberingSystem> = [], firstDayOfWeek: Locale.Weekday? = nil, collation: Locale.Collation? = nil, variant: Locale.Variant? = nil, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(locale.language.languageCode == language, "languageCode should be equal", sourceLocation: sourceLocation)
        #expect(locale.language.script == script, "script should be equal", sourceLocation: sourceLocation)
        #expect(locale.language.region == languageRegion, "language region should be equal", sourceLocation: sourceLocation)
        #expect(locale.region == region, "region should be equal", sourceLocation: sourceLocation)
        #expect(locale.subdivision == subdivision, "subdivision should be equal", sourceLocation: sourceLocation)
        #expect(locale.measurementSystem == measurementSystem, "measurementSystem should be equal", sourceLocation: sourceLocation)
        #expect(locale.calendar.identifier == calendar, "calendar.identifier should be equal", sourceLocation: sourceLocation)
        #expect(locale.hourCycle == hourCycle, "hourCycle should be equal", sourceLocation: sourceLocation)
        #expect(locale.currency == currency, "currency should be equal", sourceLocation: sourceLocation)
        #expect(locale.numberingSystem == numberingSystem, "numberingSystem should be equal", sourceLocation: sourceLocation)
        #expect(Set(locale.availableNumberingSystems) == numberingSystems, "availableNumberingSystems should be equal", sourceLocation: sourceLocation)
        #expect(locale.firstDayOfWeek == firstDayOfWeek, "firstDayOfWeek should be equal", sourceLocation: sourceLocation)
        #expect(locale.collation == collation, "collation should be equal", sourceLocation: sourceLocation)
        #expect(locale.variant == variant, "variant should be equal", sourceLocation: sourceLocation)
    }

    func verify(_ identifier: String, expectedLanguage language: Locale.LanguageCode? = nil, script: Locale.Script? = nil, languageRegion: Locale.Region? = nil, region: Locale.Region? = nil, subdivision: Locale.Subdivision? = nil, measurementSystem: Locale.MeasurementSystem? = nil, calendar: Calendar.Identifier? = nil, hourCycle: Locale.HourCycle? = nil, currency: Locale.Currency? = nil, numberingSystem: Locale.NumberingSystem? = nil, numberingSystems: Set<Locale.NumberingSystem> = [], firstDayOfWeek: Locale.Weekday? = nil, collation: Locale.Collation? = nil, variant: Locale.Variant? = nil, sourceLocation: SourceLocation = #_sourceLocation) {
        let loc = Locale(identifier: identifier)
        _verify(locale: loc, expectedLanguage: language, script: script, languageRegion: languageRegion, region: region, subdivision: subdivision, measurementSystem: measurementSystem, calendar: calendar, hourCycle: hourCycle, currency: currency, numberingSystem: numberingSystem, numberingSystems: numberingSystems, firstDayOfWeek: firstDayOfWeek, collation: collation, variant: variant, sourceLocation: sourceLocation)
    }

    @Test func localeComponentsAndLocale() {
        func verify(components: Locale.Components, identifier: String, sourceLocation: SourceLocation = #_sourceLocation) {
            let locFromComponents = Locale(components: components)
            let locFromIdentifier = Locale(identifier: identifier)
            _verify(locale: locFromComponents, expectedLanguage: locFromIdentifier.language.languageCode, script: locFromIdentifier.language.script, languageRegion: locFromIdentifier.language.region, region: locFromIdentifier.region, measurementSystem: locFromIdentifier.measurementSystem, calendar: locFromIdentifier.calendar.identifier, hourCycle: locFromIdentifier.hourCycle, currency: locFromIdentifier.currency, numberingSystem: locFromIdentifier.numberingSystem, numberingSystems: Set(locFromIdentifier.availableNumberingSystems), firstDayOfWeek: locFromIdentifier.firstDayOfWeek, collation: locFromIdentifier.collation, variant: locFromIdentifier.variant, sourceLocation: sourceLocation)
        }


        verify(components: Locale.Components(languageCode: "en", languageRegion: "US"), identifier: "en_US")
        verify(components: Locale.Components(languageCode: "en", languageRegion: "GB"), identifier: "en_GB")
        verify(components: Locale.Components(languageCode: "en", languageRegion: "JP"), identifier: "en_JP")

        verify(components: Locale.Components(languageCode: "zh"), identifier: "zh")
        verify(components: Locale.Components(languageCode: "zh", languageRegion: "CN"), identifier: "zh_CN")
        verify(components: Locale.Components(languageCode: "zh", script: "Hans", languageRegion: "CN"), identifier: "zh_CN")

        verify(components: Locale.Components(languageCode: "zh", languageRegion: "TW"), identifier: "zh_TW")
        verify(components: Locale.Components(languageCode: "zh", script: "Hant", languageRegion: "TW"), identifier: "zh-Hant_TW")
        verify(components: Locale.Components(languageCode: "zh", script: "Hant", languageRegion: "TW"), identifier: "zh_TW")
        verify(components: Locale.Components(languageCode: "zh", script: "Hans", languageRegion: "TW"), identifier: "zh-Hans_TW")

        verify(components: .init(languageCode: "", script: "", languageRegion: ""), identifier: "")

        var custom = Locale.Components(languageCode: "en", languageRegion: "US")
        custom.measurementSystem = .metric
        custom.currency = "GBP"
        custom.calendar = .japanese
        custom.region = "HK"
        custom.timeZone = TimeZone(identifier: "America/Rio_Branco")
        custom.numberingSystem = "Arab"
        custom.firstDayOfWeek = .tuesday
        custom.collation = "Phonebook"
        custom.hourCycle = .zeroToEleven
        let customLoc = Locale(components: custom)
        _verify(locale: customLoc, expectedLanguage: "en", script: "Latn", languageRegion: "US", region: "HK", measurementSystem: .metric, calendar: .japanese, hourCycle: .zeroToEleven, currency: "GBP", numberingSystem: "Arab", numberingSystems: [ "Arab", "Latn" ], firstDayOfWeek: .tuesday, collation: "Phonebook", variant: nil)
    }

    // Test retrieving user's preference values as set in the system settings
    @Test func userPreferenceOverride_hourCycle() {
        func verifyHourCycle(_ localeID: String, _ expectDefault: Locale.HourCycle, shouldRespectUserPref: Bool, sourceLocation: SourceLocation = #_sourceLocation) {
            let loc = Locale(identifier: localeID)
            #expect(loc.hourCycle == expectDefault,  "default did not match", sourceLocation: sourceLocation)

            let defaultLoc = Locale.localeAsIfCurrent(name: localeID, overrides: .init())
            #expect(defaultLoc.hourCycle == expectDefault, "explicit no override did not match", sourceLocation: sourceLocation)

            let force24 = Locale.localeAsIfCurrent(name: localeID, overrides: .init(force24Hour: true))
            #expect(force24.hourCycle == (shouldRespectUserPref ? .zeroToTwentyThree : expectDefault), "force 24-hr did not match", sourceLocation: sourceLocation)

            let force12 = Locale.localeAsIfCurrent(name: localeID, overrides: .init(force12Hour: true))
            #expect(force12.hourCycle == (shouldRespectUserPref ? .oneToTwelve : expectDefault), "force 12-hr did not match", sourceLocation: sourceLocation)
        }


        verifyHourCycle("en_US", .oneToTwelve, shouldRespectUserPref: true)
        verifyHourCycle("en_GB", .zeroToTwentyThree, shouldRespectUserPref: true)
        verifyHourCycle("zh_TW", .oneToTwelve, shouldRespectUserPref: true)
        verifyHourCycle("en_US@rg=GBZZZZ", .zeroToTwentyThree, shouldRespectUserPref: true)
        verifyHourCycle("en_GB@rg=uszzzz", .oneToTwelve, shouldRespectUserPref: true)

        // Both ICU locale ID and BCP 47 keywords are recognized
        verifyHourCycle("en_US@hours=h23", .zeroToTwentyThree, shouldRespectUserPref: false)
        verifyHourCycle("en_GB@hours=h12", .oneToTwelve, shouldRespectUserPref: false)
        verifyHourCycle("en-US-u-hc-h23", .zeroToTwentyThree, shouldRespectUserPref: false)
        verifyHourCycle("en-GB-u-hc-h12", .oneToTwelve, shouldRespectUserPref: false)

        verifyHourCycle("en_GB@rg=x", .zeroToTwentyThree, shouldRespectUserPref: true) // invalid region code is ignored
        verifyHourCycle("en_US@hc=h23", .oneToTwelve, shouldRespectUserPref: true) // Incorrect keyword key is ignored; ICU uses "hours", not the BCP-47 version "hc"
        verifyHourCycle("en_US@hours=h25", .oneToTwelve, shouldRespectUserPref: true) // Incorrect keyword value for "hour cycle" is ignored; correct is "hours=h23"
    }

    @Test func userPreferenceOverride_measurementSystem() {
        func verify(_ localeID: String, _ expected: Locale.MeasurementSystem, shouldRespectUserPref: Bool, sourceLocation: SourceLocation = #_sourceLocation) {
            let localeNoPref = Locale.localeAsIfCurrent(name: localeID, overrides: .init())
            #expect(localeNoPref.measurementSystem == expected, sourceLocation: sourceLocation)

            let fakeCurrentMetric = Locale.localeAsIfCurrent(name: localeID, overrides: .init(metricUnits: true, measurementUnits: .centimeters))
            #expect(fakeCurrentMetric.measurementSystem == (shouldRespectUserPref ? .metric : expected), sourceLocation: sourceLocation)

            let fakeCurrentUS = Locale.localeAsIfCurrent(name: localeID, overrides: .init(metricUnits: false, measurementUnits: .inches))
            #expect(fakeCurrentUS.measurementSystem == (shouldRespectUserPref ? .us : expected), sourceLocation: sourceLocation)

            let fakeCurrentUK = Locale.localeAsIfCurrent(name: localeID, overrides: .init(metricUnits: true, measurementUnits: .inches))
            #expect(fakeCurrentUK.measurementSystem == (shouldRespectUserPref ? .uk : expected), sourceLocation: sourceLocation)
        }

        verify("en_US", .us, shouldRespectUserPref: true)
        verify("en_GB", .uk, shouldRespectUserPref: true)
        verify("en_NZ", .metric, shouldRespectUserPref: true)
        verify("en_US@measure=uksystem", .uk, shouldRespectUserPref: false) // `ms` keyword always takes precedence
        verify("en_GB@measure=metric", .metric, shouldRespectUserPref: false) // `ms` keyword always takes precedence
        verify("en_GB@rg=uszzzz", .us, shouldRespectUserPref: true) // use the one preferred by `rg`
        verify("en_US@rg=x", .us, shouldRespectUserPref: true) // invalid `rg` keyword value
        verify("en_US@ms=uksystem", .us, shouldRespectUserPref: true) // invalid keyword key; ICU uses "measure", not "ms"

        // BCP-47 identifier also works
        verify("en-US-u-ms-uksystem", .uk, shouldRespectUserPref: false)
        verify("en-GB-u-ms-metric", .metric, shouldRespectUserPref: false)
        verify("en-GB-u-rg-uszzzz", .us, shouldRespectUserPref: true)
    }

    @available(macOS, deprecated: 13)
    @available(iOS, deprecated: 16)
    @available(tvOS, deprecated: 16)
    @available(watchOS, deprecated: 9)
    @Test func properties() {
        let locale = Locale(identifier: "zh-Hant-HK")

        #expect("zh-Hant-HK" == locale.identifier)
        #expect("zh" == locale.languageCode)
        #expect("HK" == locale.regionCode)
        #expect("Hant" == locale.scriptCode)
        #expect("POSIX" == Locale(identifier: "en_POSIX").variantCode)
        #expect(locale.exemplarCharacterSet != nil)
        #expect(Locale(identifier: "en_US").exemplarCharacterSet?.contains("a") == true)
        #expect(Locale(identifier: "en_US").exemplarCharacterSet?.contains("я") == false)
        #expect(Locale(identifier: "ru_RU").exemplarCharacterSet?.contains("я") == true)
        // The calendar we get back from Locale has the locale set, but not the one we create with Calendar(identifier:). So we configure our comparison calendar first.
        var c = Calendar(identifier: .gregorian)
        c.locale = Locale(identifier: "en_US")
        #expect(c == Locale(identifier: "en_US").calendar)
        let localeCalendar = Locale(identifier: "en_US").calendar
        #expect(c == localeCalendar)
        #expect(c.identifier == localeCalendar.identifier)
        #expect(c.locale == localeCalendar.locale)
        #expect(c.timeZone == localeCalendar.timeZone)
        #expect(c.firstWeekday == localeCalendar.firstWeekday)
        #expect(c.minimumDaysInFirstWeek == localeCalendar.minimumDaysInFirstWeek)

        #expect("「" == locale.quotationBeginDelimiter)
        #expect("」" == locale.quotationEndDelimiter)
        #expect("『" == locale.alternateQuotationBeginDelimiter)
        #expect("』" == locale.alternateQuotationEndDelimiter)
        #expect("phonebook" == Locale(identifier: "en_US@collation=phonebook").collationIdentifier)
        #expect("." == locale.decimalSeparator)


        #expect("." == locale.decimalSeparator)
        #expect("," == locale.groupingSeparator)
        #expect("HK$" == locale.currencySymbol)
        #expect("HKD" == locale.currencyCode)

        #expect(Locale.availableIdentifiers.count > 0)
        #expect(Locale.LanguageCode._isoLanguageCodeStrings.count > 0)
        #expect(Locale.Region.isoCountries.count > 0)
        #expect(Locale.Currency.isoCurrencies.map { $0.identifier }.count > 0)
        #expect(Locale.commonISOCurrencyCodes.count > 0)

        #expect(Locale.preferredLanguages.count > 0)

        // Need to find a good test case for collator identifier
        // #expect("something" == locale.collatorIdentifier)
    }
    
    @Test func customizedProperties() {
        let localePrefs = LocalePreferences(numberSymbols: [0 : "*", 1: "-"])
        let customizedLocale = Locale.localeAsIfCurrent(name: "en_US", overrides: localePrefs)
        #expect(customizedLocale.decimalSeparator == "*")
        #expect(customizedLocale.groupingSeparator == "-")
    }

    @Test func defaultValue() {
        verify("en_US", expectedLanguage: "en", script: "Latn", languageRegion: "US", region: "US", measurementSystem: .us, calendar: .gregorian, hourCycle: .oneToTwelve, currency: "USD", numberingSystem: "latn", numberingSystems: [ "latn" ], firstDayOfWeek: .sunday, collation: .standard, variant: nil)

        verify("en_GB", expectedLanguage: "en", script: "Latn", languageRegion: "GB", region: "GB", measurementSystem: .uk, calendar: .gregorian, hourCycle: .zeroToTwentyThree, currency: "GBP", numberingSystem: "latn", numberingSystems: [ "latn" ], firstDayOfWeek: .monday, collation: .standard, variant: nil)

        verify("zh_TW", expectedLanguage: "zh", script: "Hant", languageRegion: "TW", region: "TW", measurementSystem: .metric, calendar: .gregorian, hourCycle: .oneToTwelve, currency: "TWD", numberingSystem: "latn", numberingSystems: [ "latn", "hantfin", "hanidec", "hant" ], firstDayOfWeek: .sunday, collation: .standard, variant: nil)

        verify("ar_EG", expectedLanguage: "ar", script: "arab", languageRegion: "EG", region: "EG", measurementSystem: .metric, calendar: .gregorian, hourCycle: .oneToTwelve, currency: "EGP", numberingSystem: "arab", numberingSystems: [ "latn", "arab" ], firstDayOfWeek: .saturday, collation: .standard, variant: nil)
    }

    @Test func keywordOverrides() {

        verify("ar_EG@calendar=ethioaa;collation=dict;currency=frf;fw=fri;hours=h11;measure=uksystem;numbers=traditio;rg=uszzzz", expectedLanguage: "ar", script: "arab", languageRegion: "EG", region: "us", subdivision: nil, measurementSystem: .uk, calendar: .ethiopicAmeteAlem, hourCycle: .zeroToEleven, currency: "FRF", numberingSystem: "traditio", numberingSystems: [ "traditio", "latn", "arab" ], firstDayOfWeek: .friday, collation: "dict")

        // With legacy values
        verify("ar_EG@calendar=ethiopic-amete-alem;collation=dictionary;measure=imperial;numbers=traditional", expectedLanguage: "ar", script: "arab", languageRegion: "EG", region: "EG", measurementSystem: .uk, calendar: .ethiopicAmeteAlem, hourCycle: .oneToTwelve, currency: "EGP", numberingSystem: "traditional", numberingSystems: [ "traditional", "latn", "arab" ], firstDayOfWeek: .saturday, collation: "dictionary", variant: nil)

        verify("ar-EG-u-ca-ethioaa-co-dict-cu-frf-fw-fri-hc-h11-ms-uksystem-nu-traditio-rg-uszzzz",expectedLanguage: "ar", script: "arab", languageRegion: "EG", region: "us", subdivision: nil, measurementSystem: .uk, calendar: .ethiopicAmeteAlem, hourCycle: .zeroToEleven, currency: "FRF", numberingSystem: "traditional", numberingSystems: [ "traditional", "latn", "arab" ], firstDayOfWeek: .friday, collation: "dictionary")

        verify("ar_EG@calendar=ethioaa;collation=dict;currency=frf;fw=fri;hours=h11;measure=uksystem;numbers=traditio;rg=uszzzz;sd=usca", expectedLanguage: "ar", script: "arab", languageRegion: "EG", region: "us", subdivision: "usca", measurementSystem: .uk, calendar: .ethiopicAmeteAlem, hourCycle: .zeroToEleven, currency: "FRF", numberingSystem: "traditio", numberingSystems: [ "traditio", "latn", "arab" ], firstDayOfWeek: .friday, collation: "dict")
    }

    @Test func longLocaleKeywordValues() {
        let x = Locale.keywordValue(identifier: "ar_EG@vt=kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk", key: "vt")
        #expect(x == "kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk")
    }

    @Test func hourCycle() {
        let frHourCycle = Locale(identifier: "fr_FR").hourCycle
        #expect(frHourCycle == .zeroToTwentyThree)

        // special case where fr_CA differs from CA
        let frCAHourCycle = Locale(identifier: "fr_CA").hourCycle
        #expect(frCAHourCycle == .zeroToTwentyThree)

        let enCAHourCycle = Locale(identifier: "en_CA").hourCycle
        #expect(enCAHourCycle == .oneToTwelve)
    }
}
#endif // ICU

// MARK: - Bridging Tests
#if FOUNDATION_FRAMEWORK

@Suite("Locale Bridging", .tags(.locale))
private struct LocaleBridgingTests {
    
    @available(macOS, deprecated: 13)
    @available(iOS, deprecated: 16)
    @available(tvOS, deprecated: 16)
    @available(watchOS, deprecated: 9)
    @Test func customLocaleSubclass() {
        let loc = getACustomLocale("en_US")
        let objCLoc = loc as! CustomNSLocaleSubclass

        // Verify that accessing the properties of `l` calls back into ObjC
        #expect(loc.identifier == "en_US")
        #expect(objCLoc.last == "localeIdentifier")

        #expect(loc.currencyCode == "USD")
        #expect(objCLoc.last == "objectForKey:") // Everything funnels through the primitives

        #expect(loc.regionCode == "US")
        #expect(objCLoc.countryCode == "US")
    }

    @available(macOS, deprecated: 13)
    @available(iOS, deprecated: 16)
    @available(tvOS, deprecated: 16)
    @available(watchOS, deprecated: 9)
    @Test func customLocaleCountryCode() {
        let loc = getACustomLocale("en_US@rg=gbzzzz")
        let objCLoc = loc as! CustomNSLocaleSubclass

        #expect(loc.identifier == "en_US@rg=gbzzzz")
        #expect(objCLoc.last == "localeIdentifier")

        #expect(loc.currencyCode == "GBP")
        #expect(objCLoc.last == "objectForKey:") // Everything funnels through the primitives

        #expect(loc.regionCode == "GB")
        #expect(objCLoc.countryCode == "GB")
    }

    @Test func anyHashableCreatedFromNSLocale() {
        let values: [NSLocale] = [
            NSLocale(localeIdentifier: "en"),
            NSLocale(localeIdentifier: "uk"),
            NSLocale(localeIdentifier: "uk"),
        ]
        let anyHashables = values.map(AnyHashable.init)
        #expect(Locale.self == type(of: anyHashables[0].base))
        #expect(Locale.self == type(of: anyHashables[1].base))
        #expect(Locale.self == type(of: anyHashables[2].base))
        #expect(anyHashables[0] != anyHashables[1])
        #expect(anyHashables[1] == anyHashables[2])
    }
    
    @Test func autoupdatingBridge() {
        let s1 = Locale.autoupdatingCurrent
        let s2 = Locale.autoupdatingCurrent
        let ns1 = s1 as NSLocale
        let ns2 = s2 as NSLocale
        // Verify that we don't create a new instance each time this is converted to NSLocale
        #expect(ns1 === ns2)
    }
    
    @Test func bridgingTwice() {
        let s1 = NSLocale.system
        let l1 = s1 as Locale
        let s2 = NSLocale.system
        let l2 = s2 as Locale
        #expect((l1 as NSLocale) === (l2 as NSLocale))
    }
    
    @Test func bridgingFixedTwice() {
        let s1 = Locale(identifier: "en_US")
        let ns1 = s1 as NSLocale
        let s2 = Locale(identifier: "en_US")
        let ns2 = s2 as NSLocale
        #expect(ns1 === ns2)
    }
    
    @Test func bridgingCurrentWithPrefs() {
        // Verify that 'current with prefs' locales (which have identical identifiers but differing prefs) are correctly cached
        let s1 = Locale.localeAsIfCurrent(name: "en_US", overrides: .init(metricUnits: true), disableBundleMatching: false)
        let ns1 = s1 as NSLocale
        let s2 = Locale.localeAsIfCurrent(name: "en_US", overrides: .init(metricUnits: true), disableBundleMatching: false)
        let ns2 = s2 as NSLocale
        let s3 = Locale.localeAsIfCurrent(name: "en_US", overrides: .init(measurementUnits: .centimeters), disableBundleMatching: false)
        let ns3 = s3 as NSLocale
        
        #expect(ns1 === ns2)
        #expect(ns1 !== ns3)
        #expect(ns2 !== ns3)
    }
}

#endif // FOUNDATION_FRAMEWORK

// MARK: - FoundationPreview Disabled Tests
#if FOUNDATION_FRAMEWORK && ICU
extension LocaleTests {
    @Test func userPreferenceOverride_firstWeekday() {
        func verify(_ localeID: String, _ expected: Locale.Weekday, shouldRespectUserPrefForGregorian: Bool, shouldRespectUserPrefForIslamic: Bool, sourceLocation: SourceLocation = #_sourceLocation) {
            let localeNoPref = Locale.localeAsIfCurrent(name: localeID, overrides: .init(firstWeekday: [:]))
            #expect(localeNoPref.firstDayOfWeek == expected, sourceLocation: sourceLocation)

            let wed = Locale.localeAsIfCurrent(name: localeID, overrides: .init(firstWeekday: [.gregorian : 4]))
            #expect(wed.firstDayOfWeek == (shouldRespectUserPrefForGregorian ? .wednesday : expected), sourceLocation: sourceLocation)

            let fri_islamic = Locale.localeAsIfCurrent(name: localeID, overrides: .init(firstWeekday: [.islamic : 6]))
            #expect(fri_islamic.firstDayOfWeek == (shouldRespectUserPrefForIslamic ? .friday : expected), sourceLocation: sourceLocation)
        }

        verify("en_US", .sunday, shouldRespectUserPrefForGregorian: true, shouldRespectUserPrefForIslamic: false)
        verify("en_US@calendar=islamic", .sunday, shouldRespectUserPrefForGregorian: false, shouldRespectUserPrefForIslamic: true)
        verify("en_US@fw=tue", .tuesday, shouldRespectUserPrefForGregorian: false, shouldRespectUserPrefForIslamic: false)
        verify("en_US@rg=gbzzzz", .monday, shouldRespectUserPrefForGregorian: true, shouldRespectUserPrefForIslamic: false) // monday because rg=gb
        verify("en_US@fw=tue;rg=gbzzzz", .tuesday, shouldRespectUserPrefForGregorian: false, shouldRespectUserPrefForIslamic: false)

        verify("en_GB", .monday, shouldRespectUserPrefForGregorian: true, shouldRespectUserPrefForIslamic: false)
        verify("en_GB@fw=sat", .saturday, shouldRespectUserPrefForGregorian: false, shouldRespectUserPrefForIslamic: false)
        verify("en_GB@fw=thu;rg=uszzzz", .thursday, shouldRespectUserPrefForGregorian: false, shouldRespectUserPrefForIslamic: false) // thursday because fw=thu
        verify("en_GB@rg=uszzzz", .sunday, shouldRespectUserPrefForGregorian: true, shouldRespectUserPrefForIslamic: false) // sunday because rg=us
        verify("en_GB@rg=uszzzz;calendar=islamic", .sunday, shouldRespectUserPrefForGregorian: false, shouldRespectUserPrefForIslamic: true) // sunday because rg=us

        // BCP-47 identifier also works
        verify("en-GB-u-fw-sat", .saturday, shouldRespectUserPrefForGregorian: false, shouldRespectUserPrefForIslamic: false)
        verify("en-GB-u-rg-uszzzz", .sunday, shouldRespectUserPrefForGregorian: true, shouldRespectUserPrefForIslamic: false)
        verify("en-GB-u-ca-islamic-rg-uszzzz", .sunday, shouldRespectUserPrefForGregorian: false, shouldRespectUserPrefForIslamic: true)
    }

    // TODO: Reenable once (Locale.canonicalIdentifier) is implemented
    @Test func identifierTypesFromICUIdentifier() throws {
        verify("und_ZZ", cldr: "und_ZZ", bcp47: "und-ZZ", icu: "und_ZZ")

        verify("@calendar=gregorian", cldr: "und_u_ca_gregory", bcp47: "und-u-ca-gregory", icu: "@calendar=gregorian")

        // Canonicalize: case
        verify("en_us", cldr: "en_US", bcp47: "en-US", icu: "en_US")
        verify("und_us", cldr: "und_US", bcp47: "und-US", icu: "und_US")

        // Canonicalize: unncessary script + case
        verify("EN_latn_us", cldr: "en_US", bcp47: "en-US", icu: "en_US")

        // Canonicalized: keyword-value pairs are sorted by key
        verify("de@collation=phonebook;calendar=gregorian", cldr: "de_u_ca_gregory_co_phonebk", bcp47: "de-u-ca-gregory-co-phonebk", icu: "de@calendar=gregorian;collation=phonebook")
        verify("de@collation=yes", cldr: "de_u_co", bcp47: "de-u-co", icu: "de@collation=yes")
        verify("@x=elmer;a=exta", cldr: "und_a_exta_x_elmer", bcp47: "und-a-exta-x-elmer", icu: "@a=exta;x=elmer")
        verify("th@numbers=thai;z=extz;x=priv-use;a=exta", cldr: "th_a_exta_u_nu_thai_z_extz_x_priv_use", bcp47: "th-a-exta-u-nu-thai-z-extz-x-priv-use", icu: "th@a=exta;numbers=thai;x=priv-use;z=extz")

        verify("en_Hant_IL_FOO_BAR@ currency = EUR; calendar = Japanese ;", cldr: "en_Hant_IL_u_ca_japanese_cu_eur_x_lvariant_foo_bar", bcp47: "en-Hant-IL-u-ca-japanese-cu-eur-x-lvariant-foo-bar", icu: "en_Hant_IL_BAR_FOO@calendar=Japanese;currency=EUR")
    }

    // TODO: Reenable once (Locale.canonicalIdentifier) is implemented
    @Test func identifierTypesFromBCP47Identifier() throws {

        verify("fr-FR-1606nict-u-ca-gregory-x-test", cldr: "fr_FR_1606nict_u_ca_gregory_x_test", bcp47: "fr-FR-1606nict-u-ca-gregory-x-test", icu: "fr_FR_1606NICT@calendar=gregorian;x=test")

        // Canonicalize: case
        verify("en-us", cldr: "en_US", bcp47: "en-US", icu: "en_US")
        verify("und-us", cldr: "und_US", bcp47: "und-US", icu: "und_US")
        verify("und-latn", cldr: "und_Latn", bcp47: "und-Latn", icu: "und_Latn")

        // Canonicalize: alias mapping
        verify("zh-cmn-CH-u-co-pinyin", cldr: "zh_CH_u_co_pinyin", bcp47: "zh-CH-u-co-pinyin", icu: "zh_CH@collation=pinyin")
    }

    // TODO: Reenable once (Locale.canonicalIdentifier) is implemented
    @Test func identifierTypesFromSpecialIdentifier() throws {
        verify("", cldr: "root", bcp47: "und", icu: "")
        verify("root", cldr: "root", bcp47: "root", icu: "root")
        verify("und", cldr: "root", bcp47: "und", icu: "und")

        // alias and deprecated codes are mapped
        verify("zh-cmn", cldr: "zh", bcp47: "zh", icu: "zh")

        // FIXME: Enable when `_LocaleImpl` replaces deprecated region codes, such as "DD" with "DE".
        if !foundation_swift_locale() {
            verify("de-DD", cldr: "de_DE", bcp47: "de-DE", icu: "de_DE") // deprecated
            verify("de_DD", cldr: "de_DE", bcp47: "de-DE", icu: "de_DE") // deprecated
        }
        verify("arb-AR", cldr: "ar_AR", bcp47: "ar-AR", icu: "ar_AR")
        verify("arb_AR", cldr: "ar_AR", bcp47: "ar-AR", icu: "ar_AR")
        verify("iw-IL", cldr: "he_IL", bcp47: "he-IL", icu: "he_IL")
        verify("iw_IL", cldr: "he_IL", bcp47: "he-IL", icu: "he_IL")

        // The script is stripped if it's the default of the language, but is kept otherwise
        verify("ks-Aran-IN", cldr: "ks_IN", bcp47: "ks-IN", icu: "ks_IN")
        verify("ks-Arab-IN", cldr: "ks_Arab_IN", bcp47: "ks-Arab-IN", icu: "ks_Arab_IN")

        // If there's only one component, it is treated as the language code
        verify("123", cldr: "root", bcp47: "und", icu: "123")
        verify("😀123", cldr: "root", bcp47: "und", icu: "")

        // The "_" prefix marks the start of the region
        verify("_ZZ", cldr: "und_ZZ", bcp47: "und-ZZ", icu: "_ZZ")
        verify("_123", cldr: "und_123", bcp47: "und-123", icu: "_123")
        verify("_😀123", cldr: "root", bcp47: "und", icu: "")

        // Starting an ID with script code is an acceptable special case
        verify("Hant", cldr: "hant", bcp47: "hant", icu: "hant")
    }

    @Test func asIfCurrentWithBundleLocalizations() async {
        await usingCurrentInternationalizationPreferences {
            let currentLanguage = Locale.current.language.languageCode!
            var localizations = Set([ "zh", "fr", "en" ])
            localizations.insert(currentLanguage.identifier) // We're not sure what the current locale is when test runs. Ensure that it's always in the list of available localizations
            // Foundation framework-only test
            let fakeCurrent = Locale.localeAsIfCurrentWithBundleLocalizations(Array(localizations), allowsMixedLocalizations: false)
            #expect(fakeCurrent?.language.languageCode == currentLanguage)
        }
    }
}

// These tests require bundle language matching to be implemented
extension LocaleTests {
    @Test func localeBundleMatching_modernLproj() {
        let result = Locale.localeIdentifierForCanonicalizedLocalizations(["fr", "en", "de"], preferredLanguages: ["pa-IN", "en-IN"], preferredLocaleID: "pa_IN")
        // Since `pa` is not in `localizations`, the locale should be an `en` locale based on `en` being in `localizations`
        #expect(result == "en_IN")
    }

    @Test func localeBundleMatching_en_US() {
        let actual = Locale.localeIdentifierForCanonicalizedLocalizations(["de", "en", "es", "fr", "zh-Hans"], preferredLanguages: ["en-US", ], preferredLocaleID: "en_US")
        #expect(actual == "en_US", "`actual` should be same as `preferredLocaleID`, since the preferred language has a localization.")
    }

    @Test func localeBundleMatching_zh_CN() {
        let actual = Locale.localeIdentifierForCanonicalizedLocalizations(["de", "en", "es", "fr", "zh-Hans", "zh-Hant"], preferredLanguages: ["zh-Hans-CN"], preferredLocaleID: "zh_CN")
        #expect(actual == "zh_CN", "`actual` should be same as `preferredLocaleID`, since the preferred language has a localization.")
    }

    @Test func localeBundleMatching_zh_MO() {
        let actual = Locale.localeIdentifierForCanonicalizedLocalizations(["de", "en", "es", "fr", "zh-Hans", "zh-Hant"], preferredLanguages: ["zh-Hant-MO"], preferredLocaleID: "zh_MO")
        #expect(actual == "zh_MO", "`actual` should be same as `preferredLocaleID`, since the preferred language has a localization.")
    }

    @Test func localeBundleMatching_zh_MO_2() {
        let localizations = ["de", "en", "es", "fr", "zh_CN", "zh_TW"]
        let preferredLanguages = ["zh-Hant-MO"]
        let preferredLocaleID = "zh_MO"
        
        let expected = preferredLocaleID
        let actual = Locale.localeIdentifierForCanonicalizedLocalizations(localizations, preferredLanguages: preferredLanguages, preferredLocaleID: preferredLocaleID)
        #expect(actual == expected, "`actual` should be same as `preferredLocaleID`, since the preferred language has a localization.")
    }

    @Test func localeBundleMatching_th_TH() {
        let localizations = ["de", "en", "es", "fr", "zh_CN", "zh_TW"]
        let preferredLanguages = ["th-TH"]
        let preferredLocaleID = "th_TH"
        
        let expected = "en_TH"
        let actual = Locale.localeIdentifierForCanonicalizedLocalizations(localizations, preferredLanguages: preferredLanguages, preferredLocaleID: preferredLocaleID)
        #expect(actual == expected, "Since `th` is not in `localizations`, the locale should be an `en` locale based on `en` being in `localizations` and being hard-coded as a default for such cases.")
    }

    @Test func localeBundleMatching_modernLproj_noOverlap() {
        let localizations = ["fr", "en", "de"]
        let preferredLanguages = ["pa-IN", "hi-IN"]
        let preferredLocaleID = "pa_IN"
        
        let expected = "en_IN"
        let actual = Locale.localeIdentifierForCanonicalizedLocalizations(localizations, preferredLanguages: preferredLanguages, preferredLocaleID: preferredLocaleID)
        #expect(actual == expected, "Since neither `pa` nor `hi` are in `localizations`, the locale should be an `en` locale based on `en` being in `localizations` and being hard-coded as a default for such cases.")
    }

    @Test func localeBundleMatching_modernLproj_noOverlap_noEnglish() {
        let localizations = ["fr", "de"]
        let preferredLanguages = ["pa-IN", "hi-IN"]
        let preferredLocaleID = "pa_IN"
        
        let expected = "fr_IN"
        let actual = Locale.localeIdentifierForCanonicalizedLocalizations(localizations, preferredLanguages: preferredLanguages, preferredLocaleID: preferredLocaleID)
        #expect(actual == expected, "Since neither `pa` nor `hi` are in `localizations`, the locale should be an `fr` locale based on `fr` being #1 in `localizations` and `en` (the hard-coded default) not being present.")
    }

    @Test func localeBundleMatching_nullOrEmptyArguments_1() {
        let localizations: [String] = []
        let preferredLanguages = ["pa-IN", "en-IN"]
        let preferredLocaleID = "pa_IN"
        
        let actual = Locale.localeIdentifierForCanonicalizedLocalizations(localizations, preferredLanguages: preferredLanguages, preferredLocaleID: preferredLocaleID)
        #expect(actual == nil, "Empty localizations should return nil")
    }

    @Test func localeBundleMatching_nullOrEmptyArguments_2() {
        let localizations: [String] = []
        let preferredLanguages: [String] = []
        let preferredLocaleID = ""
        
        let actual = Locale.localeIdentifierForCanonicalizedLocalizations(localizations, preferredLanguages: preferredLanguages, preferredLocaleID: preferredLocaleID)
        #expect(actual == nil, "Empty arrays should return nil")
    }

    @Test func localeBundleMatching_emptyPreferredLocaleID() {
        let localizations = ["en", "fr", "de"]
        let preferredLanguages = ["pa-IN", "hi-IN"]
        let preferredLocaleID = ""
        
        let actual = Locale.localeIdentifierForCanonicalizedLocalizations(localizations, preferredLanguages: preferredLanguages, preferredLocaleID: preferredLocaleID)
        #expect(actual == nil, "Empty preferred locale ID should return nil")
    }
}
#endif // FOUNDATION_FRAMEWORK && ICU
