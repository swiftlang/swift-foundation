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

// The Codable schema of LikelySubtagsData.json. utils/update-locale-data writes it from CLDR XML, and utils/build-locale-data reads it.

import Foundation

internal struct LikelySubtagsDataSchema: Codable {
    /// The CLDR version of the data.
    let cldrVersion: String

    /// Maps each identifier in CLDR's likelySubtags.xml to its likely subtags, for example "aa" to "aa_Latn_ET". The keys are the `from` attributes, and the values are the `to` attributes.
    let likelySubtags: [String: String]
}
