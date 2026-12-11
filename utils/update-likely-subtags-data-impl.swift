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

// Reads common/supplemental/likelySubtags.xml from the CLDR root in CLDR_PATH, and writes the likely subtags JSON to standard output.

import Foundation

@main
struct UpdateLikelySubtagsData {
    static func main() throws {
        guard let cldrPath = ProcessInfo.processInfo.environment["CLDR_PATH"] else {
            print("error: CLDR_PATH is not set", to: &standardError)
            exit(1)
        }
        let cldrURL = URL(fileURLWithPath: cldrPath, isDirectory: true)
        let likelySubtags = try loadLikelySubtags(supplementalURL: cldrURL.appendingPathComponent("common/supplemental/likelySubtags.xml"))

        // Check known values, to catch a reader that reads the data wrongly.
        precondition(likelySubtags["en"] == "en_Latn_US" && likelySubtags["und"] == "en_Latn_US" && likelySubtags["und_Arab_AF"] == "fa_Arab_AF", "unexpected likely subtags")

        print("  \(likelySubtags.count) likely subtags", to: &standardError)
        try writeJSON(LikelySubtagsDataSchema(cldrVersion: detectCLDRVersion(cldrURL), likelySubtags: likelySubtags))
    }
}
