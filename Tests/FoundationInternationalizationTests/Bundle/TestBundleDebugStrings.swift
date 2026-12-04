// Copyright (c) 2026 Apple Inc. and the Swift project authors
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
@testable import Foundation
#elseif canImport(FoundationInternationalization)
@testable import FoundationEssentials
@testable import FoundationInternationalization
#endif // FOUNDATION_FRAMEWORK

@Suite("Bundle Swift debug strings")
private struct BundleSwiftDebugStringsTests {
    /// Strings made only of composed sequences, which are never changed.
    @Test(arguments: [
        "",
        "\u{301}",
        "\u{1F363}\u{1F370}\u{1F364}\u{1F354}",
        "\u{924}\u{94B}",
        "\u{1106}\u{1167}\u{11BC}\u{110B}\u{116A}\u{11BC}\u{1109}\u{1165}\u{11BC}",
        "a\u{306}e\u{301}i\u{335}o\u{308}u\u{303}"
    ])
    func accentuated_skipsComposedSequences(string: String) {
        #expect(string.debugAccentuated == string)
    }

    @Test(arguments: Array("!@#$%^&*() 0123456789./?';-=_+<>"))
    func accentuated_skipsSingletonCharacters(character: Character) {
        let string = String(character)
        #expect(string.debugAccentuated == string)
    }

    @Test(arguments: [
        ("nothingbutcharstobeaccented", "n\u{303}o\u{325}t\u{303}h\u{303}i\u{325}n\u{303}g\u{327}b\u{303}u\u{325}t\u{303}c\u{325}h\u{303}a\u{327}r\u{300}s\u{327}t\u{303}o\u{325}b\u{303}e\u{308}a\u{327}c\u{325}c\u{325}e\u{308}n\u{303}t\u{303}e\u{308}d\u{30A}"),
        ("Fancy string!", "F\u{30A}a\u{327}n\u{303}c\u{325}y\u{327} s\u{327}t\u{303}r\u{300}i\u{325}n\u{303}g\u{327}!"),
        ("Abcdefg 12345 !@#$% \u{E9}\u{E0}\u{E7}\u{FE} \u{1F363} end.", "A\u{308}b\u{303}c\u{325}d\u{30A}e\u{308}f\u{300}g\u{327} 12345 !@#$% \u{E9}\u{308}\u{E0}\u{303}\u{E7}\u{325}\u{FE}\u{303} \u{1F363} e\u{308}n\u{303}d\u{30A}."),
        ("\u{648}\u{627}\u{644}\u{627}\u{646} \u{623}\u{635}\u{628}\u{62D}\u{62A} \u{627}\u{644}\u{645}\u{646}\u{627}\u{647}\u{62C} \u{62E}\u{627}\u{644}\u{64A}\u{629} \u{645}\u{646} \u{643}\u{648}\u{643}\u{628} \u{628}\u{644}\u{648}\u{62A}\u{648} \u{641}\u{642}\u{62F} \u{627}\u{639}\u{62A}\u{628}\u{631}\u{648}\u{647} (\u{643}\u{648}\u{64A}\u{643}\u{628}) \u{644}\u{627} \u{643}\u{648}\u{643}\u{628}.", "\u{648}\u{300}\u{627}\u{325}\u{644}\u{303}\u{627}\u{325}\u{646}\u{30A} \u{623}\u{308}\u{635}\u{308}\u{628}\u{30A}\u{62D}\u{325}\u{62A}\u{300} \u{627}\u{325}\u{644}\u{303}\u{645}\u{325}\u{646}\u{30A}\u{627}\u{325}\u{647}\u{308}\u{62C}\u{303} \u{62E}\u{30A}\u{627}\u{325}\u{644}\u{303}\u{64A}\u{303}\u{629}\u{308} \u{645}\u{325}\u{646}\u{30A} \u{643}\u{327}\u{648}\u{300}\u{643}\u{327}\u{628}\u{30A} \u{628}\u{30A}\u{644}\u{303}\u{648}\u{300}\u{62A}\u{300}\u{648}\u{300} \u{641}\u{308}\u{642}\u{300}\u{62F}\u{308} \u{627}\u{325}\u{639}\u{325}\u{62A}\u{300}\u{628}\u{30A}\u{631}\u{327}\u{648}\u{300}\u{647}\u{308} (\u{643}\u{327}\u{648}\u{300}\u{64A}\u{303}\u{643}\u{327}\u{628}\u{30A}) \u{644}\u{303}\u{627}\u{325} \u{643}\u{327}\u{648}\u{300}\u{643}\u{327}\u{628}\u{30A}."),
        ("\u{915}\u{93E}\u{92F}\u{92A}\u{930}\u{91A}\u{94D}\u{92F}\u{93E} \u{92A}\u{91F}\u{94D}\u{91F}\u{94D}\u{92F}\u{93E}\u{924}\u{940}\u{932} \u{907}\u{924}\u{930} \u{938}\u{926}\u{938}\u{94D}\u{92F}\u{93E}\u{902}\u{92A}\u{94D}\u{930}\u{92E}\u{93E}\u{923}\u{947} \u{92A}\u{94D}\u{932}\u{942}\u{91F}\u{94B}", "\u{915}\u{93E}\u{92F}\u{308}\u{92A}\u{300}\u{930}\u{300}\u{91A}\u{94D}\u{92F}\u{93E} \u{92A}\u{300}\u{91F}\u{94D}\u{91F}\u{94D}\u{92F}\u{93E}\u{924}\u{940}\u{932}\u{303} \u{907}\u{327}\u{924}\u{300}\u{930}\u{300} \u{938}\u{303}\u{926}\u{303}\u{938}\u{94D}\u{92F}\u{93E}\u{902}\u{92A}\u{94D}\u{930}\u{92E}\u{93E}\u{923}\u{947} \u{92A}\u{94D}\u{932}\u{942}\u{91F}\u{94B}")
    ])
    func accentuated(string: String, expected: String) {
        #expect(string.debugAccentuated == expected)
    }

    @Test(arguments: [
        ("nothingbutcharstobetransformed", "\u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A}nothingbutcharstobetransformed\u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A}"),
        ("Fancy string!", "\u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A}Fancy \u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A} string!\u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A}"),
        ("Abcdefg 12345 !@#$% \u{E9}\u{E0}\u{E7}\u{FE} \u{1F363} end.", "\u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A}Abcdefg \u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A} 12345 \u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A} !@#$% \u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A} \u{E9}\u{E0}\u{E7}\u{FE} \u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A} \u{1F363} \u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A} end.\u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A}"),
        ("(\u{643}\u{648}\u{64A}\u{643}\u{628}) \u{644}\u{627} \u{643}\u{648}\u{643}\u{628}.", "\u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A}(\u{643}\u{648}\u{64A}\u{643}\u{628}) \u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A} \u{644}\u{627} \u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A} \u{643}\u{648}\u{643}\u{628}.\u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A}"),
        ("\u{915}\u{93E}\u{92F}\u{92A}\u{930}\u{91A}\u{94D}\u{92F}\u{93E} \u{92A}\u{91F}\u{94D}\u{91F}\u{94D}\u{92F}\u{93E}\u{924}\u{940}\u{932} \u{907}\u{924}\u{930} ", "\u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A}\u{915}\u{93E}\u{92F}\u{92A}\u{930}\u{91A}\u{94D}\u{92F}\u{93E} \u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A} \u{92A}\u{91F}\u{94D}\u{91F}\u{94D}\u{92F}\u{93E}\u{924}\u{940}\u{932} \u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A} \u{907}\u{924}\u{930} \u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A} \u{0921}\u{094D}\u{0921}\u{0942}\u{0E01}\u{0E36}\u{0E4A}")
    ])
    func tall(string: String, expected: String) {
        #expect(string.debugTall == expected)
    }

    @Test(arguments: [
        ("Double me!", "Double me! Double me!"),
        ("%@ string", "@ string %@ string")
    ])
    func doubled(string: String, expected: String) {
        // Format strings undergo transformation and doubling
        #expect(string.debugDoubled == expected)
    }

    @Test(arguments: [
        ("", "\u{202E}\u{202C}"),
        ("String without embedded directionality formatting overrides.", "\u{202E}String without embedded directionality formatting overrides.\u{202C}"),
    ])
    func rightToLeft(string: String, expected: String) {
        #expect(string.debugRightToLeft == expected)
    }

    @Test(arguments: [
        ("", "[#  #]"),
        ("Yet another fancy string!", "[# Yet another fancy string! #]"),
    ])
    func surrounded(string: String, expected: String) {
        #expect(string.debugSurrounded == expected)
    }
}
