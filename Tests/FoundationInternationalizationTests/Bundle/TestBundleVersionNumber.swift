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

@Suite("Bundle Swift version number")
private struct BundleSwiftVersionNumberTests {
    /// The packed form is `major1 << 28 | major2 << 24 | minor1 << 20 | minor2 << 16 | stage << 8 | build`, with the stages `d` = 0x20, `a` = 0x40, `b` = 0x60 and `f` = 0x80, which is the default.
    @Test(arguments: [
        // Versions with a different number of parts
        ("0", 0x0000_8000 as UInt32),
        ("1", 0x0100_8000),
        ("1.2", 0x0120_8000),
        ("1.2.3", 0x0123_8000),
        ("99", 0x9900_8000),
        ("10.0b5", 0x1000_6005),
        ("12.3.4", 0x1234_8000),
        (".5", 0x0050_8000),
        (".", 0x0000_8000),
        // A trailing dot is accepted
        ("1.", 0x0100_8000),
        ("1.2.", 0x0120_8000),
        // Stages and builds
        ("1.0b2", 0x0100_6002),
        ("1.0d1", 0x0100_2001),
        ("1.0a10", 0x0100_400A),
        ("1.2.3f4", 0x0123_8004),
        ("1.2.3d", 0x0123_2000),
        ("1.0b", 0x0100_6000),
        ("1.0f000", 0x0100_8000),
        ("1.0f255", 0x0100_80FF),
        ("1.2.3b255", 0x0123_60FF),
        ("12.3.4b123", 0x1234_607B),
        // A stage letter can come first
        ("d", 0x0000_2000),
        ("a", 0x0000_4000),
        ("b1", 0x0000_6001),
        ("f", 0x0000_8000),
        // Not valid
        ("", 0),
        ("x", 0),
        ("-1", 0),
        (" 1", 0),
        ("1 ", 0),
        ("..", 0),
        ("1..2", 0),
        ("1.0x", 0),
        ("1.0bb", 0),
        ("1.2.3.4", 0),
        ("123", 0),
        ("1234567890", 0),
        // The build number has to be 255 or less, and have three digits at most
        ("1.0f256", 0),
        ("1.0f1000", 0),
        ("1.2.3b4567", 0),
        // Longer than ten characters
        ("12.3.4b1234", 0),
        ("12345678901", 0),
        // A character that is not ASCII makes the version not valid, including a digit of another script
        ("\u{E9}", 0),
        ("1.0\u{E9}", 0),
        ("1.\u{FF11}", 0),
        ("1.0b\u{1F600}", 0),
        ("\u{E9}\u{E9}\u{E9}\u{E9}\u{E9}\u{E9}", 0),
    ])
    func versionNumber(string: String, expected: UInt32) {
        #expect(InfoDictionary.versionNumber(from: string) == expected)
    }

    @Test func processInfoDictionary_numericVersionTypes() {
        func process(_ input: [String : any Sendable]) -> [String : any Sendable] {
            InfoDictionary.processInfoDictionary(input, treatAsCompatibleApp: false)
        }

        // A string is converted
        #expect(process(["CFBundleNumericVersion": "1.2"])["CFBundleNumericVersion"] as? UInt32 == 0x0120_8000)
        #expect(process(["CFBundleVersion": "1.2"])["CFBundleNumericVersion"] as? UInt32 == 0x0120_8000)
        // A number is kept
        #expect(process(["CFBundleNumericVersion": 5 as Int])["CFBundleNumericVersion"] as? Int == 5)
        // A Boolean is not a number, so the key is removed
        #expect(process(["CFBundleNumericVersion": true])["CFBundleNumericVersion"] == nil)
        #expect(process(["CFBundleNumericVersion": false])["CFBundleNumericVersion"] == nil)
        // Other types are removed as well
        #expect(process(["CFBundleNumericVersion": [1, 2] as [Int]])["CFBundleNumericVersion"] == nil)
    }
}
