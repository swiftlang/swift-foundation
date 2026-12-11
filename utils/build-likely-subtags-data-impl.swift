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

// Reads LikelySubtagsData.json and writes the likely subtags Swift table.
//
// Environment:
//   - INPUT        : the directory with LikelySubtagsData.json
//   - OUTPUT_SWIFT : path to write the Swift table
//
// The table has every identifier in LikelySubtagsData.json. The tool doesn't read LOCALES or FALLBACK.
//
// `EncodedLocaleSubtags` (LikelySubtagsLookup.swift) uses the same codes as this tool. Change the 2 files together.

import Foundation

/// The region code of "000". It is after all region codes of 2 letters.
let digitRegionOffset: UInt64 = 1 + 26 * 26

/// The number of bits of an index in `scripts` or `regions`.
let indexBits: UInt64 = 8

// The number of bytes in each row of each table. The generator writes these numbers into the data file as constants, and the lookup reads the constants.
let regionWidth = 2
let scriptWidth = 3
let languagePrefixRowStartWidth = 2
let languageRowWidth = 2
let languageScriptRegionWidth = 3
/// The number of bytes of the identifier, and of its likely subtags, in a row of `otherRows`.
let otherIdentifierWidth = 5

struct Subtags {
    var language: UInt64
    var script: UInt64
    var region: UInt64
}

/// Returns the index of each letter of `s` in the alphabet, from 0 for "a" and "A".
func letterIndexes(_ s: Substring) -> [UInt64] { s.utf8.map { UInt64($0 | 0x20) - UInt64(UInt8(ascii: "a")) } }

func languageCode(_ s: Substring) -> UInt64 {
    precondition((2...3).contains(s.utf8.count), "language \(s)")
    var languageDigits = letterIndexes(s).map { $0 + 1 }
    while languageDigits.count < 3 { languageDigits.append(0) }
    return languageDigits.reduce(0) { $0 * 27 + $1 }
}

func scriptCode(_ s: Substring) -> UInt64 {
    precondition(s.utf8.count == 4, "script \(s)")
    return 1 + letterIndexes(s).reduce(0) { $0 * 26 + $1 }
}

func regionCode(_ s: Substring) -> UInt64 {
    if s.utf8.count == 2 {
        return 1 + letterIndexes(s).reduce(0) { $0 * 26 + $1 }
    }
    precondition(s.utf8.count == 3 && s.utf8.allSatisfy { $0 >= UInt8(ascii: "0") && $0 <= UInt8(ascii: "9") }, "region \(s)")
    return digitRegionOffset + UInt64(s)!
}

func parseSubtags(_ s: String) -> Subtags {
    let parts = s.split(separator: "_", omittingEmptySubsequences: false)
    var subtags = Subtags(language: languageCode(parts[0]), script: 0, region: 0)
    for part in parts.dropFirst() {
        if part.utf8.count == 4 {
            subtags.script = scriptCode(part)
        } else {
            subtags.region = regionCode(part)
        }
    }
    return subtags
}

/// Returns the declaration of the constant `name` with the value `width`, which is the number of bytes in each row of `table`.
func widthConstant(_ name: String, _ width: Int, of table: String) -> String {
    "    /// The number of bytes in each row of `\(table)`.\n    internal static let \(name) = \(width)\n\n"
}

/// Returns the declaration of `values` as a `StaticString` after the doc comment `doc`.
/// Each value takes `width` bytes, and each byte stores 7 bits of the value, most significant first, so that every byte is ASCII.
/// There are `valuesPerRow` values in each row. Each source line starts at the start of a row, with 32 / row width rows on each line.
func septetTable(_ name: String, _ values: [UInt64], width: Int, valuesPerRow: Int = 1, doc: String) -> String {
    var bytes: [UInt8] = []
    for value in values {
        precondition(value < 1 << (7 * UInt64(width)), "\(name): \(value) doesn't fit in \(width) bytes")
        for k in (0..<width).reversed() {
            bytes.append(UInt8((value >> (7 * UInt64(k))) & 0x7F))
        }
    }
    // Escape the bytes that can't appear as they are in a string literal. End each line but the last with a backslash so that the line breaks aren't part of the string.
    let bytesPerLine = 32 / (width * valuesPerRow) * (width * valuesPerRow)
    var lines = [""]
    for (offset, byte) in bytes.enumerated() {
        if offset > 0 && offset % bytesPerLine == 0 { lines.append("") }
        switch byte {
        case UInt8(ascii: "\\"): lines[lines.count - 1] += "\\\\"
        case UInt8(ascii: "\""): lines[lines.count - 1] += "\\\""
        case 0x20 ... 0x7E: lines[lines.count - 1].unicodeScalars.append(Unicode.Scalar(byte))
        default: lines[lines.count - 1] += "\\u{\(String(byte, radix: 16, uppercase: true))}"
        }
    }
    var out = doc.split(separator: "\n").map { "    \($0)\n" }.joined()
    out += "    internal static let \(name): StaticString = \"\"\"\n"
    return out + "        " + lines.joined(separator: "\\\n        ") + "\n        \"\"\"\n\n"
}

@main
struct BuildLikelySubtagsData {
    static func main() throws {
        let options = readOptions()
        let directory = URL(fileURLWithPath: options.inputPath, isDirectory: true)
        let data = try JSONDecoder().decode(LikelySubtagsDataSchema.self, from: Data(contentsOf: directory.appendingPathComponent("LikelySubtagsData.json")))

        var languageSubtags: [UInt64: (script: UInt64, region: UInt64)] = [:]
        var others: [(from: Subtags, to: Subtags)] = []
        for (fromString, toString) in data.likelySubtags {
            let from = parseSubtags(fromString)
            let to = parseSubtags(toString)
            precondition(to.language != 0 && to.script != 0 && to.region != 0, "incomplete likely subtags \(fromString) -> \(toString)")
            // Put "und" in `otherRows`. It maps to a different language, and a row of `languageRows` keeps the language.
            if from.script == 0, from.region == 0, fromString != "und" {
                precondition(from.language == to.language, "language changes in \(fromString) -> \(toString)")
                languageSubtags[from.language] = (to.script, to.region)
            } else {
                others.append((from, to))
            }
        }

        let scripts = Array(Set(languageSubtags.values.map(\.script)).union(others.flatMap { [$0.from.script, $0.to.script] }).subtracting([0])).sorted()
        let regions = Array(Set(languageSubtags.values.map(\.region)).union(others.flatMap { [$0.from.region, $0.to.region] }).subtracting([0])).sorted()
        precondition(scripts.count < 1 << indexBits && regions.count < 1 << indexBits, "the index of a script or region must fit in \(indexBits) bits")

        /// Packs `subtags` into 32 bits: the language code, then 1 + the script index and 1 + the region index, with 0 for none.
        func pack(_ subtags: Subtags) -> UInt64 {
            let script = subtags.script == 0 ? 0 : UInt64(scripts.firstIndex(of: subtags.script)! + 1)
            let region = subtags.region == 0 ? 0 : UInt64(regions.firstIndex(of: subtags.region)! + 1)
            return subtags.language << (2 * indexBits) | script << indexBits | region
        }
        let otherRows = others.map { (from: pack($0.from), to: pack($0.to)) }.sorted { $0.from < $1.from }
        precondition(Set(otherRows.map(\.from)).count == otherRows.count, "duplicate identifiers")

        // Store each language as its third letter and the index of its script and region in `languageScriptRegions`, under a directory of the first two letters.
        let languages = languageSubtags.keys.sorted()
        let scriptRegions = Array(Set(languageSubtags.values.map { $0.script << 32 | $0.region })).sorted()
        precondition(scriptRegions.count < 512, "the index of a script and region must fit in 9 bits")
        precondition(languages.count < 1 << (7 * languagePrefixRowStartWidth), "a row number must fit in \(languagePrefixRowStartWidth) bytes")
        let scriptRegionIndexes = Dictionary(uniqueKeysWithValues: scriptRegions.enumerated().map { ($1, UInt64($0)) })
        let languageRows = languages.map { language in
            let subtags = languageSubtags[language]!
            return (language % 27) * 512 + scriptRegionIndexes[subtags.script << 32 | subtags.region]!
        }
        // A language code is prefix * 27 + third letter, and the prefix is at most 26 * 27 + 26 = 728. The last entry marks the end of the rows.
        var languagePrefixRowStarts: [UInt64] = []
        var row = 0
        for prefix in 0...729 {
            while row < languages.count && languages[row] / 27 < prefix {
                row += 1
            }
            languagePrefixRowStarts.append(UInt64(row))
        }

        // Compute the numbers in the lookup examples from the tables.
        let es = languageCode("es")
        let esRow = languages.firstIndex(of: es)!
        let esScriptRegion = scriptRegions[Int(languageRows[esRow] % 512)]
        let esScript = scripts.firstIndex(of: esScriptRegion >> 32)!
        let esRegion = regions.firstIndex(of: esScriptRegion & 0xFFFF_FFFF)!
        precondition(regionWidth == 2, "update the 2-byte example in the Rows section of the documentation")

        var out = """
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
        // Generated by utils/build-locale-data. Do not edit by hand.
        // CLDR version: \(data.cldrVersion)
        // Locales: all
        //===----------------------------------------------------------------------===//

        /// The likely subtags of each language, as numbers. `_likelySubtags` in LikelySubtagsLookup.swift reads these tables.
        ///
        /// ## Codes
        ///
        /// We encode each language, script and region as a code, respectively
        ///
        ///     Kind      Letters    Base   Letter values        Code
        ///     language  2 or 3     27     "a" is 1, "z" is 26  the number. 0 means no letter.
        ///     script    4          26     "a" is 0, "z" is 25  1 + the number, 0 means no script
        ///     region    2          26     "a" is 0, "z" is 25  1 + the number, 0 means no region
        ///     region    3 digits   10     the digit            677 + the number
        ///
        /// For example,
        /// "es" is represented as 4158 (5 * 27^2 + 19 * 27 + 0 == 4158)
        /// "und" is represented as 15691 (21 * 27^2 + 14 * 27 + 4 == 15691)
        ///
        /// ## Rows
        ///
        /// Each table is a `StaticString` of rows. Every row consists of `width` bytes; row `i` starts at byte `i * width`.
        /// Each byte is 0 to 127 to represent an ASCII letter. A row of the bytes b0, b1, ..., bn stores the value b0 * 128^n + b1 * 128^(n - 1) + ... + bn.
        /// For example, the row of the region "419" in `regions` is stored as a 2-byte string `\\u{8}H`.
        /// We can get "419" from the stored bytes by calculating the raw value: `(8 ("\\u{8}") * 128 + 72 ("H")) - 677 == 419".
        ///
        /// A byte that isn't a printable character is written as an escape such as `\\u{8}`, so the lines have different lengths.
        ///
        ///     Byte                       Written as                           Example
        ///     0 to 31 (control)          \\u{X}, where X is the byte in hex    8: \\u{8}, 26: \\u{1A}
        ///     127 (delete)               \\u{7F}
        ///     34 (")                     \\"
        ///     92 (\\)                     \\\\
        ///     every other byte, 32-126   the character itself                 72: H, 32: space
        ///
        /// ## Likely subtags of a language or of an identifier with script or region
        ///
        /// The data maps each identifier to its likely subtags, as CLDR's likelySubtags.xml does with `from` and `to`.
        /// An identifier with only a language, such as "es", is in `languageRows`. Other kinds of identifiers are in `otherRows`, including identifiers with a script or a region, i.e. "sr_ME", and "und", such as "und" and "und_419".
        ///
        /// ## Look up the likely subtags given a language
        ///
        /// For example, to look up the likely subtags for "es" (code \(es)):
        ///
        ///     // In this pseudocode, table[i] is the value of row i of table.
        ///     code              = \(es)
        ///     prefix            = code / 27                                // \(es / 27), "es"
        ///     thirdLetter       = code % 27                                // \(es % 27), no third letter
        ///     rows              = languagePrefixRowStarts[prefix] ..< languagePrefixRowStarts[prefix + 1] // \(languagePrefixRowStarts[Int(es / 27)]) ..< \(languagePrefixRowStarts[Int(es / 27) + 1])
        ///     i                 = the i in rows where languageRows[i] / 512 == thirdLetter // \(esRow): languageRows[\(esRow)] = \(languageRows[esRow]), and \(languageRows[esRow]) / 512 = \(languageRows[esRow] / 512)
        ///     scriptRegionIndex = languageRows[i] % 512                    // \(languageRows[esRow]) % 512 = \(languageRows[esRow] % 512)
        ///     scriptRegion      = languageScriptRegions[scriptRegionIndex] // \(esScript * 256 + esRegion)
        ///     script            = scripts[scriptRegion / 256]              // scripts[\(esScript)], the code of "Latn"
        ///     region            = regions[scriptRegion % 256]              // regions[\(esRegion)], the code of "ES"
        ///
        /// The likely subtags of "es" are "es_Latn_ES". The language does not change. If there is no row with the third letter, there are no likely subtags for the language in the data.
        enum _LikelySubtagsData {

        """

        out += widthConstant("regionWidth", regionWidth, of: "regions")
        out += septetTable("regions", regions, width: regionWidth, doc: """
            /// The region codes in the data, sorted. There are `regionWidth` bytes in each row.
            """)

        out += widthConstant("scriptWidth", scriptWidth, of: "scripts")
        out += septetTable("scripts", scripts, width: scriptWidth, doc: """
            /// The script codes in the data, sorted. There are `scriptWidth` bytes in each row.
            """)

        out += widthConstant("languagePrefixRowStartWidth", languagePrefixRowStartWidth, of: "languagePrefixRowStarts")
        out += septetTable("languagePrefixRowStarts", languagePrefixRowStarts, width: languagePrefixRowStartWidth, doc: """
            /// Row `p` of this table is the first row of the block for prefix `p` in `languageRows`, where `p` = language code / 27.
            /// For example, the rows for languages with prefix "es" (encoded as number \(es)) start at `languagePrefixRowStarts[\(es)/27]` (== \(languagePrefixRowStarts[Int(es / 27)])), and end before `languagePrefixRowStarts[\(es)/27 + 1]` (== \(languagePrefixRowStarts[Int(es / 27) + 1])).
            """)

        out += widthConstant("languageRowWidth", languageRowWidth, of: "languageRows")
        out += septetTable("languageRows", languageRows, width: languageRowWidth, doc: """
            /// Language codes, sorted.
            """)

        out += widthConstant("languageScriptRegionWidth", languageScriptRegionWidth, of: "languageScriptRegions")
        out += septetTable("languageScriptRegions", scriptRegions.map { UInt64(scripts.firstIndex(of: $0 >> 32)!) << 8 | UInt64(regions.firstIndex(of: $0 & 0xFFFF_FFFF)!) }, width: languageScriptRegionWidth, doc: """
            /// The likely script and region of the languages in `languageRows`, sorted, each script and region once.
            """)

        // Write each identifier and its likely subtags next to each other, so that there are 2 * otherIdentifierWidth bytes in each row.
        out += "    /// The number of bytes of the identifier, and of its likely subtags, in each row of `otherRows`.\n    internal static let otherIdentifierWidth = \(otherIdentifierWidth)\n\n"
        out += widthConstant("otherRowWidth", 2 * otherIdentifierWidth, of: "otherRows")
        out += septetTable("otherRows", otherRows.flatMap { [$0.from, $0.to] }, width: otherIdentifierWidth, valuesPerRow: 2, doc: """
            /// The identifiers that are not in `languageRows`, sorted, each followed by its likely subtags.
            """)

        out += "}\n"
        try out.write(toFile: options.outputSwiftPath, atomically: true, encoding: .utf8)
        let byteCount = regions.count * 2 + scripts.count * 3 + languagePrefixRowStarts.count * 2 + languageRows.count * 2 + scriptRegions.count * 3 + otherRows.count * 10
        print("  languages: \(languages.count), scripts and regions: \(scriptRegions.count), other rows: \(otherRows.count), table bytes: \(byteCount)", to: &standardError)
    }
}
