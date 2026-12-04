# TimeZone.localizedName: Why the `localizedName_dateIndependent` test must not branch on DST

## Background

`Tests/FoundationInternationalizationTests/TimeZoneTests.swift` contains the test
`localizedName_dateIndependent`, which historically looked like this:

```swift
func test(_ tzIdentifier: String, _ localeIdentifier: String, _ style: TimeZone.NameStyle,
          _ expected: String?, _ expectedDST: String?, sourceLocation: SourceLocation = #_sourceLocation) {
    let tz = TimeZone(identifier: tzIdentifier)
    guard let expected else {
        #expect(tz == nil, sourceLocation: sourceLocation)
        return
    }
    let locale = Locale(identifier: localeIdentifier)
    if let tz, tz.isDaylightSavingTime(for: .now) {
        #expect(tz.localizedName(for: style, locale: locale) == expectedDST, sourceLocation: sourceLocation)
    } else {
        #expect(tz?.localizedName(for: style, locale: locale) == expected, sourceLocation: sourceLocation)
    }
}

test("Europe/Paris", "zh_TW", .shortDaylightSaving, "GMT+1", "GMT+2")
```

The test kept failing whenever Europe's daylight-saving time changed. On the day of the
autumn transition (e.g. 2025-10-26, 2026-10-25) and for the whole winter afterwards,
`tz.isDaylightSavingTime(for: .now)` is `false`, the `expected` branch is taken, and the
assertion `localizedName(.shortDaylightSaving) == "GMT+1"` fails because ICU returns
`"GMT+2"` all year round.

## How the name lookup actually works

On Linux, `TimeZone.localizedName(for:locale:)` for a zone like `Europe/Paris` goes
through `_TimeZoneICU.localizedName(for:locale:)`
(`Sources/FoundationInternationalization/TimeZone/TimeZone_ICU.swift`), which for the
`.shortStandard` / `.shortDaylightSaving` / `.standard` / `.daylightSaving` styles calls
ICU's `ucal_getTimeZoneDisplayName` with `UCAL_SHORT_STANDARD`, `UCAL_SHORT_DST`, etc.

`ucal_getTimeZoneDisplayName` calls `TimeZone::getDisplayName(inDaylight, style, locale, result)`
(`icuSources/i18n/timezone.cpp` in swift-foundation-icu), which does:

1. **Canonicalization** — `ZoneMeta::getCanonicalCLDRID`: a fixed table lookup, no date input.
2. **Metazone resolution** — `ZoneMeta::getMetazoneID(tzID, date, mzID)`: the CLDR `metaZones`
   table maps a zone to a metazone. The table does carry `from`/`to` date ranges, but those
   exist only for zones whose *metazone assignment changed historically* (e.g. a zone that was
   reclassified). For `Europe/Paris` the mapping to `Europe_Central` has a single entry covering
   all dates, so the result is constant.
3. **Locale name lookup** — `TimeZoneNamesImpl::getDisplayName` loads the locale's
   metazone names (e.g. `zh_TW`'s `Europe_Central` short standard = "GMT+1", short daylight =
   "GMT+2"). `ZNames::getName(type)` does not fall back to other name types; missing names
   are simply absent.
4. **Localized-GMT fallback** — if the locale has no name for that metazone/type:

   ```cpp
   offset = inDaylight && useDaylightTime() ? getRawOffset() + getDSTSavings() : getRawOffset();
   ```

   `getRawOffset()` and `getDSTSavings()` are fixed properties of the zone (+1h / +1h for
   Europe/Paris), and `useDaylightTime()` is "does this zone ever use DST" — again no date input.
   So the fallback produces "GMT+1" for the standard style and "GMT+2" for the daylight style,
   regardless of when it is evaluated.

**Conclusion:** for these styles the result depends only on (zone, style, locale), never on
the current date or whether today happens to be in DST. `GMT+1`/`GMT+2` are not "the winter
answer" and "the summer answer" — they are *the* answers for the standard and daylight styles.

## Why the `expected` / `expectedDST` branch was wrong

The branch encoded the assumption that the answer changes with the season. Since the answer
does not change, one of the two hard-coded expectations was necessarily wrong half the year.
The test could only pass during one season and fail during the other — exactly the flakiness
that was observed, and the reason this test was previously disabled ("fails when there is DST
in Europe") and later re-enabled with new, still-wrong guesses.

The dual-expectation mechanism itself originated from a real date-dependence of the
**`.generic`** style: near a DST transition, ICU may append a city to disambiguate a
non-golden zone (e.g. "Central European Time (Germany)"). That issue is handled correctly by
using golden zones in the test (e.g. `Europe/Paris` for `Europe_Central`), not by branching
the expectation on today's DST state. The branch was then copy-pasted onto styles that never
needed it.

## Verification

Because the FoundationLinux build bundles its own ICU main data
(`icu_packaged_main_data.*.inc.h` in swift-foundation-icu, registered via
`U_ICUDATA_ENTRY_POINT`), the test environment's data was reproduced exactly:

1. The four packaged data chunks were extracted from `icu_packaged_main_data.{0..3}.inc.h`
   and concatenated into a valid combined `.dat` image (header `90 00 DA 27`, data format
   `CmnD`, ~34 MB).
2. The image was registered with `udata_setCommonData(...)` in a small C++ harness linked
   against ICU 74 (the same major version and CLDR data generation used by CI).
3. Every `(zone, locale, style)` combination asserted by the test was evaluated at:
   - a winter date (2024-01-01),
   - a summer date (2024-07-01),
   - "now" (2026-10-25, the actual DST transition day),
   - moments immediately before and after the 2026-10-25 transition (2026-10-25T00:50Z and
     01:00Z).

Results were identical in every case:

| Zone | Style | Result (all dates) |
| --- | --- | --- |
| Europe/Paris, zh_TW | `.shortStandard` | `GMT+1` |
| Europe/Paris, zh_TW | `.shortDaylightSaving` | `GMT+2` |
| America/Los_Angeles, zh_TW | `.shortStandard` | `PST` |
| Antarctica/Davis, zh_TW | `.shortStandard` | `GMT+7` |
| Asia/Chongqing, zh_TW | `.shortStandard` | `GMT+8` |
| America/Sao_Paulo, zh_TW | `.shortStandard` | `GMT-3` |
| (generic cases, en_US) | `.generic` | unchanged winter/summer |

The `.standard` cases (`GMT`, `GMT+8`, `PST`) were likewise verified, including the alias
resolution `PST -> America/Los_Angeles`.

## Future-proofing

The fix was checked against future ICU/CLDR data as well:

- CLDR `main` (post-46) has **removed** the `zh_Hant` short metazone names for
  `Europe_Central` (`<short>` block no longer present in `zh_Hant.xml`).
- ICU `main` `TimeZone::getDisplayName` still falls back to the localized GMT offset computed
  from `getRawOffset()` / `getRawOffset() + getDSTSavings()` — still date-independent.

So even when the bundled data drops the short names, the same `GMT+1` / `GMT+2` values are
produced. The test expectations therefore remain correct across data updates as well.

## The fix

`localizedName_dateIndependent` now asserts a single expected value per `(zone, locale, style)` and
contains no reference to the current date. The helper's `expectedDST` parameter and the
`tz.isDaylightSavingTime(for: .now)` branch were removed, and a comment in the test documents
why the names are date-independent so the seasonal branch is not reintroduced.
