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

// Reads the locale number JSON and writes the locale number Swift table. This tool is stage 2 of the locale number data pipeline.
//
// Environment:
//   - INPUT        : path to the locale number JSON
//   - OUTPUT_SWIFT : path to write the Swift table
//   - LOCALES      : comma-separated locales to include ("" = all)
//   - FALLBACK     : locale used where a language has no data ("" = root)
//
// The JSON already contains each locale's values with inheritance applied, so the runtime doesn't fall back to a parent locale for a missing value.

import Foundation

func bidiMarkLengths(_ symbols: [String?]) -> String? {
    let marks: Set<Unicode.Scalar> = ["\u{061C}", "\u{200E}", "\u{200F}"]
    var digits = ""
    for symbol in symbols {
        let scalars = Array((symbol ?? "").unicodeScalars)
        let leading = scalars.prefix { marks.contains($0) }
        let trailing = scalars.dropFirst(leading.count).reversed().prefix { marks.contains($0) }
        let leadingLength = leading.reduce(0) { $0 + UTF8.width($1) }
        let trailingLength = trailing.reduce(0) { $0 + UTF8.width($1) }
        precondition(leadingLength < 10 && trailingLength < 10, "a symbol has more than 9 bytes of bidi marks at one end")
        digits += "\(leadingLength)\(trailingLength)"
    }
    return digits.allSatisfy { $0 == "0" } ? nil : digits
}

@main
struct BuildLocaleNumberData {
    static func main() throws {
        let options = readOptions()
        let schema = try JSONDecoder().decode(LocaleNumberDataSchema.self, from: Data(contentsOf: URL(fileURLWithPath: options.inputPath)))

        let included = includedLocales(allLocales: Set(schema.numbersElementValueIndexes.keys), options: options)
        let sortedLocales = sortedByUTF8(included)

        // The JSON stores values by position, so its order has to match the schema's.
        guard schema.numbersElements == numbersElements && schema.symbolsElements == symbolsElements && schema.decimalPatternFields == decimalPatternFields else {
            print("error: the JSON's element and field names don't match locale-number-data-schema.swift. Run utils/update-locale-data first.", to: &standardError)
            exit(1)
        }
        let systemsWithSymbols = schema.numberSystemsWithValues
        let placeholderSymbols = LocalizedReplacementPlaceholder.allCases.map { symbolsElements.firstIndex(of: "\($0)")! }
        precondition(systemsWithSymbols.first == "latn", "the first symbols sub-block must be latn")
        let (values, fullRows, localeRows) = packRows(locales: sortedLocales) { locale in
            let elements = schema.numbersElementValues[schema.numbersElementValueIndexes[locale]!]
            let symbolRow = schema.numberSystemSymbolRows[schema.numberSystemSymbolRowIndexes[locale]!]
            let decimalPatternRow = schema.numberSystemDecimalPatternRows[schema.numberSystemDecimalPatternRowIndexes[locale]!]
            return [elements] + zip(symbolRow, decimalPatternRow).map { symbolsIndex, decimalPatternIndex in
                let symbols = schema.numberSystemSymbols[symbolsIndex]
                return symbols + schema.numberSystemDecimalPatterns[decimalPatternIndex] + [bidiMarkLengths(placeholderSymbols.map { symbols[$0] })]
            }
        }
        let systemsStart = 0
        let latinSymbolsStart = 1
        let firstOverride = 2
        let overrideCount = 3
        let rowWidth = 4
        var rows: [[Int]] = []
        var overrides: [Int] = []
        for fullRow in fullRows {
            // A full row has where the numbering systems start, then where each numbering system's symbols start, in `systemsWithSymbols` order.
            let systems = fullRow[0]
            let symbols = fullRow.dropFirst()
            let latin = symbols.first!
            let start = overrides.count / 2
            for (systemIndex, symbolsStart) in symbols.enumerated() where symbolsStart != latin {
                overrides += [systemIndex, symbolsStart]
            }
            var row = Array(repeating: 0, count: rowWidth)
            row[systemsStart] = systems
            row[latinSymbolsStart] = latin
            row[firstOverride] = start
            row[overrideCount] = overrides.count / 2 - start
            rows.append(row)
        }
        precondition(overrides.count / 2 <= Int(UInt16.max), "too many overrides for UInt16 indexes")

        let systems = sortedByUTF8(schema.numberingSystems.keys)
        let (systemZeros, irregularDigits) = digitTables(systems.map { schema.numberingSystems[$0]! })
        let pool = StringPool(values + systems + irregularDigits + systemsWithSymbols)
        let validRegions = regionBitmap(schema.validRegions)

        // MARK: Render
        var out = fileHeader(tool: "build-locale-data", cldrVersion: schema.cldrVersion, options: options, localeCount: sortedLocales.count)
        out += "package enum _LocaleNumberData {\n"
        out += """
            // Each locale has a row of 4 numbers in `rows`:
            // - Where the locale's numbering systems start in `values`.
            // - Where the locale's Latin (`latn`) symbols start in `values`.
            // - The locale's first override in `overrides`.
            // - How many overrides the locale has.
            //
            // An override is a numbering system whose symbols for this locale differ from the Latin symbols, such as `arab`.
            internal static let rowWidth = \(rowWidth)
            internal static let systemsStart = \(systemsStart)
            internal static let latinSymbolsStart = \(latinSymbolsStart)
            internal static let firstOverride = \(firstOverride)
            internal static let overrideCount = \(overrideCount)


        """
        out += slotEnum("SystemSlot", numbersElements, comment: "The values in the systems sub-block, in order.")
        out += slotEnum("SymbolSlot", numberSystemFields + ["bidiMarkLengths"], comment: "The values in each symbols sub-block, in order:\n    // - \(symbolsElements.count) `<symbols>` elements\n    // - \(decimalPatternFields.count) parts of the decimal pattern\n    // - UTF-8 lengths of the bidi marks at the start and end of each symbol in `LocalizedReplacementPlaceholder` order")
        out += """
            // The control characters in a stored prefix or suffix. Each one stands for a symbol, such as U+0001 for the minus sign.
            package enum LocalizedReplacementPlaceholder : UInt8 {
                case \(LocalizedReplacementPlaceholder.allCases.map { "\($0) = " + String(format: "0x%02X", $0.rawValue) }.joined(separator: ", "))
            }


        """
        out += table("symbolSystems", "UInt32", systemsWithSymbols.map(pool.entry).map(hex), comment: "`latn`, then each numbering system that has an override for some locale.", perLine: 8)
        out += table("values", "UInt32", values.map(pool.entry).map(hex), comment: "The numbering systems and the symbols of every locale. Locales with the same values share them.", perLine: 8)
        // If two locales have the same values for a sub-block, their rows point to the same place in `values`. For example, `ar` and `ar_EG` have different numbering systems but the same symbols, so their rows share the symbols sub-blocks but not the numbering systems sub-block.
        // The tool stores sub-blocks and pooled text in the order that the locales first use them, so most of a locale's sub-blocks are next to each other.
        out += table("rows", "UInt16", rows.flatMap { $0.map(String.init) }, comment: "The rows, 4 numbers each.", perLine: rowWidth)
        out += table("overrides", "UInt16", overrides.map(String.init), comment: "The overrides, 2 numbers each: the numbering system's position in `symbolSystems`, then where its symbols start in `values`.", perLine: 16)

        out += table("localeRows", "UInt16", localeRows.map(String.init), comment: "Holds the row in `rows` for each locale in `_LocaleIDData.localeIDs`.", perLine: 16)
        out += table("numberingSystemIDs", "UInt32", systems.map(pool.entry).map(hex), comment: "Holds the numeric numbering systems, sorted by UTF-8 bytes.", perLine: 8)
        out += table("numberingSystemZeros", "UInt32", systemZeros.map(hex), comment: "Holds the zero digit of each numbering system. The UTF-8 of each other digit differs from the zero only in the last byte. For a system in `irregularDigits`, the entry is 0x80000000 plus the system's index there.", perLine: 8)
        out += table("irregularDigits", "UInt32", irregularDigits.map(pool.entry).map(hex), comment: "Holds digits 0 through 9 of each system whose digits don't follow its zero in Unicode.", perLine: 10)
        out += table("validRegions", "UInt32", validRegions.map(hex), comment: "Holds the regions that are valid in an rg keyword, with one bit for each code. The bit for a code is (first letter - A) * 26 + (second letter - A).", perLine: 8)
        out += staticString("pool", pool.bytes, comment: "Text longer than 3 UTF-8 bytes.", columns: 100)
        out += "}\n"

        try out.write(toFile: options.outputSwiftPath, atomically: true, encoding: .utf8)
        print("  locales: \(sortedLocales.count), values: \(values.count), rows: \(rows.count), pool: \(pool.bytes.count) B", to: &standardError)
        let size = systemsWithSymbols.count * 4 + values.count * 4 + rows.count * rowWidth * 2 + overrides.count * 2 + sortedLocales.count * 2 + systems.count * 8 + irregularDigits.count * 4 + validRegions.count * 4 + pool.bytes.count
        print("  table bytes: \(size)", to: &standardError)
    }
}
