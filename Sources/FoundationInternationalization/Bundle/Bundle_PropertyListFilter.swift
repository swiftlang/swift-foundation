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

#if canImport(FoundationEssentials)
import FoundationEssentials
#endif

/// Restricts a property list parse to a set of key paths.
///
/// Each key path is a list of components, one per container depth. A component is a dictionary key, an array index, `*` (everything at that depth), or a key with a trailing `*` (every key with that prefix). Everything below the last component of a path is included.
struct PropertyListKeyPathFilter: ParseEventFilter, ~Copyable {
    
    struct View: FilterView, ~Copyable, ~Escapable {
        let level: Ref<FilterLevel>
        let matchedCount: Int
        let isKeyed: Bool

        @_lifetime(borrow level)
        init(level: borrowing FilterLevel, matchedCount: Int, isKeyed: Bool) {
            self.level = Ref(level)
            self.matchedCount = matchedCount
            self.isKeyed = isKeyed
        }

        var state: FilterState {
            if level.value.matchAll {
                return .matchesAll
            }

            if isKeyed {
                // Prefixed keys can never be fully satisfied.
                if level.value.prefixKeys.count > 0 {
                    return .unsatisfied
                }

                // Satisfied once the required number of exact keys have been processed.
                let expected = level.value.exactKeys.count
                if expected > 0, matchedCount >= expected {
                    return .satisfied
                }
            } else {
                // Satisfied once the required number of array indices have been processed.
                let expected = level.value.arrayIndices.count
                if expected > 0, matchedCount >= expected {
                    return .satisfied
                }
            }

            return .unsatisfied
        }

        borrowing func matchesKey(_ bytes: borrowing Span<UInt8>, encoding: FilterKeyEncoding) -> Bool {
            for key in level.value.exactKeys where key.equals(bytes, encoding: encoding) { return true }
            for key in level.value.prefixKeys where key.isPrefix(of: bytes, encoding: encoding) { return true }
            return false
        }

        borrowing func nextArrayIndex() -> Int? {
            // A level can have no array indices (it was built only from dictionary keys). Then nothing in the array matches, and nil tells the source to stop.
            let indices = level.value.arrayIndices
            return matchedCount < indices.count ? indices[matchedCount] : nil
        }
    }
    
    // MARK: -
    
    /// A key to compare against. It keeps the parts of the key and compares them in place, in each of the encodings that a property list parser can hand to `matchesKey`, so it does not copy the bytes of the key.
    ///
    /// The key is the base key plus the optional suffixes that an Info.plist key can have, in the order `base-platform~product#specialCase`.
    struct FilterKey: Sendable, Hashable {
        let base: Substring
        let platformName: String?
        let productName: String?
        let specialCase: String?

        init(_ base: Substring, platformName: String? = nil, productName: String? = nil, specialCase: String? = nil) {
            self.base = base
            self.platformName = platformName
            self.productName = productName
            self.specialCase = specialCase
        }

        /// The length of the key in `candidate`'s encoding, in bytes.
        private func length(in encoding: FilterKeyEncoding) -> Int {
            var units = base.utf8.count
            switch encoding {
            case .ascii, .utf8:
                if let platformName { units += 1 + platformName.utf8.count }
                if let productName { units += 1 + productName.utf8.count }
                if let specialCase { units += 1 + specialCase.utf8.count }
                return units
            case .utf16BE:
                units = base.utf16.count
                if let platformName { units += 1 + platformName.utf16.count }
                if let productName { units += 1 + productName.utf16.count }
                if let specialCase { units += 1 + specialCase.utf16.count }
                return units * 2
            }
        }

        /// Compares the separator (if any) and `part` with the bytes of `candidate` at `offset`, and moves `offset` past them if they are equal.
        private static func consume(_ separator: UInt8?, _ part: some StringProtocol, from candidate: borrowing Span<UInt8>, at offset: inout Int, encoding: FilterKeyEncoding) -> Bool {
            switch encoding {
            case .ascii, .utf8:
                if let separator {
                    guard offset < candidate.count, candidate[offset] == separator else { return false }
                    offset += 1
                }
                for byte in part.utf8 {
                    guard offset < candidate.count, candidate[offset] == byte else { return false }
                    offset += 1
                }
            case .utf16BE:
                if let separator {
                    guard offset + 1 < candidate.count, candidate[offset] == 0, candidate[offset + 1] == separator else { return false }
                    offset += 2
                }
                for unit in part.utf16 {
                    guard offset + 1 < candidate.count,
                          candidate[offset] == UInt8(truncatingIfNeeded: unit >> 8),
                          candidate[offset + 1] == UInt8(truncatingIfNeeded: unit) else { return false }
                    offset += 2
                }
            }
            return true
        }

        /// True if the start of `candidate` is this key.
        private func matchesStart(of candidate: borrowing Span<UInt8>, encoding: FilterKeyEncoding) -> Bool {
            var offset = 0
            guard Self.consume(nil, base, from: candidate, at: &offset, encoding: encoding) else { return false }
            if let platformName, !Self.consume(UInt8(ascii: "-"), platformName, from: candidate, at: &offset, encoding: encoding) { return false }
            if let productName, !Self.consume(UInt8(ascii: "~"), productName, from: candidate, at: &offset, encoding: encoding) { return false }
            if let specialCase, !Self.consume(UInt8(ascii: "#"), specialCase, from: candidate, at: &offset, encoding: encoding) { return false }
            return true
        }

        func equals(_ candidate: borrowing Span<UInt8>, encoding: FilterKeyEncoding) -> Bool {
            // Most keys have a different length, so this avoids comparing their bytes
            guard candidate.count == length(in: encoding) else { return false }
            return matchesStart(of: candidate, encoding: encoding)
        }

        func isPrefix(of candidate: borrowing Span<UInt8>, encoding: FilterKeyEncoding) -> Bool {
            matchesStart(of: candidate, encoding: encoding)
        }
    }

    // MARK: - FilterLevel

    /// Pre-computed per-depth data for `PropertyListKeyPathFilter`. Owned by the enclosing filter's `levels` array; borrowed by `PropertyListKeyPathFilterView`.
    struct FilterLevel {
        /// Exact-match dictionary keys (no wildcard).
        let exactKeys: [FilterKey]
        /// Prefix-match dictionary keys. Any prefix at a level keeps its `state` at `.unsatisfied`, because arbitrary future keys could match.
        let prefixKeys: [FilterKey]
        /// Used for array filtering. Sorted ascending and deduplicated so that `arrayIndices[matchedCount]` returns strictly increasing values.
        let arrayIndices: [Int]
        /// True iff this level came from a pure `*` wildcard component.
        let matchAll: Bool

        /// A level that matches nothing.
        init() {
            exactKeys = []
            prefixKeys = []
            arrayIndices = []
            matchAll = false
        }

        init(exactKeys: [FilterKey], prefixKeys: [FilterKey], arrayIndices: [Int], matchAll: Bool) {
            self.exactKeys = exactKeys
            self.prefixKeys = prefixKeys
            self.arrayIndices = arrayIndices
            self.matchAll = matchAll
        }
    }

    // MARK: -
    
    var levels = UniqueArray<FilterLevel>()

    /// No levels means nothing is filtered at any depth.
    var rootLevel: Int? { levels.count > 0 ? 0 : nil }

    @inline(__always)
    borrowing func nextLevel(after parentLevel: Int?) -> Int? {
        // Once past depth, stay past depth: the whole subtree below is unfiltered.
        guard let parentLevel else { return nil }
        let next = parentLevel &+ 1
        return next < levels.count ? next : nil
    }

    borrowing func withFilterView<R: ~Copyable, E>(atLevel level: Int?, matchedCount: Int, isKeyed: Bool, _ body: (borrowing View) throws(E) -> R) throws(E) -> R {
        guard let level else {
            return try body(View(level: pastDepthLevel, matchedCount: matchedCount, isKeyed: isKeyed))
        }
        // The view borrows the level, so a copy is held for the duration of the call. Copying a level retains its arrays.
        let current = levels[level]
        return try body(View(level: current, matchedCount: matchedCount, isKeyed: isKeyed))
    }

    /// Shared constant filter level for when the recursion depth proceeds deeper than the filter's specifications.
    let pastDepthLevel = FilterLevel(exactKeys: [], prefixKeys: [], arrayIndices: [], matchAll: true)

    // MARK: Build

    /// Build a filter from key paths that are already split into components. A key path with no components is ignored.
    init(keyPaths: Set<InfoPlistKeyPath>) {
        let paths = keyPaths.filter { !$0.components.isEmpty }
        let maxDepth = paths.reduce(0) { max($0, $1.components.count) }

        guard maxDepth > 0 else {
            // Nothing was requested, so nothing matches.
            levels.append(FilterLevel())
            return
        }

        // Build levels root-first: levels[d] gets the union of every contributing path's d'th component, classified into the exact / prefix / `*` / index buckets.
        for depth in 0..<maxDepth {
            var seenExact = Set<FilterKey>()
            var seenPrefix = Set<Substring>()
            var seenIndex = Set<Int>()
            var exactKeys: [FilterKey] = []
            var prefixKeys: [FilterKey] = []
            var indices: [Int] = []
            var hasMatchAll = false

            for path in paths where path.components.count > depth {
                let component = path.components[depth]
                if component == "*" {
                    hasMatchAll = true
                } else if component.hasSuffix("*") {
                    let prefix = component.dropLast()
                    if seenPrefix.insert(prefix).inserted {
                        prefixKeys.append(FilterKey(prefix))
                    }
                } else {
                    // At the top level, the key in the file can have the platform, product and special case suffixes
                    let key = if depth == 0 {
                        FilterKey(component, platformName: path.platformName, productName: path.productName, specialCase: path.specialCase)
                    } else {
                        FilterKey(component)
                    }
                    
                    if seenExact.insert(key).inserted {
                        exactKeys.append(key)
                    }
                    if let index = Self.arrayIndexValue(of: component), seenIndex.insert(index).inserted {
                        indices.append(index)
                    }
                }
            }

            indices.sort()
            levels.append(FilterLevel(exactKeys: exactKeys, prefixKeys: prefixKeys, arrayIndices: indices, matchAll: hasMatchAll))
        }
    }

    /// A filter for reading only the given top-level keys, and everything below them. Unlike the key paths of an Info.plist, a key that is `*` or ends in `*` is not a wildcard here, and a key has no platform or product suffixes.
    init(exactTopLevelKeys keys: Set<String>) {
        levels.append(FilterLevel(exactKeys: keys.map { FilterKey(Substring($0)) }, prefixKeys: [], arrayIndices: [], matchAll: false))
    }

    /// A filter for reading only the top-level keys. The top level matches everything, and the level below it matches nothing, so each value that is a dictionary or array is read as an empty one.
    static var topLevelKeysOnly: PropertyListKeyPathFilter {
        var levels = UniqueArray<FilterLevel>(minimumCapacity: 2)
        levels.append(FilterLevel(exactKeys: [], prefixKeys: [], arrayIndices: [], matchAll: true))
        levels.append(FilterLevel())
        return Self(levels: levels)
    }
    
    private init(levels: consuming UniqueArray<FilterLevel>) {
        self.levels = levels
    }
    
    /// Interpret a filter key as a non-negative array index.
    ///
    /// This accepts the same permissive forms as `CFStringGetIntValue` (leading white space, a sign, and trailing junk after the digits), so that `"3xyz"` is `3`. The `"0"` check separates the literal `"0"` from junk that parses to zero.
    static func arrayIndexValue(of key: Substring) -> Int? {
        let value = permissiveInt32Value(of: key)
        if value > 0 && value != Int32.max { return Int(value) }
        if value == 0 && key == "0" { return 0 }
        return nil
    }

    /// The integer at the start of `string`, saturating at `Int32.max` and `Int32.min`. Returns 0 if there is none.
    private static func permissiveInt32Value(of string: Substring) -> Int32 {
        var iterator = string.utf8.makeIterator()
        var next = iterator.next()
        while let byte = next, byte == UInt8(ascii: " ") || (byte >= 0x09 && byte <= 0x0D) {
            next = iterator.next()
        }

        var negative = false
        if let byte = next, byte == UInt8(ascii: "-") || byte == UInt8(ascii: "+") {
            negative = byte == UInt8(ascii: "-")
            next = iterator.next()
        }

        var magnitude: Int64 = 0
        while let byte = next, byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9") {
            magnitude = magnitude * 10 + Int64(byte - UInt8(ascii: "0"))
            if magnitude > Int64(Int32.max) {
                return negative ? Int32.min : Int32.max
            }
            next = iterator.next()
        }
        return Int32(negative ? -magnitude : magnitude)
    }
}
