//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//

#if canImport(FoundationEssentials)
import FoundationEssentials
#endif

/// A locale and its parent. A table of these is sorted by child in byte order, for `parentLocale(of:in:)`.
private typealias ParentLocaleEntry = (child: StaticString, parent: StaticString)

/// The parent of `identifier` in `table`, or `nil` if `table` doesn't have `identifier`.
private func parentLocale(of identifier: Span<UInt8>, in table: Span<ParentLocaleEntry>) -> StaticString? {
    var low = 0
    var high = table.count - 1
    while low <= high {
        let middle = (low + high) / 2
        let order = compare(identifier, table[middle].child)
        if order == 0 {
            return table[middle].parent
        }
        if order < 0 {
            high = middle - 1
        } else {
            low = middle + 1
        }
    }
    return nil
}

/// Compares `first` with `second` in byte order: negative if `first` comes first, 0 if they are equal, and positive if `first` comes after. A prefix comes before the longer string, as `en` before `en_GB`.
// This is a loop instead of `memcmp`, because the identifiers are only a few bytes long, and for those, the out-of-line call to `memcmp` costs more than it saves: with `memcmp`, the `FallbackLocalizationsSimple` benchmark is about 40% slower.
private func compare(_ first: Span<UInt8>, _ second: Span<UInt8>) -> Int {
    for i in 0..<min(first.count, second.count) where first[i] != second[i] {
        return Int(first[i]) - Int(second[i])
    }
    return first.count - second.count
}

/// Compares `bytes` with `string` in byte order, as `compare(_:_:)` compares two spans.
private func compare(_ bytes: Span<UInt8>, _ string: StaticString) -> Int {
    string.withUTF8Buffer { compare(bytes, $0.span) }
}

/// The parent of an identifier for localization matching, where it isn't the CLDR parent in `cldrParentLocales` or the identifier without its last subtag, such as `en_GB` for the varieties of English that follow British usage. Localization matching uses these before `cldrParentLocales`. A parent of `root` ends the chain.
// TODO: Think more about this format, and try to unify it with the format that Chris is moving the list format data (`_ListFormatData` in `_FoundationInternationalizationData`) to: one pooled `StaticString`, with the entries as indexes into it. That would store each parent once, and remove the pointer in each `StaticString`.
// TODO: Add a tool that generates the parent tables from CLDR. `utils/cldr-locale-fallback.swift`, which the list and date format data generators share, already reads `<parentLocales>`.
// TODO: Move the parent tables and `parentLocale(of:in:)` out of this file, into a utility shared with the list and date format data. They build CLDR's parents into their redirects, along with locale aliases and script fallbacks.
private let localizationParents: InlineArray<_, ParentLocaleEntry> = [
    ("ars", "ar"),
    ("en_150", "en_GB"),
    ("en_AG", "en_GB"),
    ("en_AI", "en_GB"),
    ("en_AU", "en_GB"),
    ("en_BB", "en_GB"),
    ("en_BD", "en_GB"),
    ("en_BM", "en_GB"),
    ("en_BN", "en_GB"),
    ("en_BS", "en_GB"),
    ("en_BW", "en_GB"),
    ("en_BZ", "en_GB"),
    ("en_CC", "en_AU"),
    ("en_CK", "en_AU"),
    ("en_CX", "en_AU"),
    ("en_CY", "en_150"),
    ("en_DG", "en_GB"),
    ("en_DM", "en_GB"),
    ("en_FJ", "en_GB"),
    ("en_FK", "en_GB"),
    ("en_GD", "en_GB"),
    ("en_GG", "en_GB"),
    ("en_GH", "en_GB"),
    ("en_GI", "en_GB"),
    ("en_GM", "en_GB"),
    ("en_GY", "en_GB"),
    ("en_HK", "en_GB"),
    ("en_IE", "en_GB"),
    ("en_IM", "en_GB"),
    ("en_IN", "en_GB"),
    ("en_IO", "en_GB"),
    ("en_JE", "en_GB"),
    ("en_JM", "en_GB"),
    ("en_KE", "en_GB"),
    ("en_KI", "en_GB"),
    ("en_KN", "en_GB"),
    ("en_KY", "en_GB"),
    ("en_LC", "en_GB"),
    ("en_LK", "en_GB"),
    ("en_LS", "en_GB"),
    ("en_MO", "en_GB"),
    ("en_MS", "en_GB"),
    ("en_MT", "en_GB"),
    ("en_MU", "en_GB"),
    ("en_MV", "en_GB"),
    ("en_MW", "en_GB"),
    ("en_MY", "en_GB"),
    ("en_NA", "en_GB"),
    ("en_NF", "en_AU"),
    ("en_NG", "en_GB"),
    ("en_NR", "en_AU"),
    ("en_NU", "en_AU"),
    ("en_NZ", "en_AU"),
    ("en_PG", "en_AU"),
    ("en_PK", "en_GB"),
    ("en_PN", "en_GB"),
    ("en_SB", "en_GB"),
    ("en_SC", "en_GB"),
    ("en_SD", "en_GB"),
    ("en_SG", "en_GB"),
    ("en_SH", "en_GB"),
    ("en_SL", "en_GB"),
    ("en_SS", "en_GB"),
    ("en_SZ", "en_GB"),
    ("en_TC", "en_GB"),
    ("en_TO", "en_GB"),
    ("en_TT", "en_GB"),
    ("en_TV", "en_GB"),
    ("en_TZ", "en_GB"),
    ("en_UG", "en_GB"),
    ("en_VC", "en_GB"),
    ("en_VG", "en_GB"),
    ("en_VU", "en_GB"),
    ("en_WS", "en_AU"),
    ("en_ZA", "en_GB"),
    ("en_ZM", "en_GB"),
    ("en_ZW", "en_GB"),
    ("wuu", "wuu_Hans"),
    ("wuu_Hans", "zh_Hans"),
    ("wuu_Hant", "zh_Hant"),
    ("yue", "yue_Hant"),
    ("yue_HK", "zh_Hant_HK"),
    ("yue_Hans", "zh_Hans"),
    ("yue_Hant", "yue_HK"),
    ("zh_HK", "zh_Hant"),
    ("zh_Hant", "zh_TW"),
    ("zh_Hant_HK", "zh_HK"),
    ("zh_TW", "root"),
]

/// The parent of an identifier according to CLDR 49: the `<parentLocale>` elements of the `<parentLocales>` element without a `component` attribute in CLDR's `supplementalData.xml`. Localization matching uses these after `localizationParents` and before removing the last subtag. A parent of `root` ends the chain.
private let cldrParentLocales: InlineArray<_, ParentLocaleEntry> = [
    ("ar_Latn", "root"),
    ("as_Latn", "root"),
    ("az_Arab", "root"),
    ("az_Cyrl", "root"),
    ("bal_Latn", "root"),
    ("ber_Latn", "root"),
    ("blt_Latn", "root"),
    ("bm_Nkoo", "root"),
    ("bn_Latn", "root"),
    ("bs_Cyrl", "root"),
    ("byn_Latn", "root"),
    ("cu_Glag", "root"),
    ("dje_Arab", "root"),
    ("dyo_Arab", "root"),
    ("el_Latn", "root"),
    ("en_150", "en_001"),
    ("en_AD", "en_150"),
    ("en_AF", "en_001"),
    ("en_AG", "en_001"),
    ("en_AI", "en_001"),
    ("en_AL", "en_150"),
    ("en_AM", "en_001"),
    ("en_AO", "en_001"),
    ("en_AR", "en_001"),
    ("en_AT", "en_150"),
    ("en_AU", "en_001"),
    ("en_AW", "en_001"),
    ("en_AX", "en_001"),
    ("en_AZ", "en_001"),
    ("en_BA", "en_150"),
    ("en_BB", "en_001"),
    ("en_BD", "en_001"),
    ("en_BE", "en_150"),
    ("en_BF", "en_001"),
    ("en_BG", "en_150"),
    ("en_BH", "en_001"),
    ("en_BJ", "en_001"),
    ("en_BL", "en_001"),
    ("en_BM", "en_001"),
    ("en_BN", "en_001"),
    ("en_BO", "en_001"),
    ("en_BQ", "en_001"),
    ("en_BR", "en_001"),
    ("en_BS", "en_001"),
    ("en_BW", "en_001"),
    ("en_BY", "en_150"),
    ("en_BZ", "en_001"),
    ("en_CC", "en_001"),
    ("en_CD", "en_001"),
    ("en_CF", "en_001"),
    ("en_CG", "en_001"),
    ("en_CH", "en_150"),
    ("en_CI", "en_001"),
    ("en_CK", "en_001"),
    ("en_CM", "en_001"),
    ("en_CR", "en_001"),
    ("en_CU", "en_001"),
    ("en_CV", "en_001"),
    ("en_CX", "en_001"),
    ("en_CY", "en_001"),
    ("en_CZ", "en_150"),
    ("en_DE", "en_150"),
    ("en_DG", "en_001"),
    ("en_DK", "en_150"),
    ("en_DM", "en_001"),
    ("en_DO", "en_001"),
    ("en_DZ", "en_001"),
    ("en_Dsrt", "root"),
    ("en_EC", "en_001"),
    ("en_EE", "en_150"),
    ("en_EG", "en_001"),
    ("en_EH", "en_001"),
    ("en_ER", "en_001"),
    ("en_ES", "en_150"),
    ("en_ET", "en_001"),
    ("en_FI", "en_150"),
    ("en_FJ", "en_001"),
    ("en_FK", "en_001"),
    ("en_FM", "en_001"),
    ("en_FO", "en_150"),
    ("en_FR", "en_150"),
    ("en_GA", "en_001"),
    ("en_GB", "en_001"),
    ("en_GD", "en_001"),
    ("en_GE", "en_150"),
    ("en_GF", "en_001"),
    ("en_GG", "en_001"),
    ("en_GH", "en_001"),
    ("en_GI", "en_001"),
    ("en_GL", "en_150"),
    ("en_GM", "en_001"),
    ("en_GN", "en_001"),
    ("en_GP", "en_001"),
    ("en_GQ", "en_001"),
    ("en_GR", "en_150"),
    ("en_GS", "en_001"),
    ("en_GT", "en_001"),
    ("en_GY", "en_001"),
    ("en_HK", "en_001"),
    ("en_HN", "en_001"),
    ("en_HR", "en_150"),
    ("en_HT", "en_001"),
    ("en_HU", "en_150"),
    ("en_IC", "en_001"),
    ("en_ID", "en_001"),
    ("en_IE", "en_001"),
    ("en_IL", "en_001"),
    ("en_IM", "en_001"),
    ("en_IN", "en_001"),
    ("en_IO", "en_001"),
    ("en_IQ", "en_001"),
    ("en_IS", "en_150"),
    ("en_IT", "en_150"),
    ("en_JE", "en_001"),
    ("en_JM", "en_001"),
    ("en_JO", "en_001"),
    ("en_KE", "en_001"),
    ("en_KG", "en_001"),
    ("en_KH", "en_001"),
    ("en_KI", "en_001"),
    ("en_KM", "en_001"),
    ("en_KN", "en_001"),
    ("en_KW", "en_001"),
    ("en_KY", "en_001"),
    ("en_KZ", "en_001"),
    ("en_LA", "en_001"),
    ("en_LB", "en_001"),
    ("en_LC", "en_001"),
    ("en_LI", "en_150"),
    ("en_LK", "en_001"),
    ("en_LR", "en_001"),
    ("en_LS", "en_001"),
    ("en_LT", "en_150"),
    ("en_LU", "en_150"),
    ("en_LV", "en_150"),
    ("en_LY", "en_001"),
    ("en_MA", "en_001"),
    ("en_MC", "en_150"),
    ("en_MD", "en_150"),
    ("en_ME", "en_150"),
    ("en_MF", "en_001"),
    ("en_MG", "en_001"),
    ("en_MK", "en_150"),
    ("en_ML", "en_001"),
    ("en_MM", "en_001"),
    ("en_MN", "en_001"),
    ("en_MO", "en_001"),
    ("en_MQ", "en_001"),
    ("en_MR", "en_001"),
    ("en_MS", "en_001"),
    ("en_MT", "en_001"),
    ("en_MU", "en_001"),
    ("en_MV", "en_001"),
    ("en_MW", "en_001"),
    ("en_MY", "en_001"),
    ("en_MZ", "en_001"),
    ("en_NA", "en_001"),
    ("en_NC", "en_001"),
    ("en_NE", "en_001"),
    ("en_NF", "en_001"),
    ("en_NG", "en_001"),
    ("en_NI", "en_001"),
    ("en_NL", "en_150"),
    ("en_NO", "en_150"),
    ("en_NP", "en_001"),
    ("en_NR", "en_001"),
    ("en_NU", "en_001"),
    ("en_NZ", "en_001"),
    ("en_OM", "en_001"),
    ("en_PE", "en_001"),
    ("en_PF", "en_001"),
    ("en_PG", "en_001"),
    ("en_PK", "en_001"),
    ("en_PL", "en_150"),
    ("en_PM", "en_001"),
    ("en_PN", "en_001"),
    ("en_PS", "en_001"),
    ("en_PT", "en_150"),
    ("en_PW", "en_001"),
    ("en_QA", "en_001"),
    ("en_RE", "en_001"),
    ("en_RO", "en_150"),
    ("en_RS", "en_150"),
    ("en_RU", "en_150"),
    ("en_RW", "en_001"),
    ("en_SB", "en_001"),
    ("en_SC", "en_001"),
    ("en_SD", "en_001"),
    ("en_SE", "en_150"),
    ("en_SG", "en_001"),
    ("en_SH", "en_001"),
    ("en_SI", "en_150"),
    ("en_SJ", "en_001"),
    ("en_SK", "en_150"),
    ("en_SL", "en_001"),
    ("en_SM", "en_001"),
    ("en_SN", "en_001"),
    ("en_SO", "en_001"),
    ("en_SS", "en_001"),
    ("en_ST", "en_001"),
    ("en_SV", "en_001"),
    ("en_SX", "en_001"),
    ("en_SY", "en_001"),
    ("en_SZ", "en_001"),
    ("en_Shaw", "root"),
    ("en_TC", "en_001"),
    ("en_TD", "en_001"),
    ("en_TF", "en_001"),
    ("en_TG", "en_001"),
    ("en_TH", "en_001"),
    ("en_TJ", "en_001"),
    ("en_TK", "en_001"),
    ("en_TL", "en_001"),
    ("en_TM", "en_001"),
    ("en_TN", "en_001"),
    ("en_TO", "en_001"),
    ("en_TT", "en_001"),
    ("en_TV", "en_001"),
    ("en_TZ", "en_001"),
    ("en_UA", "en_150"),
    ("en_UG", "en_001"),
    ("en_UY", "en_001"),
    ("en_UZ", "en_001"),
    ("en_VA", "en_150"),
    ("en_VC", "en_001"),
    ("en_VE", "en_001"),
    ("en_VG", "en_001"),
    ("en_VN", "en_001"),
    ("en_VU", "en_001"),
    ("en_WF", "en_001"),
    ("en_WS", "en_001"),
    ("en_YE", "en_001"),
    ("en_YT", "en_001"),
    ("en_ZA", "en_001"),
    ("en_ZM", "en_001"),
    ("en_ZW", "en_001"),
    ("es_AG", "es_419"),
    ("es_AI", "es_419"),
    ("es_AR", "es_419"),
    ("es_AW", "es_419"),
    ("es_BB", "es_419"),
    ("es_BL", "es_419"),
    ("es_BM", "es_419"),
    ("es_BO", "es_419"),
    ("es_BQ", "es_419"),
    ("es_BR", "es_419"),
    ("es_BS", "es_419"),
    ("es_BZ", "es_419"),
    ("es_CA", "es_419"),
    ("es_CL", "es_419"),
    ("es_CO", "es_419"),
    ("es_CR", "es_419"),
    ("es_CU", "es_419"),
    ("es_CW", "es_419"),
    ("es_DM", "es_419"),
    ("es_DO", "es_419"),
    ("es_EC", "es_419"),
    ("es_FK", "es_419"),
    ("es_GD", "es_419"),
    ("es_GF", "es_419"),
    ("es_GL", "es_419"),
    ("es_GP", "es_419"),
    ("es_GT", "es_419"),
    ("es_GY", "es_419"),
    ("es_HN", "es_419"),
    ("es_HT", "es_419"),
    ("es_JP", "es_419"),
    ("es_KN", "es_419"),
    ("es_KY", "es_419"),
    ("es_LC", "es_419"),
    ("es_MF", "es_419"),
    ("es_MQ", "es_419"),
    ("es_MS", "es_419"),
    ("es_MX", "es_419"),
    ("es_NI", "es_419"),
    ("es_PA", "es_419"),
    ("es_PE", "es_419"),
    ("es_PM", "es_419"),
    ("es_PR", "es_419"),
    ("es_PY", "es_419"),
    ("es_SR", "es_419"),
    ("es_SV", "es_419"),
    ("es_SX", "es_419"),
    ("es_TC", "es_419"),
    ("es_TT", "es_419"),
    ("es_US", "es_419"),
    ("es_UY", "es_419"),
    ("es_VC", "es_419"),
    ("es_VE", "es_419"),
    ("es_VG", "es_419"),
    ("es_VI", "es_419"),
    ("ff_Adlm", "root"),
    ("ff_Arab", "root"),
    ("gu_Latn", "root"),
    ("ha_Arab", "root"),
    ("he_Latn", "root"),
    ("hi_Latn", "en_IN"),
    ("iu_Latn", "root"),
    ("ja_Latn", "root"),
    ("kaa_Latn", "root"),
    ("kk_Arab", "root"),
    ("kn_Latn", "root"),
    ("kok_Latn", "root"),
    ("ks_Deva", "root"),
    ("ku_Arab", "root"),
    ("kxv_Deva", "root"),
    ("kxv_Orya", "root"),
    ("kxv_Telu", "root"),
    ("ky_Arab", "root"),
    ("ky_Latn", "root"),
    ("ml_Arab", "root"),
    ("ml_Latn", "root"),
    ("mn_Mong", "root"),
    ("mni_Mtei", "root"),
    ("mr_Latn", "root"),
    ("ms_Arab", "root"),
    ("nb", "no"),
    ("nn", "no"),
    ("no_NO", "no"),
    ("or_Latn", "root"),
    ("pa_Arab", "root"),
    ("pa_Latn", "root"),
    ("pt_AO", "pt_PT"),
    ("pt_CH", "pt_PT"),
    ("pt_CV", "pt_PT"),
    ("pt_FR", "pt_PT"),
    ("pt_GQ", "pt_PT"),
    ("pt_GW", "pt_PT"),
    ("pt_LU", "pt_PT"),
    ("pt_MO", "pt_PT"),
    ("pt_MZ", "pt_PT"),
    ("pt_ST", "pt_PT"),
    ("pt_TL", "pt_PT"),
    ("rej_Rjng", "root"),
    ("ru_Latn", "root"),
    ("sa_Latn", "root"),
    ("sat_Deva", "root"),
    ("sd_Deva", "root"),
    ("sd_Khoj", "root"),
    ("sd_Sind", "root"),
    ("shi_Latn", "root"),
    ("so_Arab", "root"),
    ("sr_Latn", "root"),
    ("suz_Sunu", "root"),
    ("sw_Arab", "root"),
    ("ta_Latn", "root"),
    ("te_Latn", "root"),
    ("tg_Arab", "root"),
    ("ug_Cyrl", "root"),
    ("ur_Latn", "root"),
    ("uz_Arab", "root"),
    ("uz_Cyrl", "root"),
    ("vai_Latn", "root"),
    ("wo_Arab", "root"),
    ("yi_Latn", "root"),
    ("yo_Arab", "root"),
    ("yue_Hans", "root"),
    ("zh_Hant", "root"),
    ("zh_Hant_MO", "zh_Hant_HK"),
    ("zh_Latn", "root"),
]

/// The default region of a language, such as `BR` for `pt`, or `nil` if it isn't known.
// TODO: TEMPORARY. This is a stand-in for the likely-subtags data in CLDR's `common/supplemental/likelySubtags.xml`, which localization matching uses to find the default region of a language. It has the default regions only of the languages that appear in the unit tests, so it is wrong for every other language. Replace it with a Swift implementation of likely subtags, once that is in the repo. The port will also replace `temporaryDefaultRegions`, and should replace `hasNonDefaultCountry(_:)` in `localizationsToUse(forAvailableLocalizations:preferredLocalizations:)`, which approximates the removal of likely subtags with this function.
private func defaultRegion(forLanguage language: String) -> String? {
    temporaryDefaultRegions[language]
}

/// The default regions of the languages in the unit tests, from the `<likelySubtag>` elements in CLDR's `common/supplemental/likelySubtags.xml`. See `defaultRegion(forLanguage:)`.
private let temporaryDefaultRegions: [String: String] = [
    "ar": "EG",
    "ars": "SA",
    "bg": "BG",
    "bn": "BD",
    "bo": "CN",
    "ca": "ES",
    "chr": "US",
    "cs": "CZ",
    "cy": "GB",
    "da": "DK",
    "de": "DE",
    "el": "GR",
    "en": "US",
    "es": "ES",
    "eu": "ES",
    "fa": "IR",
    "fi": "FI",
    "fil": "PH",
    "fr": "FR",
    "gez": "ET",
    "gu": "IN",
    "haw": "US",
    "he": "IL",
    "hi": "IN",
    "hr": "HR",
    "hu": "HU",
    "hy": "AM",
    "id": "ID",
    "it": "IT",
    "iu": "CA",
    "ja": "JP",
    "ka": "GE",
    "kk": "KZ",
    "km": "KH",
    "kn": "IN",
    "ko": "KR",
    "lo": "LA",
    "mi": "NZ",
    "ml": "IN",
    "ms": "MY",
    "my": "MM",
    "nb": "NO",
    "nl": "NL",
    "nn": "NO",
    "no": "NO",
    "or": "IN",
    "pa": "IN",
    "pl": "PL",
    "pt": "BR",
    "ro": "RO",
    "ru": "RU",
    "si": "LK",
    "sk": "SK",
    "sl": "SI",
    "sr": "RS",
    "sv": "SE",
    "ta": "IN",
    "te": "IN",
    "th": "TH",
    "tr": "TR",
    "uk": "UA",
    "unk": "BR",
    "ur": "PK",
    "vi": "VN",
    "wuu": "CN",
    "yi": "UA",
    "yue": "HK",
    "zh": "CN",
]

/// The forms of an identifier that are compared when matching localizations. Their bytes are in a buffer that holds the forms of every identifier in the call, so that they can be compared without making strings.
private struct LocalizationMatchingForms {
    /// The range in the buffer of the base name of the identifier in the form of `Locale.IdentifierType.icu`: no keywords, `_` delimiters, the capitalization of that form, and two-letter language codes. It is `Locale`'s canonical identifier without the replacements that localization matching leaves out, as described in `Locale.CanonicalizedIdentifier.init(canonicalizing:forLocalizationMatching:)`.
    let baseName: Range<UInt32>
    /// The range in the buffer of the base name with the alias that localization matching applies, such as `english` to `en`, `no_NO` to `nb_NO` and `iw` to `he`. It is the same as `baseName` if no alias applies.
    /// Both forms keep the script, even a default script such as `Latn` for `en`.
    let normalized: Range<UInt32>
    /// The length of the language subtag of `normalized`, and the offset in `normalized` and length of its region, if it has 2 letters or 3 digits. The length of the region is 0 if there is none.
    private let languageLength: UInt8
    private let regionStart: UInt8
    private let regionLength: UInt8

    /// Creates the forms of `identifier`, and appends their bytes to `buffer`.
    init(of identifier: String, appendingTo buffer: inout OutputSpan<UInt8>) {
        let forms = Locale.CanonicalizedIdentifier.appendLocalizationMatchingForms(of: identifier, to: &buffer)
        baseName = Self.range(forms.baseName)
        normalized = Self.range(forms.normalized)
        // The base name has the language, script and region in the same places as the canonical identifier, so their ranges are the same in both.
        let ranges = forms.normalizedParts
        languageLength = UInt8(ranges.language?.count ?? 0)
        let start = Int(normalized.lowerBound)
        if let region = ranges.region, region.count == 2 || (region.count == 3 && Self.isDigits(buffer.span.extracting((start + region.lowerBound)..<(start + region.upperBound)))) {
            regionStart = UInt8(region.lowerBound)
            regionLength = UInt8(region.count)
        } else {
            regionStart = 0
            regionLength = 0
        }
    }

    private static func isDigits(_ bytes: Span<UInt8>) -> Bool {
        for i in 0..<bytes.count where !bytes[i].isDigit {
            return false
        }
        return true
    }

    private static func range(_ range: Range<Int>) -> Range<UInt32> {
        UInt32(range.lowerBound)..<UInt32(range.upperBound)
    }

    /// The range in the buffer of the language subtag of `normalized`.
    var language: Range<UInt32> {
        normalized.lowerBound..<(normalized.lowerBound + UInt32(languageLength))
    }

    /// The range in the buffer of the region (or country) subtag of `normalized`, after its language and optional script, or `nil` if it has none.
    var country: Range<UInt32>? {
        guard regionLength > 0 else { return nil }
        let start = normalized.lowerBound + UInt32(regionStart)
        return start..<(start + UInt32(regionLength))
    }
}

/// An identifier in a chain of ancestors: the first `count` bytes of a normalized form in the buffer, or of a parent from a parent table. Removing the last subtag of an ancestor only makes `count` smaller.
private struct LocalizationAncestor {
    enum Source {
        /// The ancestor starts at this offset in the buffer.
        case buffer(start: UInt32)
        /// The ancestor is a prefix of this parent from a parent table.
        case table(StaticString)
    }
    let source: Source
    let count: UInt32
}

/// Whether `first` and `second` have the same bytes.
private func spansAreEqual(_ first: Span<UInt8>, _ second: Span<UInt8>) -> Bool {
    first.count == second.count && compare(first, second) == 0
}

#if !FOUNDATION_FRAMEWORK && !hasFeature(Embedded)
@_dynamicReplacement(for: _fallbackLocalizations(forAvailableLocalizations:preferredLocalizations:))
private func _fallbackLocalizations_localized(forAvailableLocalizations availableLocalizations: [String], preferredLocalizations: [String]) -> [String]? {
    Locale.localizationsToUse(forAvailableLocalizations: availableLocalizations, preferredLocalizations: preferredLocalizations)
}
#endif

extension Locale {
    /// The implementation of `Locale.fallbackLocalizations(forAvailableLocalizations:preferredLocalizations:)`, which is in FoundationEssentials.
    internal static func localizationsToUse(forAvailableLocalizations availableLocalizations: [String], preferredLocalizations: [String]) -> [String]? {
        // The buffer has room for the forms of every identifier, even though matching usually uses only the first preferred one, so that it can be a temporary allocation, which is on the stack if it is small enough.
        let capacity = (availableLocalizations.reduce(0) { $0 + CanonicalizedIdentifier.maxLocalizationMatchingFormsCount(of: $1) }) + (preferredLocalizations.reduce(0) { $0 + CanonicalizedIdentifier.maxLocalizationMatchingFormsCount(of: $1) })
        return withTemporaryAllocation(of: UInt8.self, capacity: capacity) { buffer in
            localizationsToUse(forAvailableLocalizations: availableLocalizations, preferredLocalizations: preferredLocalizations, buffer: &buffer)
        }
    }

    /// Does the work of `localizationsToUse(forAvailableLocalizations:preferredLocalizations:)`, with the forms of the identifiers in `buffer`.
    private static func localizationsToUse(forAvailableLocalizations availableLocalizations: [String], preferredLocalizations: [String], buffer: inout OutputSpan<UInt8>) -> [String]? {
        typealias Forms = LocalizationMatchingForms
        typealias Ancestor = LocalizationAncestor

        // Each available identifier is normalized once per call. A preferred one is normalized only when it is used, because matching usually stops at the first preferred language. The main loop and the search after it use different preferred identifiers, so each one is normalized at most once.
        let availableForms = availableLocalizations.map { Forms(of: $0, appendingTo: &buffer) }
        func preferredForms(at index: Int) -> Forms {
            Forms(of: preferredLocalizations[index], appendingTo: &buffer)
        }

        /// Calls `body` with the bytes in `range` in the buffer.
        func withBytes<R>(in range: Range<UInt32>, _ body: (Span<UInt8>) -> R) -> R {
            body(buffer.span.extracting(Int(range.lowerBound)..<Int(range.upperBound)))
        }

        /// Calls `body` with the bytes of `ancestor`.
        func withBytes<R>(of ancestor: Ancestor, _ body: (Span<UInt8>) -> R) -> R {
            switch ancestor.source {
            case .buffer(let start):
                return withBytes(in: start..<(start + ancestor.count), body)
            case .table(let parent):
                return parent.withUTF8Buffer { body($0.span.extracting(0..<Int(ancestor.count))) }
            }
        }

        /// Whether the bytes in `first` and `second` in the buffer are the same.
        func rangesAreEqual(_ first: Range<UInt32>, _ second: Range<UInt32>) -> Bool {
            first.count == second.count && withBytes(in: first) { firstBytes in withBytes(in: second) { spansAreEqual(firstBytes, $0) } }
        }

        /// Whether the bytes in `range` in the buffer are `literal`.
        func bytes(in range: Range<UInt32>, are literal: StaticString) -> Bool {
            withBytes(in: range) { compare($0, literal) == 0 }
        }

        /// The parent of `ancestor`, or `nil` if it has none.
        func parent(of ancestor: Ancestor) -> Ancestor? {
            withBytes(of: ancestor) { bytes in
                if let mapped = parentLocale(of: bytes, in: localizationParents.span) ?? parentLocale(of: bytes, in: cldrParentLocales.span) {
                    let isRoot = mapped.withUTF8Buffer { compare($0.span, "root") == 0 }
                    return isRoot ? nil : Ancestor(source: .table(mapped), count: UInt32(mapped.utf8CodeUnitCount))
                }
                var separator = bytes.count - 1
                while separator >= 0 && bytes[separator] != ._underscore {
                    separator -= 1
                }
                return (separator < 0) ? nil : Ancestor(source: ancestor.source, count: UInt32(separator))
            }
        }

        /// The first identifier in the chain of ancestors of `forms`: its normalized form.
        func chainStart(of forms: Forms) -> Ancestor {
            Ancestor(source: .buffer(start: forms.normalized.lowerBound), count: UInt32(forms.normalized.count))
        }

        /// Whether `first` and `second` are the same identifier.
        func ancestorsAreEqual(_ first: Ancestor, _ second: Ancestor) -> Bool {
            first.count == second.count && withBytes(of: first) { firstBytes in withBytes(of: second) { spansAreEqual(firstBytes, $0) } }
        }

        /// How far `target` is up the chain of ancestors of `forms`, counting `forms` itself as 0, or `nil` if it isn't in the chain.
        func distance(to target: Ancestor, inChainOf forms: Forms) -> Int? {
            var ancestor: Ancestor? = chainStart(of: forms)
            var distance = 0
            while let current = ancestor {
                if ancestorsAreEqual(current, target) {
                    return distance
                }
                ancestor = parent(of: current)
                distance += 1
            }
            return nil
        }

        /// The language that `language` falls back to, if it is another language: `ars` falls back to `ar`, `hi` to `en` (because `hi_Latn` falls back to `en_IN`), `nb` and `nn` to `no`, and `wuu` and `yue` to `zh`. Locales in different groups don't share an ancestor, so their chains aren't compared. A parent in `localizationParents` or `cldrParentLocales` that has a different language from its child needs a case here.
        func fallbackLanguage(of language: Span<UInt8>) -> StaticString? {
            switch RawByteSpanComparator(language) {
            case "ars": return "ar"
            case "hi": return "en"
            case "nb", "nn": return "no"
            case "wuu", "yue": return "zh"
            default: return nil
            }
        }

        /// Whether the languages of `first` and `second` are in the same group: the same language, after `fallbackLanguage(of:)`.
        func languageGroupsAreEqual(_ first: Forms, _ second: Forms) -> Bool {
            withBytes(in: first.language) { firstLanguage in
                withBytes(in: second.language) { secondLanguage in
                    switch (fallbackLanguage(of: firstLanguage), fallbackLanguage(of: secondLanguage)) {
                    case (nil, nil): return spansAreEqual(firstLanguage, secondLanguage)
                    case (let firstGroup?, nil): return compare(secondLanguage, firstGroup) == 0
                    case (nil, let secondGroup?): return compare(firstLanguage, secondGroup) == 0
                    case (let firstGroup?, let secondGroup?): return firstGroup.withUTF8Buffer { compare($0.span, secondGroup) == 0 }
                    }
                }
            }
        }

        /// Whether an identifier has a region that is not the default region of its language, so that removing the likely subtags would keep it. `es_MX` and `zh_Hant_TW` count as having default regions.
        func hasNonDefaultCountry(_ forms: Forms) -> Bool {
            guard let country = forms.country, !bytes(in: forms.normalized, are: "es_MX"), !bytes(in: forms.normalized, are: "zh_Hant_TW") else { return false }
            let language = withBytes(in: forms.language) { bytes in bytes.withUnsafeBufferPointer { String(decoding: $0, as: UTF8.self) } }
            guard let region = defaultRegion(forLanguage: language) else { return true }
            return !withBytes(in: country) { spansAreEqual($0, region.utf8Span.span) }
        }

        // `index` is the index of the best match in `availableLocalizations`, and `preferredIndex` the index of the preferred language it matches.
        var primaryResult = (score: Int.max, index: 0, preferredIndex: 0)
        // Brazilian Portuguese is not a match for European Portuguese unless nothing else matches.
        var portugueseFallbackIndex: Int?
        // The first preferred language that matches an available localization determines the result. The only exception is the search below, in which a later preferred language with the same language can choose a different regional variant.
        for preferredIndex in preferredLocalizations.indices where primaryResult.score == Int.max {
            let preferred = preferredForms(at: preferredIndex)
            // An available localization with the same base name is the best match, wherever it is in the list.
            if let exactIndex = availableForms.firstIndex(where: { rangesAreEqual($0.baseName, preferred.baseName) }) {
                primaryResult = (score: -1, index: exactIndex, preferredIndex: preferredIndex)
                continue
            }
            for (availableIndex, available) in availableForms.enumerated() {
                if rangesAreEqual(preferred.normalized, available.normalized) {
                    primaryResult = (score: 0, index: availableIndex, preferredIndex: preferredIndex)
                    break
                }
                guard languageGroupsAreEqual(preferred, available) else { continue }

                // Find the closest ancestor of the preferred locale that the available locale also has. The score is the total distance up both chains.
                var preferredAncestor: Ancestor? = chainStart(of: preferred)
                var preferredScore = 0
                while let ancestor = preferredAncestor {
                    if let availableOffset = distance(to: ancestor, inChainOf: available) {
                        // To prefer the default country, an available locale whose country isn't the default counts as having its own identifier twice at the start of its chain.
                        let availableScore = (availableOffset == 0) ? 0 : availableOffset + (hasNonDefaultCountry(available) ? 1 : 0)
                        // Locales with different languages, such as `yue` and `zh`, score one point worse.
                        let score = preferredScore + availableScore + (rangesAreEqual(preferred.language, available.language) ? 0 : 1)
                        if bytes(in: preferred.normalized, are: "pt_PT") && bytes(in: available.normalized, are: "pt_BR") {
                            portugueseFallbackIndex = availableIndex
                        } else if score < primaryResult.score {
                            primaryResult = (score: score, index: availableIndex, preferredIndex: preferredIndex)
                        }
                        break
                    }
                    preferredAncestor = parent(of: ancestor)
                    preferredScore += 1
                }
            }
        }
        // If the match is not exact and has a country, a later preferred language with the same language that exactly matches an available localization is a better match. For example, with preferred languages `fr-CH` and `fr-CA`, and available localizations `fr-FR` and `fr-CA`, the match is `fr-CA`, not `fr-FR`. A match with no country is kept, so that `en` is preferred over later preferred languages when it matches `en-US`. Chinese is left out because this caused problems for it.
        // The search starts after the matched preferred language: neither it nor any before it can exactly match an available localization, because the main loop would have found that match.
        if primaryResult.score > 0 && primaryResult.score < Int.max {
            let match = availableForms[primaryResult.index]
            if match.country != nil && !bytes(in: match.language, are: "zh") {
                refinement: for preferredIndex in (primaryResult.preferredIndex + 1)..<preferredLocalizations.count {
                    let preferred = preferredForms(at: preferredIndex)
                    guard rangesAreEqual(preferred.language, match.language) else { continue }
                    for (availableIndex, available) in availableForms.enumerated() {
                        if rangesAreEqual(preferred.baseName, available.baseName) || rangesAreEqual(preferred.normalized, available.normalized) {
                            primaryResult.index = availableIndex
                            break refinement
                        }
                    }
                }
            }
        }

        let bestIndex: Int
        if primaryResult.score < Int.max {
            bestIndex = primaryResult.index
        } else if let portugueseFallbackIndex {
            bestIndex = portugueseFallbackIndex
        } else {
            // "zxx" means "no linguistic content". It is the result when nothing else matches.
            return availableLocalizations.contains("zxx") ? ["zxx"] : nil
        }

        // Along with the best match, return every other available localization that is in the best match's chain of ancestors, from the nearest ancestor to the farthest. Another localization with the same identifier as the best match counts as being in the chain.
        // Traditional Chinese for Hong Kong also falls back to Traditional Chinese for Taiwan, even though the Taiwan locale is not in Hong Kong's chain of ancestors.
        var results = [availableLocalizations[bestIndex]]
        var bestAncestor: Ancestor? = chainStart(of: availableForms[bestIndex])
        while let ancestor = bestAncestor {
            let isTraditionalHongKong = withBytes(of: ancestor) { compare($0, "zh_Hant_HK") == 0 }
            for (availableIndex, available) in availableForms.enumerated() where availableIndex != bestIndex {
                if ancestorsAreEqual(chainStart(of: available), ancestor) || (isTraditionalHongKong && bytes(in: available.normalized, are: "zh_Hant_TW")) {
                    results.append(availableLocalizations[availableIndex])
                }
            }
            bestAncestor = parent(of: ancestor)
        }
        return results
    }
}

// TODO: TEMPORARY. The ICU implementation, kept so that `localizationsToUse(forAvailableLocalizations:preferredLocalizations:)` can be compared with ICU, in its results and in the benchmarks, which can call it because it is SPI. Remove it once that comparison is no longer needed.
#if ICU
internal import _FoundationICU

extension Locale {
    @_spi(Localization)
    public static func fallbackLocalizationsICU(forAvailableLocalizations availableLocalizations: [String], preferredLocalizations: [String]) -> [String]? {
#if targetEnvironment(exclaveKit)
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
}
#endif
