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

// Reads CLDR XML and writes the locale number JSON to standard output. For each locale, the JSON has the numbering systems and the minimum grouping digits. For each numbering system, it has the number symbols and the decimal pattern. The tool resolves each value through inheritance for every locale.
//
// Resolution:
//   - Include only the locales that icuLocales returns.
//   - Take a locale's parent from its <parentLocales> entry, else remove the last subtag, else use root. Where the parent is an alias, use the alias's target.
//   - Skip values marked draft="unconfirmed" or "provisional", the ↑↑↑ and ∅∅∅ markers, and `alt` values.
//   - Resolve numbers=traditional to the native system where the locale has no traditional system. Resolve native and finance to the default system where the locale has none.
//   - For a numbering system's symbol or decimal pattern, take the value from the nearest locale in the chain that has a value for that numbering system. If no locale in the chain has a value for that numbering system, use the `latn` value. Also use the `latn` value if a nearer locale makes the numbering system's `<symbols>` or `<decimalFormats>` an alias to `latn`. For example, `en` has no `<symbols numberSystem="arab">`, so `arab` in `en` uses the `arab` symbols from root.
//
// Each numbering system whose values differ from the Latin ones for some locale gets its own sub-block. The other systems use the Latin values for every locale, so they share the Latin sub-block.

import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

let otherNumberingSystemTypes = ["native", "traditional", "finance"]

// MARK: - Parsing

struct LocaleValues {
    var defaultNumberingSystem: String?
    var otherNumberingSystems: [String: String] = [:]
    var minimumGroupingDigits: String?
    /// Maps numbering system → symbol element → value, such as "latn" → "minusSign" → "-".
    var symbols: [String: [String: String]] = [:]
    var latinSymbolAliases: Set<String> = []
    var decimalFormats: [String: String] = [:]
    var latinDecimalFormatAliases: Set<String> = []
}

func parseLocale(_ url: URL) throws -> LocaleValues {
    var values = LocaleValues()
    guard let numbers = try loadDocument(url).rootElement()?.child("numbers") else { return values }
    values.defaultNumberingSystem = numbers.children("defaultNumberingSystem").lazy.compactMap(\.usableValue).first
    if let others = numbers.child("otherNumberingSystems") {
        for type in otherNumberingSystemTypes {
            if let value = others.children(type).lazy.compactMap(\.usableValue).first {
                values.otherNumberingSystems[type] = value
            }
        }
    }
    for symbols in numbers.children("symbols") where symbols.attribute("alt") == nil {
        let system = symbols.attribute("numberSystem") ?? "latn"
        if let alias = symbols.child("alias") {
            guard alias.attribute("path") == "../symbols[@numberSystem='latn']" else {
                fatalError("unhandled symbols alias \(alias.attribute("path") ?? "") in \(url.lastPathComponent)")
            }
            values.latinSymbolAliases.insert(system)
        }
        for element in symbolsElements {
            if let value = symbols.children(element).lazy.compactMap(\.usableValue).first {
                values.symbols[system, default: [:]][element] = value
            }
        }
    }
    values.minimumGroupingDigits = numbers.children("minimumGroupingDigits").lazy.compactMap(\.usableValue).first
    for formats in numbers.children("decimalFormats") where formats.attribute("alt") == nil {
        let system = formats.attribute("numberSystem") ?? "latn"
        if let alias = formats.child("alias") {
            guard alias.attribute("path") == "../decimalFormats[@numberSystem='latn']" else {
                fatalError("unhandled decimalFormats alias \(alias.attribute("path") ?? "") in \(url.lastPathComponent)")
            }
            values.latinDecimalFormatAliases.insert(system)
        }
        // Read the decimal pattern. It is in the `<decimalFormatLength>` and `<decimalFormat>` that have no `type`, and in the `<pattern>` that has no `type` and no `count`. The patterns with a `type` are compact number formats.
        let pattern = formats.children("decimalFormatLength").filter { $0.attribute("type") == nil }
            .flatMap { $0.children("decimalFormat").filter { $0.attribute("type") == nil } }
            .flatMap { $0.children("pattern").filter { $0.attribute("type") == nil && $0.attribute("count") == nil } }
            .lazy.compactMap(\.usableValue).first
        if let pattern {
            values.decimalFormats[system] = pattern
        }
    }
    return values
}

func loadNumberingSystems(_ url: URL) throws -> [String: [String]] {
    var systems: [String: [String]] = [:]
    for case let element as XMLElement in try loadDocument(url).nodes(forXPath: "//numberingSystems/numberingSystem[@type='numeric']") {
        guard let id = element.attribute("id"), let digits = element.attribute("digits") else { continue }
        let scalars = digits.unicodeScalars.map { String($0) }
        precondition(scalars.count == 10, "numbering system \(id) doesn't have 10 digits")
        systems[id] = scalars
    }
    return systems
}

/// Returns the regions that are valid in an `rg` keyword: the first two letters of each whole-region subdivision, such as uszzzz.
func loadValidRegions(_ url: URL) throws -> [String] {
    guard let element = try loadDocument(url).nodes(forXPath: "//idValidity/id[@type='subdivision'][@idStatus='unknown']").first else {
        fatalError("no unknown subdivisions in \(url.path)")
    }
    // Read only the text nodes, because `stringValue` includes the item-count comment.
    let ids = (element.children ?? []).filter { $0.kind == .text }.compactMap(\.stringValue).joined(separator: " ")
    return Set(ids.split(whereSeparator: \.isWhitespace).map { $0.prefix(2).uppercased() }).sorted()
}

// MARK: - Resolution

struct Resolver {
    let locales: [String: LocaleValues]
    let chains: [String: [String]]

    init(locales: [String: LocaleValues], parents: [String: String]) {
        self.locales = locales
        chains = resolutionChains(locales: Set(locales.keys), parents: parents)
    }

    func defaultNumberingSystem(_ locale: String) -> String {
        chains[locale]!.lazy.compactMap { locales[$0]!.defaultNumberingSystem }.first ?? "latn"
    }

    /// Returns the system for numbers=native, traditional, or finance. Traditional falls back to native, and the others fall back to the default system.
    func otherNumberingSystem(_ locale: String, _ type: String) -> String {
        if let value = chains[locale]!.lazy.compactMap({ self.locales[$0]!.otherNumberingSystems[type] }).first {
            return value
        }
        return type == "traditional" ? otherNumberingSystem(locale, "native") : defaultNumberingSystem(locale)
    }

    func minimumGroupingDigits(_ locale: String) -> String {
        let value = chains[locale]!.lazy.compactMap { locales[$0]!.minimumGroupingDigits }.first ?? "1"
        // The stored value must be one ASCII digit.
        precondition(value.utf8.count == 1 && ("1" ... "9").contains(value), "\(locale): minimumGroupingDigits \(value) isn't one digit from 1 through 9")
        return value
    }

    func symbols(_ locale: String, _ system: String) -> [String?] {
        symbolsElements.map { element in
            guard let symbol = value(locale, system, aliases: \.latinSymbolAliases, { $0.symbols[$1]?[element] }) else { preconditionFailure("root has no latn \(element)") }
            return symbol
        }
    }

    func decimalPattern(_ locale: String, _ system: String) -> String {
        guard let pattern = value(locale, system, aliases: \.latinDecimalFormatAliases, { $0.decimalFormats[$1] }) else { preconditionFailure("root has no latn decimal pattern") }
        return pattern
    }

    private func value(_ locale: String, _ system: String, aliases: KeyPath<LocaleValues, Set<String>>, _ read: (LocaleValues, String) -> String?) -> String? {
        if system != "latn" {
            for l in chains[locale]! {
                if locales[l]![keyPath: aliases].contains(system) { break }
                if let value = read(locales[l]!, system) { return value }
            }
        }
        for l in chains[locale]! {
            if let value = read(locales[l]!, "latn") { return value }
        }
        return nil
    }
}

// MARK: - Driver

@main
struct GenerateLocaleNumberData {
    static func main() throws {
        guard let cldrPath = ProcessInfo.processInfo.environment["CLDR_PATH"] else {
            print("error: CLDR_PATH is not set", to: &standardError)
            exit(1)
        }
        let cldrURL = URL(fileURLWithPath: cldrPath, isDirectory: true)
        let supplementalURL = cldrURL.appendingPathComponent("common/supplemental", isDirectory: true)

        print("  loading supplemental data…", to: &standardError)
        let parents = try loadParentMap(supplementalURL: supplementalURL.appendingPathComponent("supplementalData.xml"))
        let numberingSystems = try loadNumberingSystems(supplementalURL.appendingPathComponent("numberingSystems.xml"))
        let likelySubtags = try loadLikelySubtags(supplementalURL: supplementalURL.appendingPathComponent("likelySubtags.xml"))
        let validRegions = try loadValidRegions(cldrURL.appendingPathComponent("common/validity/subdivision.xml"))
        precondition(validRegions.contains("US") && validRegions.contains("XK") && !validRegions.contains("XX") && !validRegions.contains("EU"), "unexpected valid regions")

        print("  parsing locale files…", to: &standardError)
        let (files, localesWithoutData) = try loadICULocaleFiles(cldrURL: cldrURL, parents: parents, likelySubtags: likelySubtags)
        var locales: [String: LocaleValues] = [:]
        for (locale, url) in files {
            locales[locale] = try parseLocale(url)
        }
        for locale in localesWithoutData {
            locales[locale] = LocaleValues()
        }

        print("  resolving \(locales.count) locales…", to: &standardError)
        let resolver = Resolver(locales: locales, parents: parents)
        let sortedLocales = locales.keys.sorted()

        // Parse each distinct pattern once, not once for each of the 50,000 locale and numbering system pairs.
        var valuesByPattern: [String: [String?]] = [:]
        func resolvedDecimalPatternFieldValues(_ locale: String, _ system: String) -> [String?] {
            let pattern = resolver.decimalPattern(locale, system)
            if let values = valuesByPattern[pattern] {
                return values
            }
            guard let parsed = NumberPattern(pattern) else {
                fatalError("\(locale): the decimal pattern \"\(pattern)\" isn't valid UTS #35 syntax")
            }
            // A pattern with grouping needs both sizes.
            precondition(parsed.primaryGrouping == 0 || parsed.secondaryGrouping > 0, "\(locale): the decimal pattern \"\(pattern)\" has no secondary grouping size")
            precondition(parsed.primaryGrouping < 10 && parsed.secondaryGrouping < 10, "\(locale): the decimal pattern \"\(pattern)\" has a grouping size of more than one digit")
            guard !parsed.hasPadding else {
                fatalError("\(locale): the decimal pattern \"\(pattern)\" has padding, which the formatter doesn't support")
            }
            var parts: [String?] = [String(parsed.primaryGrouping), String(parsed.secondaryGrouping)]
            for subpattern in [parsed.positive, parsed.negative, parsed.explicitPlus] {
                guard let (prefix, suffix) = subpattern.prefixAndSuffixWithPlaceholders else {
                    fatalError("\(locale): the decimal pattern \"\(pattern)\" has a currency sign, which the formatter doesn't support")
                }
                parts += [prefix.isEmpty ? nil : prefix, suffix.isEmpty ? nil : suffix]
            }
            valuesByPattern[pattern] = parts
            return parts
        }

        var ownSystems = Set<String>()
        for locale in sortedLocales {
            let latinSymbols = resolver.symbols(locale, "latn")
            let latinDecimalPattern = resolvedDecimalPatternFieldValues(locale, "latn")
            for system in numberingSystems.keys where system != "latn" && (resolver.symbols(locale, system) != latinSymbols || resolvedDecimalPatternFieldValues(locale, system) != latinDecimalPattern) {
                ownSystems.insert(system)
            }
        }
        let numberSystemsWithValues = ["latn"] + ownSystems.sorted()

        var numbersElementValues = BlockTable<String?>()
        var numbersElementValueIndexes: [String: Int] = [:]
        var numberSystemSymbols = BlockTable<String?>()
        var numberSystemDecimalPatterns = BlockTable<String?>()
        var symbolRows = BlockTable<Int>()
        var decimalPatternRows = BlockTable<Int>()
        var numberSystemSymbolRowIndexes: [String: Int] = [:]
        var numberSystemDecimalPatternRowIndexes: [String: Int] = [:]
        for locale in sortedLocales {
            let elements = [resolver.defaultNumberingSystem(locale)] + otherNumberingSystemTypes.map { resolver.otherNumberingSystem(locale, $0) } + [resolver.minimumGroupingDigits(locale)]
            numbersElementValueIndexes[locale] = numbersElementValues.index(of: elements)
            numberSystemSymbolRowIndexes[locale] = symbolRows.index(of: numberSystemsWithValues.map { numberSystemSymbols.index(of: resolver.symbols(locale, $0)) })
            numberSystemDecimalPatternRowIndexes[locale] = decimalPatternRows.index(of: numberSystemsWithValues.map { numberSystemDecimalPatterns.index(of: resolvedDecimalPatternFieldValues(locale, $0)) })
        }
        print("  <numbers> elements: \(numbersElements.count) elements, \(numbersElementValues.blocks.count) distinct lists", to: &standardError)
        print("  numbering systems: \(numberSystemsWithValues.count) with values, \(numberSystemSymbols.blocks.count) distinct symbol lists in \(symbolRows.blocks.count) rows, \(numberSystemDecimalPatterns.blocks.count) distinct decimal patterns in \(decimalPatternRows.blocks.count) rows", to: &standardError)

        let schema = LocaleNumberDataSchema(
            generatedFrom: "CLDR \(detectCLDRVersion(cldrURL))",
            cldrVersion: detectCLDRVersion(cldrURL),
            numberingSystems: numberingSystems,
            numbersElements: numbersElements,
            numbersElementValues: numbersElementValues.blocks,
            numbersElementValueIndexes: numbersElementValueIndexes,
            symbolsElements: symbolsElements,
            numberSystemSymbols: numberSystemSymbols.blocks,
            decimalPatternFields: decimalPatternFields,
            numberSystemDecimalPatterns: numberSystemDecimalPatterns.blocks,
            numberSystemsWithValues: numberSystemsWithValues,
            numberSystemSymbolRows: symbolRows.blocks,
            numberSystemSymbolRowIndexes: numberSystemSymbolRowIndexes,
            numberSystemDecimalPatternRows: decimalPatternRows.blocks,
            numberSystemDecimalPatternRowIndexes: numberSystemDecimalPatternRowIndexes,
            parents: parents,
            aliases: localeAliases,
            defaultScripts: defaultScripts(likelySubtags: likelySubtags),
            validRegions: validRegions
        )
        try writeJSON(schema)
    }
}
