//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2022 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
//
//===----------------------------------------------------------------------===//

#if canImport(FoundationEssentials)
import FoundationEssentials
#endif

#if ICU

extension String {
    func _lowercased(with locale: Locale?) -> String {
        guard let casemap = ICU.CaseMap.caseMappingForLocale(locale?.identifier), let lowered = casemap.lowercase(self) else {
            return lowercased()
        }
        return lowered
    }

    func _capitalized(with locale: Locale?) -> String {
        guard let casemap = ICU.CaseMap.caseMappingForLocale(locale?.identifier) else {
            return capitalized
        }
        
        // Theoretically "." is a case-ignorable character, so the character after "." is not uppercased. This results in "D.c." for "D.C".
        // Handle this special case by splitting the string with "." and titlecasing each substring individually.
        var result = ""
        try! self[...]._enumerateComponents(separatedBy: ".", options: []) { substr, isLastComponent in
            result += casemap.titlecase(substr) ?? substr.capitalized
            if !isLastComponent {
                result += "."
            }
        }
        return result
    }

    // Turkish uppercasing adds its own dot to lowercase i. Skip one explicit dot in that context, even if a mark below the i comes first.
    private var turkishUppercaseInput: String {
        let scalars = unicodeScalars
        var result = ""
        var start = scalars.startIndex

        for dot in scalars.indices where scalars[dot] == "\u{0307}" {
            // A new base or another mark above ends the context for the dot.
            let preceding = scalars[..<dot].last { scalar in
                let combiningClass = scalar.properties.canonicalCombiningClass
                return combiningClass == .notReordered || combiningClass == .above
            }
            guard preceding == "i" else { continue }
            result.unicodeScalars.append(contentsOf: scalars[start..<dot])
            start = scalars.index(after: dot)
        }

        guard start != scalars.startIndex else { return self }
        result.unicodeScalars.append(contentsOf: scalars[start...])
        return result
    }

    func _uppercased(with locale: Locale?) -> String {
        guard let casemap = ICU.CaseMap.caseMappingForLocale(locale?.identifier) else {
            return uppercased()
        }
        return casemap.uppercase(casemap.languageCode == .turkish ? turkishUppercaseInput : self) ?? uppercased()
    }
}

#endif // ICU
