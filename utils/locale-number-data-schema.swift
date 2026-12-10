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

// Codable schema for LocaleNumberData.json, the intermediate form between CLDR XML (stage 1, utils/update-locale-data) and the Swift tables (stage 2, utils/build-locale-data). Both stages compile this file.

import Foundation


internal struct LocaleNumberDataSchema: Codable {
    /// Provenance, e.g. "CLDR 48".
    let generatedFrom: String
    let cldrVersion: String

    /// Numeric numbering systems: identifier → its ten digits, "0" through "9".
    let numberingSystems: [String: [String]]

    let numbersElements: [String]

    let numbersElementValues: [[String?]]

    let numbersElementValueIndexes: [String: Int]

    let symbolsElements: [String]

    let numberSystemSymbols: [[String?]]

    let decimalPatternFields: [String]

    let numberSystemDecimalPatterns: [[String?]]

    /// `latn`, then the numbering systems whose values differ from `latn` for some locale. Other numbering systems use the `latn` values.
    let numberSystemsWithValues: [String]

    let numberSystemSymbolRows: [[Int]]

    let numberSystemSymbolRowIndexes: [String: Int]

    let numberSystemDecimalPatternRows: [[Int]]

    let numberSystemDecimalPatternRowIndexes: [String: Int]

    /// CLDR <parentLocales> (the block without a `component` attribute).
    let parents: [String: String]

    /// Locale aliases, e.g. zh_HK → zh_Hant_HK.
    let aliases: [String: String]

    /// Languages, or languages and regions, whose default script isn't Latin, e.g. sr → Cyrl, az_RU → Cyrl.
    let defaultScripts: [String: String]

    /// Regions that are valid in an `rg` keyword, e.g. US.
    let validRegions: [String]
}

/// The `<numbers>` elements with one value per locale. (`native`, `traditional`, and `finance` come from `<otherNumberingSystems>`.)
internal let numbersElements = ["defaultNumberingSystem", "native", "traditional", "finance", "minimumGroupingDigits"]

/// The `<symbols>` elements that the number formatter uses, in the order specified in `common/dtd/ldml.dtd`.
internal let symbolsElements = ["decimal", "group", "percentSign", "plusSign", "minusSign", "exponential", "perMille", "infinity", "nan"]

/// The parts of the decimal pattern.
///
/// In a prefix or suffix, the bytes 1 to 4 stand for the minus sign, plus sign, percent sign, and per-mille sign.
internal let decimalPatternFields = ["primaryGroupingSize", "secondaryGroupingSize", "positivePrefix", "positiveSuffix", "negativePrefix", "negativeSuffix", "explicitPlusPrefix", "explicitPlusSuffix"]

/// The control characters in a stored prefix or suffix. Each one stands for the localized replacement of a special pattern character, such as `minusSign` for `-`. `LocaleNumberData.swift` has a copy of this enum.
internal enum LocalizedReplacementPlaceholder : UInt8, CaseIterable {
    case minusSign = 0x01, plusSign = 0x02, percentSign = 0x03, perMille = 0x04
}

internal let numberSystemFields = symbolsElements + decimalPatternFields
