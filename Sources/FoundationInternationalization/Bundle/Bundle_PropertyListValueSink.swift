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

// Reads a property list into a dictionary of Swift values, with an optional restriction to a set of key paths.
//
// The values are `String`, `Int`, `UInt64` (above `Int.max`), `Double`, `Bool` (in the framework, all of the numbers and Booleans are `NSNumber`, as they are when CoreFoundation reads a property list), `Date`, `Data`, `[any Sendable]` and `[String : any Sendable]`. A property list that has a set or a keyed archiver UID inside the part that is read is an error.

// MARK: - Numbers

// When the framework reads a property list, every number and Boolean is an `NSNumber`, which casts to any number type that holds its value. The package has no `NSNumber`, so it keeps the Swift value.
#if FOUNDATION_FRAMEWORK
private func plistNumber(_ value: Bool) -> any Sendable { NSNumber(value: value) }
private func plistNumber(_ value: Int) -> any Sendable { NSNumber(value: value) }
private func plistNumber(_ value: UInt64) -> any Sendable { NSNumber(value: value) }
private func plistNumber(_ value: Double) -> any Sendable { NSNumber(value: value) }
#else
private func plistNumber<T: Sendable>(_ value: T) -> any Sendable { value }
#endif

// MARK: - Errors

enum PropertyListValueError: Error {
    case topLevelValueIsNotADictionary
    case noTopLevelValue
    case unsupportedValue(String)
    case invalidString
}

// MARK: - Entry point

extension InfoDictionary {
    /// Parse `data` as a binary or XML property list whose top-level value is a dictionary. Only the values at `keyPaths` are read, and the dictionaries and arrays above them. See `PropertyListKeyPathFilter` for what a key path can contain.
    static func parsePropertyListDictionary(_ data: Data, keyPaths: Set<InfoPlistKeyPath>) throws -> [String : any Sendable] {
        try parseDictionary(data) { PropertyListKeyPathFilter(keyPaths: keyPaths) }
    }
    
    /// Parse all of `data` as a binary or XML property list whose top-level value is a dictionary.
    static func parsePropertyListDictionary(_ data: Data) throws -> [String : any Sendable] {
        try parseDictionary(data) { NullFilter() }
    }
    
    /// The keys of the top-level dictionary of a binary or XML property list. The values are not read, except for ones that are not dictionaries or arrays.
    static func topLevelKeysOfPropertyList(_ data: Data) throws -> Set<String> {
        Set(try parseDictionary(data) { PropertyListKeyPathFilter.topLevelKeysOnly }.keys)
    }
    
    /// `makeFilter` makes the filter in the branch that uses it, because a filter cannot be captured and then consumed.
    private static func parseDictionary<Filter: ParseEventFilter & ~Copyable>(_ data: Data, makeFilter: () -> Filter) throws -> [String : any Sendable] {
        // A binary property list has a header and trailer that identify it. Anything else is tried as XML.
        if let result = try parseBinaryPropertyList(data, makeSink: { BPlistDictionarySink() }, makeFilter: makeFilter) {
            return result
        }
        return try parseXMLPropertyList(data, makeSink: { XMLPlistDictionarySink() }, makeFilter: makeFilter)
    }
}

// MARK: - BPlistDictionarySink

/// Parse event sink that builds Swift values from a binary property list.
struct BPlistDictionarySink: ParseEventSink, ~Copyable {
    typealias Vocabulary = BPlistVocabulary
    typealias KeyFragment = String
    typealias ValueFragment = any Sendable
    typealias Output = [String : any Sendable]

    var result: [String : any Sendable]?

    init() {}

    // MARK: Leaf events

    mutating func acceptScalar(_ scalar: borrowing BPlistScalar, cacheKey: Int?, into accumulator: inout ParseEventAccumulator<any Sendable>) throws {
        switch scalar {
        case .bool(let value):
            accumulator.append(plistNumber(value))
        case .int(let value):
            accumulator.append(plistNumber(Int(value)))
        case .uint(let value):
            // A binary property list stores an unsigned integer only when it does not fit in a signed one.
            if let signed = Int(exactly: value) {
                accumulator.append(plistNumber(signed))
            } else {
                accumulator.append(plistNumber(value))
            }
        case .real(let value):
            accumulator.append(plistNumber(value))
        case .date(let value):
            accumulator.append(Date(timeIntervalSinceReferenceDate: value))
        case .data(let span):
            accumulator.append(Data(copying: span.bytes))
        case .uid:
            throw PropertyListValueError.unsupportedValue("UID")
        case .asciiString(let bytes, _):
            accumulator.append(try Self.string(fromASCII: bytes))
        case .utf16String(let bytes, _):
            accumulator.append(try Self.string(fromUTF16BE: bytes))
        }
    }

    mutating func acceptKey(_ keyView: borrowing BPlistKeyView, into accumulator: inout ParseEventAccumulator<String>) throws {
        switch keyView {
        case .asciiString(let bytes, _):
            accumulator.append(try Self.string(fromASCII: bytes))
        case .utf16String(let bytes, _):
            accumulator.append(try Self.string(fromUTF16BE: bytes))
        }
    }

    mutating func acceptNull(cacheKey: Int?, into accumulator: inout ParseEventAccumulator<any Sendable>) throws {
        // A binary property list can have a null, but nothing in CoreFoundation or `PropertyListSerialization` writes one. An XML property list has none, and reports the string `$null` as one. A null is the string `$null` in both formats, so that the two are the same to the code that reads a bundle.
        accumulator.append("$null")
    }

    mutating func acceptContainer(_ container: consuming any Sendable, into accumulator: inout ParseEventAccumulator<any Sendable>) throws {
        accumulator.append(container)
    }

    static func string(fromASCII bytes: borrowing Span<UInt8>) throws -> String {
        do {
            return String(copying: try UTF8Span(validating: copy bytes))
        } catch {
            throw PropertyListValueError.invalidString
        }
    }

    static func string(fromUTF16BE bytes: borrowing Span<UInt8>) throws -> String {
        let unitCount = bytes.count / 2
        let result = withUnsafeTemporaryAllocation(of: UTF16.CodeUnit.self, capacity: unitCount) { units -> String? in
            for i in 0..<unitCount {
                units[i] = (UTF16.CodeUnit(bytes[2 * i]) << 8) | UTF16.CodeUnit(bytes[2 * i + 1])
            }
            return String(validating: units, as: UTF16.self)
        }
        guard let result else {
            throw PropertyListValueError.invalidString
        }
        return result
    }

    // MARK: Container finalize

    mutating func finalizeUnkeyedContainer(values: borrowing Span<any Sendable>, cacheKey: Int?) throws -> any Sendable {
        Array(copying: values)
    }

    mutating func finalizeUnkeyedContainer(values: borrowing Span<any Sendable>, cacheKey: Int?, kind: BPlistUnkeyedContainerKind) throws -> any Sendable {
        switch kind {
        case .array:
            Array(copying: values)
        case .set:
            throw PropertyListValueError.unsupportedValue("set")
        }
    }

    mutating func finalizeKeyedContainer(keys: borrowing Span<String>, values: borrowing Span<any Sendable>, cacheKey: Int?) throws -> any Sendable {
        // The first value for a key wins, as it does when CoreFoundation reads a binary property list.
        Dictionary<String, any Sendable>(copyingKeys: keys, values: values) { first, _ in first }
    }

    // MARK: Top-level

    mutating func acceptTopLevel(_ value: consuming any Sendable) throws {
        throw PropertyListValueError.topLevelValueIsNotADictionary
    }

    mutating func acceptTopLevelContainer(_ container: consuming any Sendable) throws {
        guard let dictionary = container as? [String : any Sendable] else {
            throw PropertyListValueError.topLevelValueIsNotADictionary
        }
        result = dictionary
    }

    consuming func takeResult() throws -> [String : any Sendable] {
        guard let result else {
            throw PropertyListValueError.noTopLevelValue
        }
        return result
    }

    func releaseKeyFragment(_ fragment: consuming String) {}
    func releaseValueFragment(_ fragment: consuming any Sendable) {}
}

// MARK: - XMLPlistDictionarySink

/// Parse event sink that builds Swift values from an XML property list.
struct XMLPlistDictionarySink: ParseEventSink, ~Copyable {
    typealias Vocabulary = XMLPlistVocabulary
    typealias KeyFragment = String
    typealias ValueFragment = any Sendable
    typealias Output = [String : any Sendable]

    var result: [String : any Sendable]?

    init() {}

    // MARK: Leaf events

    mutating func acceptScalar(_ scalar: borrowing XMLPlistScalar, cacheKey: Int?, into accumulator: inout ParseEventAccumulator<any Sendable>) throws {
        switch scalar {
        case .bool(let value):
            accumulator.append(plistNumber(value))
        case .string(let bytes, let hasEscapes, let source):
            accumulator.append(try _decodeXMLString(from: bytes, isSimple: !hasEscapes, source: source))
        case .integer(let bytes, let source):
            // Try unsigned first, which accepts values above `Int.max`.
            if let unsigned = try? decodeXMLInteger(from: bytes, source: source) as UInt64 {
                if let signed = Int(exactly: unsigned) {
                    accumulator.append(plistNumber(signed))
                } else {
                    accumulator.append(plistNumber(unsigned))
                }
            } else {
                accumulator.append(plistNumber(Int(try decodeXMLInteger(from: bytes, source: source) as Int64)))
            }
        case .real(let bytes, let source):
            accumulator.append(plistNumber(try decodeXMLReal(from: bytes, source: source) as Double))
        case .date(let bytes, let source):
            accumulator.append(try decodeXMLDate(from: bytes, source: source))
        case .data(let bytes, let source):
            let maximumCount = xmlDataDecodedMaxCount(from: bytes)
            let bytesCopy = copy bytes
            accumulator.append(try Data(capacity: maximumCount) { output throws in
                try decodeXMLData(from: bytesCopy, into: &output, source: source)
            })
        case .uid:
            throw PropertyListValueError.unsupportedValue("UID")
        }
    }

    mutating func acceptKey(_ keyView: borrowing XMLPlistKeyView, into accumulator: inout ParseEventAccumulator<String>) throws {
        accumulator.append(try _decodeXMLString(from: keyView.bytes, isSimple: !keyView.hasEscapes, source: keyView.source))
    }

    mutating func acceptNull(cacheKey: Int?, into accumulator: inout ParseEventAccumulator<any Sendable>) throws {
        // An XML property list has no null. The parser reports the string `$null`, which is how `PropertyListEncoder` writes `nil`, as a null. `XMLPlistTreeSink` gives that back as the string, and so does this.
        accumulator.append("$null")
    }

    mutating func acceptContainer(_ container: consuming any Sendable, into accumulator: inout ParseEventAccumulator<any Sendable>) throws {
        accumulator.append(container)
    }

    // MARK: Container finalize

    mutating func finalizeUnkeyedContainer(values: borrowing Span<any Sendable>, cacheKey: Int?) throws -> any Sendable {
        Array(copying: values)
    }

    mutating func finalizeKeyedContainer(keys: borrowing Span<String>, values: borrowing Span<any Sendable>, cacheKey: Int?) throws -> any Sendable {
        // The last value for a key wins, as it does when CoreFoundation reads an XML property list.
        Dictionary<String, any Sendable>(copyingKeys: keys, values: values) { _, last in last }
    }

    // MARK: Top-level

    mutating func acceptTopLevel(_ value: consuming any Sendable) throws {
        throw PropertyListValueError.topLevelValueIsNotADictionary
    }

    mutating func acceptTopLevelContainer(_ container: consuming any Sendable) throws {
        guard let dictionary = container as? [String : any Sendable] else {
            throw PropertyListValueError.topLevelValueIsNotADictionary
        }
        result = dictionary
    }

    consuming func takeResult() throws -> [String : any Sendable] {
        guard let result else {
            throw PropertyListValueError.noTopLevelValue
        }
        return result
    }

    func releaseKeyFragment(_ fragment: consuming String) {}
    func releaseValueFragment(_ fragment: consuming any Sendable) {}
}

// MARK: - String tables

/// Parse `data` as an XML property list that is a dictionary whose values are all strings, which is the shape of a `.strings` file. Any other value, at any depth, is an error.
func parseXMLPropertyListStringTable(_ data: Data) throws -> [String : String] {
    try parseXMLPropertyList(data, makeSink: { XMLPlistStringTableSink() }, makeFilter: { NullFilter() })
}

/// Parse event sink that builds a `[String : String]` from an XML property list, and fails on anything that is not a dictionary of strings.
struct XMLPlistStringTableSink: ParseEventSink, ~Copyable {
    typealias Vocabulary = XMLPlistVocabulary
    typealias ValueFragment = String
    typealias ContainerFragment = [String : String]
    typealias Output = [String : String]

    var result: [String : String]?

    init() {}

    mutating func acceptScalar(_ scalar: borrowing XMLPlistScalar, cacheKey: Int?, into accumulator: inout ParseEventAccumulator<String>) throws {
        switch scalar {
        case .string(let bytes, let hasEscapes, let source):
            accumulator.append(try _decodeXMLString(from: bytes, isSimple: !hasEscapes, source: source))
        default:
            throw PropertyListValueError.unsupportedValue("non-string value")
        }
    }

    mutating func acceptKey(_ keyView: borrowing XMLPlistKeyView, into accumulator: inout ParseEventAccumulator<String>) throws {
        accumulator.append(try _decodeXMLString(from: keyView.bytes, isSimple: !keyView.hasEscapes, source: keyView.source))
    }

    mutating func acceptNull(cacheKey: Int?, into accumulator: inout ParseEventAccumulator<String>) throws {
        // The parser reports the string `$null` as a null. It is a string in a strings file.
        accumulator.append("$null")
    }

    mutating func acceptContainer(_ container: consuming [String : String], into accumulator: inout ParseEventAccumulator<String>) throws {
        // The value of a key in a strings file is a string.
        throw PropertyListValueError.unsupportedValue("non-string value")
    }

    mutating func finalizeUnkeyedContainer(values: borrowing Span<String>, cacheKey: Int?) throws -> [String : String] {
        throw PropertyListValueError.unsupportedValue("array")
    }

    mutating func finalizeKeyedContainer(keys: borrowing Span<String>, values: borrowing Span<String>, cacheKey: Int?) throws -> [String : String] {
        // The last value for a key wins, as it does when CoreFoundation reads an XML property list.
        Dictionary(copyingKeys: keys, values: values) { _, last in last }
    }

    mutating func acceptTopLevel(_ value: consuming String) throws {
        throw PropertyListValueError.topLevelValueIsNotADictionary
    }

    mutating func acceptTopLevelContainer(_ container: consuming [String : String]) throws {
        result = container
    }

    consuming func takeResult() throws -> [String : String] {
        guard let result else {
            throw PropertyListValueError.noTopLevelValue
        }
        return result
    }

    func releaseValueFragment(_ fragment: consuming String) {}
}
