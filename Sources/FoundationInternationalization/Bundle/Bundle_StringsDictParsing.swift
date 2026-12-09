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

// Reads a `.stringsdict` property list into a `StringsDict` with the `IterativeParsingDriver`. The sinks here build `StringsDictValue`s, which are the only kinds of value that a stringsdict can have: strings, integers, arrays and dictionaries. Any other kind of value, at any depth in the part of the file that is read, is an error.

// MARK: - Errors

enum StringsDictError: Error {
    /// A value in the stringsdict is not of a kind that the rule for its key can use.
    case invalidValue(String)
}

// MARK: - Entry point

extension StringsDict {
    /// Read the stringsdict property list in `data`, which is a binary, XML or old-style text property list whose top-level value is a dictionary. A text property list can be in any of the encodings that `PropertyListDecoder` accepts.
    ///
    /// - Parameter keys: The top-level keys to read, each matched exactly, or nil to read all of them. Values of other keys are not read, so they cannot cause an error.
    init(propertyList data: Data, keys: Set<String>?) throws {
        try self.init(contents: try Self.topLevelContents(in: data, keys: keys))
    }

    /// Read the dictionary at `objectIndex` of a binary property list, which is the table of one language in a loctable. Only that dictionary is read, and nothing else in the file.
    ///
    /// - Parameter keys: The keys of the dictionary to read, each matched exactly, or nil to read all of them.
    init(binaryTableAt objectIndex: ValidatedBPlistObjectIndex, metadata: BPlistMetadata, in data: Data, keys: Set<String>?) throws {
        let contents: StringsDictContents
        if let keys {
            contents = try parseBinaryPropertyList(data, metadata: metadata, objectIndex: objectIndex, makeSink: { BPlistStringsDictSink() }, filter: PropertyListKeyPathFilter(exactTopLevelKeys: keys))
        } else {
            contents = try parseBinaryPropertyList(data, metadata: metadata, objectIndex: objectIndex, makeSink: { BPlistStringsDictSink() }, filter: NullFilter())
        }
        try self.init(contents: contents)
    }

    /// - Parameter contents: The strings, and the values to read as rules, by the key that they are for.
    private init(contents: StringsDictContents) throws {
        var rules: [String : LocalizedStringType] = [:]
        rules.reserveCapacity(contents.others.count)
        for (key, value) in contents.others {
            // Read the whole set of rules, because the top level value is needed for many of the types of rules. For example, NSStringLocalizedFormatKey has a value which refers to other values in this dictionary.
            let parsed = try Rules(stringsDictValue: value)
            if let unresolved = parsed.unresolvedRule {
                rules[key] = .unresolved(unresolved)
            } else {
                rules[key] = .rules(parsed)
            }
        }
        self.init(strings: contents.strings, rules: rules)
    }

    private static func topLevelContents(in data: Data, keys: Set<String>?) throws -> StringsDictContents {
        // Detects the format, and converts the encoding of a text property list. A stringsdict can be in UTF-16, for example.
        try PropertyListFormatDetection.detectFormat(for: data, binaryPlist: {
            // A binary property list has no text encoding, so the parser reads the original bytes.
            if let keys {
                return try parseBinary(data, filter: PropertyListKeyPathFilter(exactTopLevelKeys: keys))
            } else {
                return try parseBinary(data, filter: NullFilter())
            }
        }, xml: { bytes in
            if let keys {
                return try parseXML(bytes, filter: PropertyListKeyPathFilter(exactTopLevelKeys: keys))
            } else {
                return try parseXML(bytes, filter: NullFilter())
            }
        }, openstep: { utf16View in
            // The old-style text format has no parser that works on events, so this reads the whole file and keeps the keys that were asked for.
            guard case .dictionary(let dictionary) = try __ParseOldStylePropertyList(utf16: utf16View) else {
                throw PropertyListValueError.topLevelValueIsNotADictionary
            }
            var result = StringsDictContents()
            for (key, value) in dictionary where keys?.contains(key) ?? true {
                switch try StringsDictValue(openStepValue: value) {
                case .string(let string):
                    result.strings[key] = string
                case let other:
                    result.others[key] = other
                }
            }
            return result
        })
    }

    private static func parseBinary<Filter: ParseEventFilter & ~Copyable>(_ data: Data, filter: consuming Filter) throws -> StringsDictContents {
        // The format detection has already ruled out that the bytes are not a binary property list. The header and trailer can still be invalid, and then this throws.
        try parseBinaryPropertyList(data, makeSink: { BPlistStringsDictSink() }, filter: filter)
    }

    private static func parseXML<Filter: ParseEventFilter & ~Copyable>(_ bytes: RawSpan, filter: consuming Filter) throws -> StringsDictContents {
        try parseXMLPropertyList(bytes, makeSink: { XMLPlistStringsDictSink() }, filter: filter)
    }
}

extension StringsDictValue {
    /// A value from the old-style text format, which has only strings, data, arrays and dictionaries. Data is not a kind of value that a stringsdict has.
    fileprivate init(openStepValue value: OpenStepPlistValue) throws {
        switch value {
        case .string(let string):
            self = .string(string)
        case .array(let array):
            self = .array(try array.map { try StringsDictValue(openStepValue: $0) })
        case .dictionary(let dictionary):
            self = .dictionary(try dictionary.mapValues { try StringsDictValue(openStepValue: $0) })
        case .data:
            throw PropertyListValueError.unsupportedValue("data")
        }
    }
}

// MARK: - StringsDictContents

/// The top-level entries of a stringsdict. A plain string is kept apart from any other value, which is read as a set of rules, so that the strings of a table that is all strings are in one dictionary the whole way from the parser to the cache.
struct StringsDictContents {
    var strings: [String : String] = [:]
    var others: [String : StringsDictValue] = [:]

    init() {}

    /// - Parameter keepFirst: Which value a key keeps if the dictionary has it more than once: the first one, or the last one.
    init(keys: borrowing Span<String>, values: borrowing Span<StringsDictValue>, keepFirst: Bool) {
        let count = values.count
        // Count the strings first, so that each dictionary gets exactly the space it needs. A table that is mostly rules would waste memory, and rehash while it grows, if one dictionary was sized for every entry and the other for none.
        var stringCount = 0
        for index in 0 ..< count {
            if case .string = values[index] {
                stringCount += 1
            }
        }
        if stringCount > 0 {
            strings.reserveCapacity(stringCount)
        }
        if count - stringCount > 0 {
            others.reserveCapacity(count - stringCount)
        }
        for index in 0 ..< count {
            if case .string(let string) = values[index] {
                strings[keys[index]] = string
            } else {
                others[keys[index]] = values[index]
            }
        }

        // A key that was there more than once makes fewer entries than values, and a key can only be in both dictionaries if it was a string once and something else another time. Both are rare, so they are found by counting, and the table is made again the slow way.
        let hasDuplicates = strings.count + others.count != count || (!others.isEmpty && !strings.isEmpty && others.keys.contains { strings[$0] != nil })
        if hasDuplicates {
            let all = Dictionary<String, StringsDictValue>(copyingKeys: keys, values: values) { first, last in keepFirst ? first : last }
            strings = [:]
            others = [:]
            for (key, value) in all {
                if case .string(let string) = value {
                    strings[key] = string
                } else {
                    others[key] = value
                }
            }
        }
    }
}

// MARK: - BPlistStringsDictSink

/// Parse event sink that builds a dictionary of `StringsDictValue`s from a binary property list.
struct BPlistStringsDictSink: ParseEventSink, ~Copyable {
    typealias Vocabulary = BPlistVocabulary
    typealias KeyFragment = String
    typealias ValueFragment = StringsDictValue
    typealias Output = StringsDictContents

    /// How many containers are open. The one that closes when this is 0 is the top-level dictionary.
    var depth = 0
    var result: StringsDictContents?

    init() {}

    // MARK: Leaf events

    mutating func acceptScalar(_ scalar: borrowing BPlistScalar, cacheKey: Int?, into accumulator: inout ParseEventAccumulator<StringsDictValue>) throws {
        switch scalar {
        case .int(let value):
            guard let number = Int(exactly: value) else {
                throw PropertyListValueError.unsupportedValue("integer out of range")
            }
            accumulator.append(.number(number))
        case .uint(let value):
            // A binary property list stores an unsigned integer only when it does not fit in a signed one.
            guard let number = Int(exactly: value) else {
                throw PropertyListValueError.unsupportedValue("integer out of range")
            }
            accumulator.append(.number(number))
        case .asciiString(let bytes, _):
            accumulator.append(.string(try BPlistDictionarySink.string(fromASCII: bytes)))
        case .utf16String(let bytes, _):
            accumulator.append(.string(try BPlistDictionarySink.string(fromUTF16BE: bytes)))
        case .bool:
            throw PropertyListValueError.unsupportedValue("Boolean")
        case .real:
            throw PropertyListValueError.unsupportedValue("real number")
        case .date:
            throw PropertyListValueError.unsupportedValue("date")
        case .data:
            throw PropertyListValueError.unsupportedValue("data")
        case .uid:
            throw PropertyListValueError.unsupportedValue("UID")
        }
    }

    mutating func acceptKey(_ keyView: borrowing BPlistKeyView, into accumulator: inout ParseEventAccumulator<String>) throws {
        switch keyView {
        case .asciiString(let bytes, _):
            accumulator.append(try BPlistDictionarySink.string(fromASCII: bytes))
        case .utf16String(let bytes, _):
            accumulator.append(try BPlistDictionarySink.string(fromUTF16BE: bytes))
        }
    }

    mutating func acceptNull(cacheKey: Int?, into accumulator: inout ParseEventAccumulator<StringsDictValue>) throws {
        // A null is the string `$null` in both formats, as it is for the Info.plist reader.
        accumulator.append(.string("$null"))
    }

    mutating func acceptContainer(_ container: consuming StringsDictValue, into accumulator: inout ParseEventAccumulator<StringsDictValue>) throws {
        accumulator.append(container)
    }

    // MARK: Container events

    mutating func beginUnkeyedContainer(cacheKey: Int?) throws {
        depth += 1
    }

    mutating func beginKeyedContainer(cacheKey: Int?) throws {
        depth += 1
    }

    // MARK: Container finalize

    mutating func finalizeUnkeyedContainer(values: borrowing Span<StringsDictValue>, cacheKey: Int?) throws -> StringsDictValue {
        depth -= 1
        return .array(Array(copying: values))
    }

    mutating func finalizeUnkeyedContainer(values: borrowing Span<StringsDictValue>, cacheKey: Int?, kind: BPlistUnkeyedContainerKind) throws -> StringsDictValue {
        depth -= 1
        return switch kind {
        case .array:
            .array(Array(copying: values))
        case .set:
            throw PropertyListValueError.unsupportedValue("set")
        }
    }

    mutating func finalizeKeyedContainer(keys: borrowing Span<String>, values: borrowing Span<StringsDictValue>, cacheKey: Int?) throws -> StringsDictValue {
        depth -= 1
        if depth == 0 {
            // The top-level dictionary. The first value for a key wins, as it does when CoreFoundation reads a binary property list.
            result = StringsDictContents(keys: keys, values: values, keepFirst: true)
            return .dictionary([:])
        }
        return .dictionary(Dictionary<String, StringsDictValue>(copyingKeys: keys, values: values) { first, _ in first })
    }

    // MARK: Top-level

    mutating func acceptTopLevel(_ value: consuming StringsDictValue) throws {
        throw PropertyListValueError.topLevelValueIsNotADictionary
    }

    mutating func acceptTopLevelContainer(_ container: consuming StringsDictValue) throws {
        // The top-level dictionary was kept when it closed. Anything else, such as an array, has no result.
        guard result != nil else {
            throw PropertyListValueError.topLevelValueIsNotADictionary
        }
    }

    consuming func takeResult() throws -> StringsDictContents {
        guard let result else {
            throw PropertyListValueError.noTopLevelValue
        }
        return result
    }

    func releaseKeyFragment(_ fragment: consuming String) {}
    func releaseValueFragment(_ fragment: consuming StringsDictValue) {}
}

// MARK: - XMLPlistStringsDictSink

/// Parse event sink that builds a dictionary of `StringsDictValue`s from an XML property list.
struct XMLPlistStringsDictSink: ParseEventSink, ~Copyable {
    typealias Vocabulary = XMLPlistVocabulary
    typealias KeyFragment = String
    typealias ValueFragment = StringsDictValue
    typealias Output = StringsDictContents

    /// How many containers are open. The one that closes when this is 0 is the top-level dictionary.
    var depth = 0
    var result: StringsDictContents?

    init() {}

    // MARK: Leaf events

    mutating func acceptScalar(_ scalar: borrowing XMLPlistScalar, cacheKey: Int?, into accumulator: inout ParseEventAccumulator<StringsDictValue>) throws {
        switch scalar {
        case .string(let bytes, let hasEscapes, let source):
            accumulator.append(.string(try _decodeXMLString(from: bytes, isSimple: !hasEscapes, source: source)))
        case .integer(let bytes, let source):
            accumulator.append(.number(try decodeXMLInteger(from: bytes, source: source) as Int))
        case .bool:
            throw PropertyListValueError.unsupportedValue("Boolean")
        case .real:
            throw PropertyListValueError.unsupportedValue("real number")
        case .date:
            throw PropertyListValueError.unsupportedValue("date")
        case .data:
            throw PropertyListValueError.unsupportedValue("data")
        case .uid:
            throw PropertyListValueError.unsupportedValue("UID")
        }
    }

    mutating func acceptKey(_ keyView: borrowing XMLPlistKeyView, into accumulator: inout ParseEventAccumulator<String>) throws {
        accumulator.append(try _decodeXMLString(from: keyView.bytes, isSimple: !keyView.hasEscapes, source: keyView.source))
    }

    mutating func acceptNull(cacheKey: Int?, into accumulator: inout ParseEventAccumulator<StringsDictValue>) throws {
        // The parser reports the string `$null` as a null. It is a string in a stringsdict.
        accumulator.append(.string("$null"))
    }

    mutating func acceptContainer(_ container: consuming StringsDictValue, into accumulator: inout ParseEventAccumulator<StringsDictValue>) throws {
        accumulator.append(container)
    }

    // MARK: Container events

    mutating func beginUnkeyedContainer(cacheKey: Int?) throws {
        depth += 1
    }

    mutating func beginKeyedContainer(cacheKey: Int?) throws {
        depth += 1
    }

    // MARK: Container finalize

    mutating func finalizeUnkeyedContainer(values: borrowing Span<StringsDictValue>, cacheKey: Int?) throws -> StringsDictValue {
        depth -= 1
        return .array(Array(copying: values))
    }

    mutating func finalizeKeyedContainer(keys: borrowing Span<String>, values: borrowing Span<StringsDictValue>, cacheKey: Int?) throws -> StringsDictValue {
        depth -= 1
        if depth == 0 {
            // The top-level dictionary. The last value for a key wins, as it does when CoreFoundation reads an XML property list.
            result = StringsDictContents(keys: keys, values: values, keepFirst: false)
            return .dictionary([:])
        }
        return .dictionary(Dictionary<String, StringsDictValue>(copyingKeys: keys, values: values) { _, last in last })
    }

    // MARK: Top-level

    mutating func acceptTopLevel(_ value: consuming StringsDictValue) throws {
        throw PropertyListValueError.topLevelValueIsNotADictionary
    }

    mutating func acceptTopLevelContainer(_ container: consuming StringsDictValue) throws {
        // The top-level dictionary was kept when it closed. Anything else, such as an array, has no result.
        guard result != nil else {
            throw PropertyListValueError.topLevelValueIsNotADictionary
        }
    }

    consuming func takeResult() throws -> StringsDictContents {
        guard let result else {
            throw PropertyListValueError.noTopLevelValue
        }
        return result
    }

    func releaseKeyFragment(_ fragment: consuming String) {}
    func releaseValueFragment(_ fragment: consuming StringsDictValue) {}
}
