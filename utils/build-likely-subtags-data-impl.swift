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

// Reads LikelySubtagsData.json and writes the likely subtags Swift arrays.
//
// Environment:
//   - INPUT        : the directory with LikelySubtagsData.json
//   - OUTPUT_SWIFT : path to write the Swift arrays
//
// The arrays have every identifier in LikelySubtagsData.json. The tool doesn't read LOCALES or FALLBACK.
//
// `LocaleSubtags.likelySubtagsInData` (LikelySubtagsLookup.swift) reads the arrays that this tool writes. Change the 2 files together.

import Foundation

/// The language, script and region of an identifier such as "und_419". A part of 4 letters is a script, and any other part after the language is a region.
struct Subtags: Hashable {
    var language: String
    var script: String?
    var region: String?

    init(_ identifier: String) {
        let parts = identifier.split(separator: "_", omittingEmptySubsequences: false).map(String.init)
        language = parts[0]
        for part in parts.dropFirst() {
            if part.utf8.count == 4 { script = part } else { region = part }
        }
    }
}

/// Returns `text` padded with spaces to `width` bytes.
func padded(_ text: String, _ width: Int) -> String {
    precondition(text.utf8.count <= width, "\(text) is longer than \(width) bytes")
    return text + String(repeating: " ", count: width - text.utf8.count)
}

/// Returns the declaration of `fields` as one `StaticString` of fixed-width fields, after the doc comment `doc`.
func textTable(_ name: String, _ fields: [String], width: Int, doc: String) -> String {
    let body = fields.map { padded($0, width) }.joined()
    let fieldsPerLine = max(1, 96 / width)
    var lines: [String] = []
    var start = body.startIndex
    while start < body.endIndex {
        let end = body.index(start, offsetBy: fieldsPerLine * width, limitedBy: body.endIndex) ?? body.endIndex
        lines.append(String(body[start..<end]))
        start = end
    }
    var out = doc.split(separator: "\n").map { "    \($0)\n" }.joined()
    out += "    internal static let \(name): StaticString = \"\"\"\n"
    return out + "        " + lines.joined(separator: "\\\n        ") + "\n        \"\"\"\n\n"
}

/// Returns the declaration of `values` as an `InlineArray` of `type`, after the doc comment `doc`.
func inlineArray(_ name: String, _ values: [Int], type: String, doc: String) -> String {
    let limit = type == "UInt8" ? Int(UInt8.max) : Int(UInt16.max)
    precondition(values.allSatisfy { $0 >= 0 && $0 <= limit }, "\(name) has a value that doesn't fit in \(type)")
    var out = doc.split(separator: "\n").map { "    \($0)\n" }.joined()
    out += "    internal static let \(name): InlineArray<\(values.count), \(type)> = [\n"
    for start in stride(from: 0, to: values.count, by: 16) {
        out += "        " + values[start..<min(start + 16, values.count)].map(String.init).joined(separator: ", ") + ",\n"
    }
    return out + "    ]\n\n"
}

/// Returns the index of the 2-letter prefix of `language` in `languagePrefixStartIndices`.
func prefixIndex(_ language: String) -> Int {
    let bytes = Array(language.utf8)
    return Int(bytes[0] - UInt8(ascii: "a")) * 26 + Int(bytes[1] - UInt8(ascii: "a"))
}

@main
struct BuildLikelySubtagsData {
    static func main() throws {
        let options = readOptions()
        let directory = URL(fileURLWithPath: options.inputPath, isDirectory: true)
        let data = try JSONDecoder().decode(LikelySubtagsDataSchema.self, from: Data(contentsOf: directory.appendingPathComponent("LikelySubtagsData.json")))

        // Split the identifiers: a language alone, other than "und", keeps its language, so only its script and region are stored.
        var pairsByLanguage: [String: Subtags] = [:]
        var others: [(key: Subtags, value: Subtags)] = []
        for (keyString, valueString) in data.likelySubtags {
            let key = Subtags(keyString)
            let value = Subtags(valueString)
            precondition(value.script != nil && value.region != nil, "incomplete likely subtags \(keyString) -> \(valueString)")
            if key.script == nil, key.region == nil, key.language != "und" {
                precondition(key.language == value.language, "language changes in \(keyString) -> \(valueString)")
                pairsByLanguage[key.language] = value
            } else {
                others.append((key, value))
            }
        }

        // The languages, scripts and regions: each one in the data, once, sorted by its bytes.
        let allSubtags = data.likelySubtags.flatMap { [Subtags($0.key), Subtags($0.value)] }
        let languages = Set(allSubtags.map { $0.language }).sorted { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }
        let scripts = Set(allSubtags.compactMap { $0.script }).sorted { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }
        let regions = Set(allSubtags.compactMap { $0.region }).sorted { Array(padded($0, 3).utf8).lexicographicallyPrecedes(Array(padded($1, 3).utf8)) }
        precondition(languages.allSatisfy { (2...3).contains($0.utf8.count) && $0.utf8.allSatisfy { $0 >= UInt8(ascii: "a") && $0 <= UInt8(ascii: "z") } }, "a language that isn't 2 or 3 lowercase letters")
        let noScriptOrRegion = Int(UInt8.max)
        precondition(scripts.count < noScriptOrRegion && regions.count < noScriptOrRegion, "a script or region index must be below `noScript` and `noRegion`")
        precondition(languages.count < Int(UInt16.max), "a language index must fit in a UInt16 below `noPair`")
        let languageIndex = Dictionary(uniqueKeysWithValues: languages.enumerated().map { ($1, $0) })
        let scriptIndex = Dictionary(uniqueKeysWithValues: scripts.enumerated().map { ($1, $0) })
        let regionIndex = Dictionary(uniqueKeysWithValues: regions.enumerated().map { ($1, $0) })

        // The index of the first language of each 2-letter prefix, and one more element for the end.
        var languagePrefixStartIndices: [Int] = []
        var index = 0
        for prefix in 0...(26 * 26) {
            while index < languages.count && prefixIndex(languages[index]) < prefix {
                index += 1
            }
            languagePrefixStartIndices.append(index)
        }

        // The script and region pairs of the languages alone, each once.
        let pairs = Set(pairsByLanguage.values.map { [$0.script!, $0.region!] }).sorted { ($0[0], padded($0[1], 3)) < ($1[0], padded($1[1], 3)) }
        let pairIndex = Dictionary(uniqueKeysWithValues: pairs.enumerated().map { ($1, $0) })
        let noPair = Int(UInt16.max)
        let pairIndices = languages.map { language in pairsByLanguage[language].map { pairIndex[[$0.script!, $0.region!]]! } ?? noPair }

        // The other keys, sorted by the indices of their language, script and region. `noScriptOrRegion` means no script or no region.
        func keyIndices(_ subtags: Subtags) -> [Int] {
            [languageIndex[subtags.language]!, subtags.script.map { scriptIndex[$0]! } ?? noScriptOrRegion, subtags.region.map { regionIndex[$0]! } ?? noScriptOrRegion]
        }
        let otherKeys = others.sorted { keyIndices($0.key).lexicographicallyPrecedes(keyIndices($1.key)) }
        precondition(Set(otherKeys.map { keyIndices($0.key) }).count == otherKeys.count, "duplicate identifiers")

        // Compute the numbers in the lookup examples from the arrays.
        let es = languageIndex["es"]!
        let esPair = pairIndices[es]
        let fil = languageIndex["fil"]!
        let filPair = pairIndices[fil]
        let undRegion = Subtags("und_419")
        let undRegionIndex = otherKeys.firstIndex { $0.key == undRegion }!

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

        /// The likely subtags of CLDR's likelySubtags.xml. `LocaleSubtags.likelySubtagsInData` in LikelySubtagsLookup.swift reads these arrays.
        ///
        /// ## Languages, scripts and regions
        ///
        /// Each language, script and region in the data is stored once, as text, sorted. The other arrays refer to a subtag by its index.
        ///
        ///     Subtags    Stored in                                             Example
        ///     languages  `languagePrefixStartIndices`, `languageThirdLetters`  the language at index \(es) is "es", see explanations below
        ///     scripts    `scripts`, 4 bytes each                               scripts[\(scriptIndex["Latn"]!)] == "Latn"
        ///     regions    `regions`, 3 bytes each, padded with a space          regions[\(regionIndex["ES"]!)] == "ES ", regions[\(regionIndex["419"]!)] == "419"
        ///
        /// `languagePrefixStartIndices` and `languageThirdLetters` store every language in the data sorted by its letters: "aa", "aaa", "aab", and so on.
        /// `languagePrefixStartIndices[p]` is the index of the first language whose first two letters are the prefix `p`, where `p = (first letter - "a") * 26 + (second letter - "a")`.
        /// The languages with the prefix `p` are at the indices `languagePrefixStartIndices[p] ..< languagePrefixStartIndices[p + 1]`.
        /// `languageThirdLetters[i]` is the third letter of the language at index `i`, or a space if the language has 2 letters.
        ///
        /// ## Likely subtags of a language
        ///
        /// The likely subtags of a language code, besides "und", always starts with the same language code.
        /// `pairIndices` has the index of its script and region in `pairScripts` and `pairRegions`.
        /// For example, to look up the likely subtags of "es":
        ///
        ///     prefix    = 4 * 26 + 18                      // the index of the prefix "es" in `languagePrefixStartIndices`: 4 * 26 + 18 == \(prefixIndex("es"))
        ///     index     = the index in languagePrefixStartIndices[prefix] ..< languagePrefixStartIndices[prefix + 1] whose third letter is " "  // \(languagePrefixStartIndices[prefixIndex("es")]) ..< \(languagePrefixStartIndices[prefixIndex("es") + 1]); index \(es) has " "
        ///     pairIndex = pairIndices[index]               // pairIndices[\(es)] == \(esPair)
        ///     script    = scripts[pairScripts[pairIndex]]  // pairScripts[\(esPair)] == \(scriptIndex[pairs[esPair][0]]!), scripts[\(scriptIndex[pairs[esPair][0]]!)] == "\(pairs[esPair][0])"
        ///     region    = regions[pairRegions[pairIndex]]  // pairRegions[\(esPair)] == \(regionIndex[pairs[esPair][1]]!), regions[\(regionIndex[pairs[esPair][1]]!)] == "\(pairs[esPair][1])"
        ///
        /// The likely subtags of "es" are "es_Latn_ES".
        ///
        /// A language of 3 letters, such as "fil", is at the index in its prefix whose third letter is its own third letter:
        ///
        ///     prefix    = 5 * 26 + 8                       // the index of the prefix "fi" in `languagePrefixStartIndices`: 5 * 26 + 8 == \(prefixIndex("fil"))
        ///     index     = the index in languagePrefixStartIndices[prefix] ..< languagePrefixStartIndices[prefix + 1] whose third letter is "l"  // \(languagePrefixStartIndices[prefixIndex("fil")]) ..< \(languagePrefixStartIndices[prefixIndex("fil") + 1]); index \(fil) has "l", so index == \(fil)
        ///     pairIndex = pairIndices[index]               // pairIndices[\(fil)] == \(filPair)
        ///     script    = scripts[pairScripts[pairIndex]]  // pairScripts[\(filPair)] == \(scriptIndex[pairs[filPair][0]]!), scripts[\(scriptIndex[pairs[filPair][0]]!)] == "\(pairs[filPair][0])"
        ///     region    = regions[pairRegions[pairIndex]]  // pairRegions[\(filPair)] == \(regionIndex[pairs[filPair][1]]!), regions[\(regionIndex[pairs[filPair][1]]!)] == "\(pairs[filPair][1])"
        ///
        /// The likely subtags of "fil" are "fil_Latn_PH". If there is no language with the third letter, there are no likely subtags for the language in the data.
        ///
        /// ## Likely subtags of identifiers with a script or a region, or "und"
        ///
        /// For the identifiers with a script or a region, or "und", we store them in `keyLanguages`, `keyScripts`, `keyRegions`, `valueLanguages`, `valueScripts` and `valueRegions`. At each index `i`:
        /// - `keyLanguages[i]`, `keyScripts[i]` and `keyRegions[i]` are the indices of the language, script and region of one identifier.
        /// - `valueLanguages[i]`, `valueScripts[i]` and `valueRegions[i]` are the indices of the language, script and region of its likely subtags.
        ///
        /// For example, to look up the likely subtags of "und_419":
        ///
        ///     prefix   = 20 * 26 + 13                                         // "un", \(prefixIndex("und"))
        ///     language = the index in languagePrefixStartIndices[prefix] ..< languagePrefixStartIndices[prefix + 1] whose third letter is "d"  // \(languageIndex["und"]!)
        ///     script   = `noScript` (\(noScriptOrRegion))                                     // noScript == \(noScriptOrRegion)
        ///     region   = the index of "419" in `regions`                      // regions[\(regionIndex["419"]!)] == "419", so `region` == \(regionIndex["419"]!)
        ///     i        = the i that satisfies `keyLanguages[i] == language && keyScripts[i] == script && keyRegions[i] == region`  // i == \(undRegionIndex)
        ///     likely language = valueLanguages[i]                             // valueLanguages[\(undRegionIndex)] == \(languageIndex[otherKeys[undRegionIndex].value.language]!), "\(otherKeys[undRegionIndex].value.language)"
        ///     likely script   = scripts[valueScripts[i]]                      // valueScripts[\(undRegionIndex)] == \(scriptIndex[otherKeys[undRegionIndex].value.script!]!), scripts[\(scriptIndex[otherKeys[undRegionIndex].value.script!]!)] == "\(otherKeys[undRegionIndex].value.script!)"
        ///     likely region   = regions[valueRegions[i]]                      // valueRegions[\(undRegionIndex)] == \(regionIndex[otherKeys[undRegionIndex].value.region!]!), regions[\(regionIndex[otherKeys[undRegionIndex].value.region!]!)] == "\(otherKeys[undRegionIndex].value.region!)"
        ///
        /// The likely subtags of "und_419" are "\(otherKeys[undRegionIndex].value.language)_\(otherKeys[undRegionIndex].value.script!)_\(otherKeys[undRegionIndex].value.region!)".
        enum _LikelySubtagsData {

        """

        out += textTable("scripts", scripts, width: 4, doc: "/// All unique scripts in the data, sorted. A script takes 4 bytes.")
        out += textTable("regions", regions, width: 3, doc: "/// All unique regions in the data, sorted. A region takes 3 bytes, padded with a space.")
        out += inlineArray("languagePrefixStartIndices", languagePrefixStartIndices, type: "UInt16", doc: """
            /// The index of the first language of each 2-letter prefix, `(first letter - "a") * 26 + (second letter - "a")`.
            /// The languages with the prefix `p` are at `languagePrefixStartIndices[p] ..< languagePrefixStartIndices[p + 1]`. The last element is the number of languages.
            """)
        out += textTable("languageThirdLetters", languages.map { $0.utf8.count == 3 ? String($0.suffix(1)) : " " }, width: 1, doc: "/// The third letter of each language, or a space.")
        out += inlineArray("pairIndices", pairIndices, type: "UInt16", doc: """
            /// The index in `pairScripts` and `pairRegions` of the likely script and region of each language, or `noPair`.
            """)
        out += "    /// The element of `pairIndices` for a language without a likely script and region of its own, such as \"und\".\n    internal static let noPair: UInt16 = \(noPair)\n\n"
        out += inlineArray("pairScripts", pairs.map { scriptIndex[$0[0]]! }, type: "UInt8", doc: "/// The script index of each likely script and region of a language.")
        out += inlineArray("pairRegions", pairs.map { regionIndex[$0[1]]! }, type: "UInt8", doc: "/// The region index of each likely script and region of a language.")
        out += inlineArray("keyLanguages", otherKeys.map { keyIndices($0.key)[0] }, type: "UInt16", doc: "/// The language index of each key.")
        out += inlineArray("keyScripts", otherKeys.map { keyIndices($0.key)[1] }, type: "UInt8", doc: "/// The script index of each key, or `noScript`.")
        out += inlineArray("keyRegions", otherKeys.map { keyIndices($0.key)[2] }, type: "UInt8", doc: "/// The region index of each key, or `noRegion`.")
        out += "    /// The element of `keyScripts` for an identifier without a script.\n    internal static let noScript: UInt8 = \(noScriptOrRegion)\n\n"
        out += "    /// The element of `keyRegions` for an identifier without a region.\n    internal static let noRegion: UInt8 = \(noScriptOrRegion)\n\n"
        out += inlineArray("valueLanguages", otherKeys.map { languageIndex[$0.value.language]! }, type: "UInt16", doc: "/// The language index of the likely subtags of each key.")
        out += inlineArray("valueScripts", otherKeys.map { scriptIndex[$0.value.script!]! }, type: "UInt8", doc: "/// The script index of the likely subtags of each key.")
        out += inlineArray("valueRegions", otherKeys.map { regionIndex[$0.value.region!]! }, type: "UInt8", doc: "/// The region index of the likely subtags of each key.")
        out += "}\n"
        try out.write(toFile: options.outputSwiftPath, atomically: true, encoding: .utf8)
        let byteCount = scripts.count * 4 + regions.count * 3 + languagePrefixStartIndices.count * 2 + languages.count * 3 + pairs.count * 2 + otherKeys.count * 8
        print("  languages: \(languages.count), scripts: \(scripts.count), regions: \(regions.count), pairs: \(pairs.count), other keys: \(otherKeys.count), bytes: \(byteCount)", to: &standardError)
    }
}
