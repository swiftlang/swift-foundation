//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2025 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//

// Note: we should consolidate the parsing logic in URLParser.swift to call
// into these functions, but keep them separate for now to minimize risk while
// we test the new implementations.

#if FOUNDATION_FRAMEWORK
internal import _ForSwiftFoundation
#endif

#if canImport(Darwin)
import Darwin
#endif

// MARK: - Encoding types for URL buffers

// URL types percent-encode invalid characters using their UTF8 representation,
// regardless of the original string encoding. If we do need to percent-encode
// characters while parsing the original string, the _URLEncoding protocol
// provides functions for converting the input to UTF8.

internal protocol _URLEncoding {
    associatedtype CodeUnit: UnsignedInteger, FixedWidthInteger
    static var _maxUTF8BytesPerCharacter: Int { get }
    static func _withUTF8<R>(
        input: borrowing Span<Self.CodeUnit>,
        block: (borrowing Span<UTF8.CodeUnit>) -> R
    ) -> R

    // ICU's uidna_nameToASCII conversion is fastest with UTF16, so supply
    // UTF16 if we have it (especially for UTF16-backed CF/NSStrings).
    static func _withUTF16<R>(
        input: borrowing Span<Self.CodeUnit>,
        block: (borrowing Span<UTF16.CodeUnit>) -> R
    ) -> R
}

// CFURL parsing uses either an 8-bit ASCII or 16-bit UTF16 span from the
// original CFString. The component CFRanges depend on this original encoding
// used for parsing, so when resolving relative and base URLs, both must use
// the same original string encoding to ensure these ranges are valid. See
// URL_C+Spans.swift for more info.

// Swift URL always parses its String using the UTF8 bytes. To consolidate
// specialized implementations, treat an ASCII buffer from CFURL as UTF8, too.

extension UTF8: _URLEncoding {
    internal static let _maxUTF8BytesPerCharacter = 1
    internal static func _withUTF8<R>(
        input: borrowing Span<UTF8.CodeUnit>,
        block: (borrowing Span<UTF8.CodeUnit>) -> R
    ) -> R {
        // No change needed to convert UTF8 to itself
        return block(input)
    }

    package static func _withUTF16<R>(
        input: borrowing Span<UTF8.CodeUnit>,
        block: (borrowing Span<UTF16.CodeUnit>) -> R
    ) -> R {
        // Max 1 UTF16 character per UTF8 byte
        return withUnsafeTemporaryAllocation(
            of: UTF16.CodeUnit.self,
            capacity: input.count
        ) { utf16Buffer in
            var outputSpan = OutputSpan(buffer: utf16Buffer, initializedCount: 0)
            // Need UnsafeBufferPointer to make the iterator for transcoding
            return input.withUnsafeBufferPointer { utf8 in
                // Append any ASCII prefix directly, which is faster, and only transcode the rest.
                var i = 0
                while i < utf8.count && utf8[i] < 0x80 {
                    outputSpan.append(UTF16.CodeUnit(utf8[i]))
                    i += 1
                }
                if i < utf8.count {
                    _ = Swift.transcode(
                        UnsafeBufferPointer(rebasing: utf8[i...]).makeIterator(),
                        from: UTF8.self,
                        to: UTF16.self,
                        stoppingOnError: false
                    ) { utf16CodeUnit in
                        outputSpan.append(utf16CodeUnit)
                    }
                }
                return block(outputSpan.span)
            }
        }
    }
}

extension UTF16: _URLEncoding {
    internal static let _maxUTF8BytesPerCharacter = 3
    internal static func _withUTF8<R>(
        input: borrowing Span<UTF16.CodeUnit>,
        block: (borrowing Span<UTF8.CodeUnit>) -> R
    ) -> R {
        return withUnsafeTemporaryAllocation(
            of: UTF8.CodeUnit.self,
            capacity: _maxUTF8BytesPerCharacter * input.count
        ) { utf8Buffer in
            var outputSpan = OutputSpan(buffer: utf8Buffer, initializedCount: 0)
            // Need UnsafeBufferPointer to make the iterator for transcoding
            return input.withUnsafeBufferPointer {
                _ = Swift.transcode(
                    $0.makeIterator(),
                    from: UTF16.self,
                    to: UTF8.self,
                    stoppingOnError: false
                ) { utf8CodeUnit in
                    outputSpan.append(utf8CodeUnit)
                }
                return block(outputSpan.span)
            }
        }
    }

    internal static func _withUTF16<R>(
        input: borrowing Span<UTF16.CodeUnit>,
        block: (borrowing Span<UTF16.CodeUnit>) -> R
    ) -> R {
        // No change needed to convert UTF16 to itself
        return block(input)
    }
}

// MARK: - URL implementation types

internal protocol _URLParseable {
    static var maxStringLength: Int { get }

    var schemeRange:    Range<Int> { get set }
    var userRange:      Range<Int> { get set }
    var passwordRange:  Range<Int> { get set }
    var hostRange:      Range<Int> { get set }
    var portRange:      Range<Int> { get set }
    var pathRange:      Range<Int> { get set }
    var queryRange:     Range<Int> { get set }
    var fragmentRange:  Range<Int> { get set }

    /// Sets the original string in the URL implementation.
    /// - Note: For `CFURL` implementations, this stores a retained `CFString`.
    mutating func setOriginalString(_ string: String)

    /// Sets the encoded string in the URL implementation.
    /// - Note: For `CFURL` implementations, this stores a retained `CFString`.
    mutating func setEncodedString(_ string: String)
}

#if FOUNDATION_FRAMEWORK
internal typealias _URLFlags = __CFURLFlags

private extension CFRange {
    @inline(__always)
    func toIntRange() -> Range<Int> {
        return Range(uncheckedBounds: (location, location + length))
    }
}

extension __CFURLRange {
    @inline(__always)
    init(_ range: Range<Int>) {
        self = __CFURLRange(
            location: UInt16(truncatingIfNeeded: range.startIndex),
            length: UInt16(truncatingIfNeeded: range.endIndex - range.startIndex)
        )
    }

    @inline(__always)
    func toIntRange() -> Range<Int> {
        return Range(uncheckedBounds: (Int(location), Int(location) + Int(length)))
    }
}

extension __CFSmallURLImpl: _URLParseable {
    static var maxStringLength: Int { Int(UInt16.max) }

    var schemeRange: Range<Int> {
        get { _schemeRange.toIntRange() }
        set { _schemeRange = __CFURLRange(newValue) }
    }

    var userRange: Range<Int> {
        get { _userRange.toIntRange() }
        set { _userRange = __CFURLRange(newValue) }
    }

    var passwordRange: Range<Int> {
        get { _passwordRange.toIntRange() }
        set { _passwordRange = __CFURLRange(newValue) }
    }

    var hostRange: Range<Int> {
        get { _hostRange.toIntRange() }
        set { _hostRange = __CFURLRange(newValue) }
    }

    var portRange: Range<Int> {
        get { _portRange.toIntRange() }
        set { _portRange = __CFURLRange(newValue) }
    }

    var pathRange: Range<Int> {
        get { _pathRange.toIntRange() }
        set { _pathRange = __CFURLRange(newValue) }
    }

    var queryRange: Range<Int> {
        get { _queryRange.toIntRange() }
        set { _queryRange = __CFURLRange(newValue) }
    }

    var fragmentRange: Range<Int> {
        get { _fragmentRange.toIntRange() }
        set { _fragmentRange = __CFURLRange(newValue) }
    }

    mutating func setOriginalString(_ string: String) {
        _header._string = Unmanaged.passRetained(string as CFString)
    }

    mutating func setEncodedString(_ string: String) {
        _header._encodedString = Unmanaged.passRetained(string as CFString)
    }
}

extension __CFBigURLImpl: _URLParseable {
    static var maxStringLength: Int { CFIndex.max }

    var schemeRange: Range<Int> {
        get { _schemeRange.toIntRange() }
        set { _schemeRange = CFRange(location: newValue.startIndex, length: newValue.count) }
    }

    var userRange: Range<Int> {
        get { _userRange.toIntRange() }
        set { _userRange = CFRange(location: newValue.startIndex, length: newValue.count) }
    }

    var passwordRange: Range<Int> {
        get { _passwordRange.toIntRange() }
        set { _passwordRange = CFRange(location: newValue.startIndex, length: newValue.count) }
    }

    var hostRange: Range<Int> {
        get { _hostRange.toIntRange() }
        set { _hostRange = CFRange(location: newValue.startIndex, length: newValue.count) }
    }

    var portRange: Range<Int> {
        get { _portRange.toIntRange() }
        set { _portRange = CFRange(location: newValue.startIndex, length: newValue.count) }
    }

    var pathRange: Range<Int> {
        get { _pathRange.toIntRange() }
        set { _pathRange = CFRange(location: newValue.startIndex, length: newValue.count) }
    }

    var queryRange: Range<Int> {
        get { _queryRange.toIntRange() }
        set { _queryRange = CFRange(location: newValue.startIndex, length: newValue.count) }
    }

    var fragmentRange: Range<Int> {
        get { _fragmentRange.toIntRange() }
        set { _fragmentRange = CFRange(location: newValue.startIndex, length: newValue.count) }
    }

    mutating func setOriginalString(_ string: String) {
        _header._string = Unmanaged.passRetained(string as CFString)
    }

    mutating func setEncodedString(_ string: String) {
        _header._encodedString = Unmanaged.passRetained(string as CFString)
    }
}
#endif // FOUNDATION_FRAMEWORK

// MARK: - Component parsing

extension URL {

    private static func parse<T: _URLEncoding, Impl: _URLParseable>(
        _ type: T.Type,
        buffer: UnsafeBufferPointer<T.CodeUnit>,
        into impl: UnsafeMutablePointer<Impl>,
        flags: inout _URLFlags
    ) {
        // Path always exists, even if empty.
        guard !buffer.isEmpty else {
            // An empty relative path is technically decomposable.
            flags.insert(.isDecomposable)
            impl.pointee.pathRange = 0..<0
            return
        }

        let endIndex = buffer.count
        var currentIndex = 0

        // MARK: Scheme

        // Even in compatibility mode, non-empty scheme must start with ALPHA.
        let first = buffer[0]
        if first < 128 && UInt8(truncatingIfNeeded: first).isAlpha {
            currentIndex += 1
            while currentIndex != endIndex {
                let v = buffer[currentIndex]
                if v == UInt8(ascii: ":") {
                    flags.insert(.hasScheme)
                    impl.pointee.schemeRange = 0..<currentIndex
                    currentIndex += 1
                    break
                } else if !URLComponentAllowedSet.scheme.contains(v) {
                    // For compatibility, now treat this as a relative-ref.
                    break
                }
                currentIndex += 1
            }
        } else if first == UInt8(ascii: ":") {
            // Scheme can be empty for compatibility.
            flags.insert(.hasScheme)
            impl.pointee.schemeRange = 0..<0
            currentIndex += 1
        }

        // Now, either:
        // 1) we have a scheme and currentIndex is after the colon, or
        // 2) currentIndex == 0 and buffer[0] was non-ALPHA, or
        // 3) currentIndex > 0 and we are currently parsing a relative path.

        let hasScheme = flags.contains(.hasScheme)
        if hasScheme {
            // Note: currentIndex is after the ":"
            let schemeLength = currentIndex - 1
            flags.insert(schemeFlags(buffer, schemeLength: schemeLength))
        }

        if currentIndex == endIndex {
            if hasScheme {
                // The string only contained a scheme, but the path always exists.
                // Note: we are not decomposable in this "scheme:" case.
                impl.pointee.pathRange = endIndex..<endIndex
                return
            }
            // We searched the whole string and did not find a scheme.
            // But, all the characters that are allowed in the scheme
            // are also allowed in a path, and we found no delimiters
            // in the scheme, so this must be a relative path.
            flags.insert([.isDecomposable, .hasOldPath])
            impl.pointee.pathRange = 0..<endIndex
            return
        }

        if !hasScheme || buffer[currentIndex] == UInt8(ascii: "/") {
            flags.insert(.isDecomposable)
        }

        let isRelativePath = (!hasScheme && currentIndex > 0)

        // MARK: Authority

        let hasAuthority = (
            !isRelativePath &&
            currentIndex + 1 < endIndex &&
            buffer[currentIndex] == UInt8(ascii: "/") &&
            buffer[currentIndex + 1] == UInt8(ascii: "/")
        )

        if hasAuthority {
            currentIndex += 2
            parseAuthority()
        }

        @inline(__always)
        func parseAuthority() {
            let authorityStart = currentIndex
            while currentIndex != endIndex {
                let v = buffer[currentIndex]
                if v == UInt8(ascii: "/") || v == UInt8(ascii: "?") || v == UInt8(ascii: "#") {
                    break
                }
                currentIndex += 1
            }
            let authorityEnd = currentIndex

            if authorityStart == authorityEnd {
                // RFC 3986 host exists, but is empty.
                // Other authority components do not exist.
                flags.insert(.hasHost)
                impl.pointee.hostRange = currentIndex..<currentIndex
                return
            }

            // CFURL only considers a host to exist if authority is non-empty.
            // CFURL always considers a path to exist if there's a host.
            flags.insert([.hasHost, .hasOldNetLocation, .hasOldPath])

            // Parse the user, password, host, and port
            var hostStart = authorityStart

            // MARK: User and password

            // Note: The old CFURL parser used the first index of "@", but WHATWG
            // and other RFC 3986 parsers use the last index, so we should align
            // with those.

            // Find last index of "@"
            if let atIndex = buffer[authorityStart..<authorityEnd].lastIndex(of: T.CodeUnit(UInt8(ascii: "@"))) {
                // Found "@", so user exists
                hostStart = atIndex + 1
                if let colonIndex = buffer[authorityStart..<atIndex].lastIndex(of: T.CodeUnit(UInt8(ascii: ":"))) {
                    // Found ":", so password exists
                    flags.insert([.hasUser, .hasPassword])
                    impl.pointee.userRange = authorityStart..<colonIndex
                    impl.pointee.passwordRange = (colonIndex + 1)..<atIndex
                } else {
                    // Did not find ":", so password does not exist
                    flags.insert(.hasUser)
                    impl.pointee.userRange = authorityStart..<atIndex
                }
            }

            // MARK: Host and port

            if hostStart == authorityEnd {
                // Empty host, no port
                impl.pointee.hostRange = hostStart..<hostStart
                return
            }

            // Find the end of the host/start of the port
            var hostEnd = hostStart

            // For an IP literal, the first index of "]" denotes the end
            if buffer[hostStart] == UInt8(ascii: "["), let endBracketIndex = buffer[(hostStart + 1)..<authorityEnd].firstIndex(of: T.CodeUnit(UInt8(ascii: "]"))) {

                hostEnd = endBracketIndex + 1
                if hostEnd == authorityEnd {
                    // IP literal host, no port
                    flags.insert(.isIPLiteral)
                    impl.pointee.hostRange = hostStart..<hostEnd
                    return
                }

                if buffer[hostEnd] == UInt8(ascii: ":") {
                    // IP literal host with port
                    flags.insert([.hasPort, .isIPLiteral])
                    impl.pointee.hostRange = hostStart..<hostEnd
                    impl.pointee.portRange = (hostEnd + 1)..<authorityEnd
                    return
                }

                // There's an invalid character after "]",
                // so don't treat this as an IP literal.
                // Find the next ":" to delimit the port,
                // which is similar to how CFURL behaved.

                // Fallthrough to regular host parsing to find the port.
                hostEnd += 1
            }

            // Non-empty, regular host. Find the first index of ":"
            if let colonIndex = buffer[hostEnd..<authorityEnd].firstIndex(of: T.CodeUnit(UInt8(ascii: ":"))) {
                // Found ":", so port exists
                flags.insert(.hasPort)
                impl.pointee.hostRange = hostStart..<colonIndex
                impl.pointee.portRange = (colonIndex + 1)..<authorityEnd
                return
            }

            // Did not find ":", so port does not exist
            impl.pointee.hostRange = hostStart..<authorityEnd
            return

        } // End of parseAuthority()

        // MARK: Path

        let pathStart = isRelativePath ? 0 : currentIndex
        while currentIndex != endIndex {
            let v = buffer[currentIndex]
            if v == UInt8(ascii: "%") {
                flags.insert(.hasEncodedPath)
            } else if v == UInt8(ascii: "?") || v == UInt8(ascii: "#") {
                break
            }
            currentIndex += 1
        }
        let pathEnd = currentIndex
        let pathLength = pathEnd - pathStart

        if pathLength > 0 {
            if flags.contains(.isDecomposable) {
                flags.insert(.hasOldPath)
            }
            if flags.contains(.isFileURL) && hasFileReferencePath(buffer, pathStart: pathStart, pathLength: pathLength) {
                flags.insert(.isFileReferenceURL)
            }
            if hasDirectoryPath(buffer, pathEnd: pathEnd, pathLength: pathLength) {
                flags.insert(.hasDirectoryPath)
            }
        }

        impl.pointee.pathRange = pathStart..<pathEnd
        if pathEnd == endIndex {
            return
        }

        // MARK: Query and fragment

        if buffer[currentIndex] == UInt8(ascii: "?") {
            currentIndex += 1
            let queryStart = currentIndex
            while currentIndex != endIndex {
                if buffer[currentIndex] == UInt8(ascii: "#") {
                    flags.insert([.hasQuery, .hasFragment])
                    impl.pointee.queryRange = queryStart..<currentIndex
                    impl.pointee.fragmentRange = (currentIndex + 1)..<endIndex
                    return
                }
                currentIndex += 1
            }
            // Did not find a fragment
            flags.insert(.hasQuery)
            impl.pointee.queryRange = queryStart..<endIndex
        } else {
            assert(buffer[currentIndex] == UInt8(ascii: "#"))
            flags.insert(.hasFragment)
            impl.pointee.fragmentRange = (currentIndex + 1)..<endIndex
        }
    }

    // MARK: - Parsing, validation, and encoding (main entry point)

    static func parse<T: _URLEncoding, Impl: _URLParseable>(
        _ type: T.Type,
        span: borrowing Span<T.CodeUnit>,
        flags: inout _URLFlags,
        into impl: UnsafeMutablePointer<Impl>,
        allowEncoding: Bool,
        useModernParsing: Bool
    ) -> Bool {

        // MARK: Parsing

        assert(span.indices.startIndex == 0)
        span.withUnsafeBufferPointer { buffer in
            parse(T.self, buffer: buffer, into: impl, flags: &flags)
        }

        // MARK: Validation

        var shouldEncode = false

        // Scheme is already validated during parsing, start with user
        if flags.contains(.hasUser) && !validate(span: span.extracting(impl.pointee.userRange), component: .user) {
            guard allowEncoding else { return false }
            flags.insert(.shouldEncodeUser)
            shouldEncode = true
        }

        if flags.contains(.hasPassword) && !validate(span: span.extracting(impl.pointee.passwordRange), component: .password) {
            guard allowEncoding else { return false }
            flags.insert(.shouldEncodePassword)
            shouldEncode = true
        }

        // When enabled, strict validation rejects some of the invalid URL strings that CFURL would otherwise allow.
        @inline(__always)
        func useStrictValidation() -> Bool {
            return !useModernParsing && foundation_swift_url_strict_validation_enabled()
        }

        @inline(__always)
        func checkHost() -> Bool {
            guard flags.contains(.hasHost) else { return true }
            let host = span.extracting(impl.pointee.hostRange)
            if flags.contains(.isIPLiteral) {
                // Ignore the leading and trailing brackets
                assert(host.count >= 2)
                let innerHost = host.extracting(1..<(host.count - 1))
                guard let isValid = validateIPLiteral(
                    innerHost: innerHost,
                    useModernParsing: useModernParsing,
                    useStrictValidation: useStrictValidation()
                ) else {
                    return false
                }
                if !isValid {
                    guard allowEncoding else { return false }
                    flags.insert(.shouldEncodeHost)
                    shouldEncode = true
                }
            } else if !validate(span: host, component: .host) {
                guard allowEncoding else { return false }
                if useModernParsing {
                    if flags.contains(.hasSpecialScheme) {
                        // We will IDNA-encode the host, which doesn't encode ASCII
                        // characters. If there's an invalid ASCII character in the
                        // host, it would remain in the final string, so fail now.
                        if containsInvalidASCII(host: host) { return false }
                    } else {
                        // Don't allow partial IP-literal brackets for any scheme.
                        assert(!host.isEmpty) // Validation failed, so host is non-empty
                        if containsIPLiteralBracket(host: host) { return false }
                    }
                } else if useStrictValidation() {
                    if containsIPLiteralBracket(host: host) { return false }
                }
                flags.insert(.shouldEncodeHost)
                shouldEncode = true
            }
            return true
        }

        guard checkHost() else {
            return false
        }

        if flags.contains(.hasPort) {
            let port = span.extracting(impl.pointee.portRange)
            if useModernParsing {
                // Validate the port only contains digits
                var isValid = true
                for i in port.indices {
                    // Checks for ASCII digits "0" through "9" for a generic UnsignedInteger
                    if (port[i] &- 0x30) > 9 {
                        isValid = false
                        break
                    }
                }
                if !isValid {
                    // Check for special-cased schemes where we allow a non-numeric port
                    guard flags.contains(.hasScheme),
                          span.withUnsafeBufferPointer({
                              shouldIgnorePort($0, schemeLength: impl.pointee.schemeRange.count)
                          }) else {
                        return false
                    }
                }
            } else if !validate(span: port, component: .anyValid) {
                // Allow any valid URL character in the port for compatibility
                guard allowEncoding else { return false }
                shouldEncode = true
            }
        }

        // Path always exists
        let path = span.extracting(impl.pointee.pathRange)
        if useModernParsing && flags.isDisjoint(with: [.hasScheme, .hasHost]) {
            // A relative-ref should not contain ":" before the first "/", but for compatibility, a "[", "]", or "@" before the first ":" is treated as a relative-ref so URLs like "[::1]:443" don't return nil.
            for i in path.indices {
                let v = path[i]
                if v == UInt8(ascii: "/") || v == UInt8(ascii: "[") || v == UInt8(ascii: "]") || v == UInt8(ascii: "@") {
                    break
                } else if v == UInt8(ascii: ":") {
                    return false
                }
            }
        }
        if !validate(span: path, component: .rfc3986Path) {
            if useModernParsing {
                guard allowEncoding else { return false }
            } else if !validate(span: path, component: .laxPath) {
                guard allowEncoding else { return false }
            }
            // If useModernParsing == false and .laxPath validation succeeds,
            // we are a CFURL that needs to allow "[" and "]" regardless of
            // allowEncoding but still encode those characters.
            flags.insert(.shouldEncodePath)
            shouldEncode = true
        }

        if flags.contains(.hasQuery) {
            let query = span.extracting(impl.pointee.queryRange)
            if !validate(span: query, component: .rfc3986Query) {
                if useModernParsing || !validate(span: query, component: .laxQuery) {
                    guard allowEncoding else { return false }
                }
                flags.insert(.shouldEncodeQuery)
                shouldEncode = true
            }
        }

        if flags.contains(.hasFragment) {
            let fragment = span.extracting(impl.pointee.fragmentRange)
            if !validate(span: fragment, component: .rfc3986Fragment) {
                if useModernParsing || !validate(span: fragment, component: .laxFragment) {
                    guard allowEncoding else { return false }
                }
                flags.insert(.shouldEncodeFragment)
                shouldEncode = true
            }
        }

        // MARK: Encoding (if needed)

        if shouldEncode {
            if useModernParsing {
                // Store only the valid, fully-encoded URL string with updated ranges
                guard let encodedString = encode(T.self, span: span, flags: &flags, updating: impl) else {
                    return false
                }
                // Note: encodedString is ASCII, so utf8.count is correct.
                if encodedString.utf8.count > Impl.maxStringLength {
                    // Encoded string can't fit in this implementation, we may
                    // need to retry with a larger implementation struct.
                    return false
                }
                impl.pointee.setOriginalString(encodedString)
            } else if let encodedString = encode(T.self, span: span, flags: flags, for: impl) {
                impl.pointee.setEncodedString(encodedString)
            }
        }
        return true
    }

    // MARK: - Helper functions

    private static func schemeFlags<T: UnsignedInteger & FixedWidthInteger>(
        _ buffer: UnsafeBufferPointer<T>,
        schemeLength: Int
    ) -> _URLFlags {
        switch schemeLength {
        case 2:
            if ((buffer[0] | 0x20) == UInt8(ascii: "w") &&
                (buffer[1] | 0x20) == UInt8(ascii: "s")) {
                return .hasSpecialScheme
            }
        case 3:
            if ((buffer[0] | 0x20) == UInt8(ascii: "w") &&
                (buffer[1] | 0x20) == UInt8(ascii: "s") &&
                (buffer[2] | 0x20) == UInt8(ascii: "s")) {
                return .hasSpecialScheme
            } else if ((buffer[0] | 0x20) == UInt8(ascii: "f") &&
                       (buffer[1] | 0x20) == UInt8(ascii: "t") &&
                       (buffer[2] | 0x20) == UInt8(ascii: "p")) {
                return .hasSpecialScheme
            }
        case 4:
            if ((buffer[0] | 0x20) == UInt8(ascii: "h") &&
                (buffer[1] | 0x20) == UInt8(ascii: "t") &&
                (buffer[2] | 0x20) == UInt8(ascii: "t") &&
                (buffer[3] | 0x20) == UInt8(ascii: "p")) {
                return .hasSpecialScheme
            } else if ((buffer[0] | 0x20) == UInt8(ascii: "f") &&
                       (buffer[1] | 0x20) == UInt8(ascii: "i") &&
                       (buffer[2] | 0x20) == UInt8(ascii: "l") &&
                       (buffer[3] | 0x20) == UInt8(ascii: "e")) {
                return [.isFileURL, .hasSpecialScheme]
            }
        case 5:
            if ((buffer[0] | 0x20) == UInt8(ascii: "h") &&
                (buffer[1] | 0x20) == UInt8(ascii: "t") &&
                (buffer[2] | 0x20) == UInt8(ascii: "t") &&
                (buffer[3] | 0x20) == UInt8(ascii: "p") &&
                (buffer[4] | 0x20) == UInt8(ascii: "s")) {
                return .hasSpecialScheme
            }
        default:
            break
        }
        return []
    }

    private static func hasFileReferencePath<T: UnsignedInteger & FixedWidthInteger>(
        _ buffer: UnsafeBufferPointer<T>,
        pathStart: Int,
        pathLength: Int
    ) -> Bool {
        guard pathLength >= 10 else {
            return false
        }
        if T.self == UInt8.self {
            return Platform.memcmp(buffer.baseAddress!.advanced(by: pathStart), "/.file/id=", 10) == 0
        }
        return (
            buffer[pathStart] == UInt8(ascii: "/") &&
            buffer[pathStart + 1] == UInt8(ascii: ".") &&
            buffer[pathStart + 2] == UInt8(ascii: "f") &&
            buffer[pathStart + 3] == UInt8(ascii: "i") &&
            buffer[pathStart + 4] == UInt8(ascii: "l") &&
            buffer[pathStart + 5] == UInt8(ascii: "e") &&
            buffer[pathStart + 6] == UInt8(ascii: "/") &&
            buffer[pathStart + 7] == UInt8(ascii: "i") &&
            buffer[pathStart + 8] == UInt8(ascii: "d") &&
            buffer[pathStart + 9] == UInt8(ascii: "=")
        )
    }

    static func hasDirectoryPath<T: UnsignedInteger & FixedWidthInteger>(
        _ buffer: UnsafeBufferPointer<T>,
        pathEnd: Int,
        pathLength: Int
    ) -> Bool {
        guard pathLength > 0 else {
            return false
        }
        let last = buffer[pathEnd - 1]
        if last == UInt8(ascii: "/") {
            return true // Ends with "/"
        }

        guard last == UInt8(ascii: ".") else {
            return false
        }
        if pathLength == 1 {
            return true // Is "."
        }

        let secondLast = buffer[pathEnd - 2]
        if secondLast == UInt8(ascii: "/") {
            return true // Ends with "/."
        }
        guard secondLast == UInt8(ascii: ".") else {
            return false
        }
        if pathLength == 2 {
            return true // Is ".."
        }

        return buffer[pathEnd - 3] == UInt8(ascii: "/") // Ends with "/.."
    }

    private static func shouldIgnorePort<T: UnsignedInteger & FixedWidthInteger>(
        _ buffer: UnsafeBufferPointer<T>,
        schemeLength: Int
    ) -> Bool {
        guard schemeLength == 11 else {
            return false
        }
        if T.self == UInt8.self {
            return Platform.memcmp(buffer.baseAddress!, "addressbook", 11) == 0
        }
        return (
            buffer[0] == UInt8(ascii: "a") &&
            buffer[1] == UInt8(ascii: "d") &&
            buffer[2] == UInt8(ascii: "d") &&
            buffer[3] == UInt8(ascii: "r") &&
            buffer[4] == UInt8(ascii: "e") &&
            buffer[5] == UInt8(ascii: "s") &&
            buffer[6] == UInt8(ascii: "s") &&
            buffer[7] == UInt8(ascii: "b") &&
            buffer[8] == UInt8(ascii: "o") &&
            buffer[9] == UInt8(ascii: "o") &&
            buffer[10] == UInt8(ascii: "k")
        )
    }

    // MARK: - Encoding

    private static func encode<T: _URLEncoding, Impl: _URLParseable>(
        _ type: T.Type,
        span: borrowing Span<T.CodeUnit>,
        flags: inout _URLFlags,
        updating impl: UnsafeMutablePointer<Impl>
    ) -> String? {
        let result = encode(T.self, span: span, flags: flags, for: impl, updateRanges: true)
        if flags.contains(.shouldEncodePath) {
            flags.insert(.hasEncodedPath)
        }
        #if FOUNDATION_FRAMEWORK
        if Impl.self == __CFSmallURLImpl.self || Impl.self == __CFBigURLImpl.self {
            // NSURL previously passed the fully-encoded URL string to CFURL,
            // so CFURL just saw the valid string that doesn't require encoding.
            flags.remove([
                .shouldEncodeUser, .shouldEncodePassword, .shouldEncodeHost,
                .shouldEncodePath, .shouldEncodeQuery, .shouldEncodeFragment
            ])
        }
        #endif
        return result
    }

    private static func encode<T: _URLEncoding, Impl: _URLParseable>(
        _ type: T.Type,
        span: borrowing Span<T.CodeUnit>,
        flags: _URLFlags,
        for impl: UnsafeMutablePointer<Impl>
    ) -> String? {
        return encode(T.self, span: span, flags: flags, for: impl, updateRanges: false)
    }

    private static func encode<T: _URLEncoding, Impl: _URLParseable>(
        _ type: T.Type,
        span: borrowing Span<T.CodeUnit>,
        flags: _URLFlags,
        for impl: UnsafeMutablePointer<Impl>,
        updateRanges: Bool
    ) -> String? {

        // Note: If we made it here, we are performing CFURL byte encoding.
        // CFURL percent-encoding leaves already percent-encoded characters
        // alone, e.g. "%20 %20" becomes "%20%20%20".

        // Always use UTF8 for encoding regardless of original CFString encoding.
        // Allocate UInt8 since we're guaranteed to produce an ASCII string.

        // An ASCII UInt8 buffer may need up to 3 * buffer.count to encode.
        // - 1 UTF8 byte per ASCII byte * 3 bytes to percent-encode
        // A UTF16 UniChar buffer may need up to 9 * buffer.count to encode.
        // - max 3 UTF8 bytes per UTF16 UniChar * 3 bytes to percent-encode

        // The maximum 9 * buffer.count is way overkill in the vast majority of
        // cases, since usually very few characters need encoding, or we're ASCII,
        // so start with 2 * buffer.count and re-allocate if needed.

        // However, if updating ranges in place, only do so with the second
        // maximum allocation, or else we could push past the 2 * span.count
        // limit in the first allocation and be left using an invalid range.

        assert(!span.isEmpty)
        let shouldIDNAEncodeHost = (
            updateRanges
            && flags.contains([.shouldEncodeHost, .hasSpecialScheme])
            && !flags.contains(.isIPLiteral)
            && RFC3986Parser.supportsIDNA
        )
        if !updateRanges {
            let encoded: String? = withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 2 * span.count) {
                var os = OutputSpan(buffer: $0, initializedCount: 0)
                guard encode(into: &os) else { return nil }
                let outputLength = os.finalize(for: $0)
                return String(decoding: $0[..<outputLength], as: UTF8.self)
            }
            if let encoded {
                return encoded
            }
        }

        var maxLength = 3 * T._maxUTF8BytesPerCharacter * span.count
        if shouldIDNAEncodeHost {
            maxLength += maxIDNAHostLength
        }
        if updateRanges && Impl.maxStringLength < maxLength {
            // If updating ranges in place, the ranges must not go beyond the
            // max string length for the given backing implementation. NSURL
            // will retry with a larger implementation if needed.
            maxLength = Impl.maxStringLength
        }

        return withUnsafeTemporaryAllocation(of: UInt8.self, capacity: maxLength) {
            var os = OutputSpan(buffer: $0, initializedCount: 0)
            guard encode(into: &os) else { return nil }
            let outputLength = os.finalize(for: $0)
            return String(decoding: $0[..<outputLength], as: UTF8.self)
        }

        @inline(__always)
        func encode(into outputSpan: inout OutputSpan<UInt8>) -> Bool {
            var copyStart = 0
            var copyEnd = 0
            var extraBytesAdded = 0 // Additional length added from encoding

            // Advance the copyEnd index until we reach a component that needs
            // encoding. Then, copy the current chunk from the buffer, encode
            // the new component in place, and update the indices.

            // If updatedRanges is true, we track the number of extraBytesAdded so
            // that we can update the ranges in place to account for any encoded
            // components. This is a huge performance win for NSURL and URL, which
            // only store the fully-encoded string, since it means we don't need
            // to re-parse the encoded string.

            @inline(__always)
            func updateIndices(currentIndex: Int) {
                // Update the length we've added due to encoding
                extraBytesAdded = outputSpan.count - currentIndex
                // Update the indices for copying
                copyStart = currentIndex
                copyEnd = currentIndex
            }

            // Returns false if there's not enough room in the output buffer.
            @inline(__always)
            func flush() -> Bool {
                // Note: copied portion is ASCII, does not update copy indices.
                guard outputSpan.freeCapacity >= copyEnd - copyStart else {
                    return false
                }
                for i in copyStart..<copyEnd {
                    outputSpan.append(UInt8(truncatingIfNeeded: span[unchecked: i]))
                }
                return true
            }

            // Returns false if there's not enough room in the output buffer.
            @inline(__always)
            func encode(range: Range<Int>, component: URLComponentAllowedSet) -> Bool {
                guard !range.isEmpty else { return true }
                guard flush() else { return false }
                let success = T._withUTF8(input: span.extracting(range)) { utf8Span in
                    return URLEncoder.addPercentEscapes(
                        input: utf8Span,
                        output: &outputSpan,
                        component: component
                    )
                }
                guard success else { return false }
                updateIndices(currentIndex: range.endIndex)
                return true
            }

            // Returns false if there's not enough room in the output buffer.
            @inline(__always)
            func idnaEncodeHost(range: Range<Int>) -> Bool {
                guard !range.isEmpty else { return true }
                guard flush() else { return false }
                #if hasFeature(Embedded) && ICU
                // FoundationInternationalization is in the same module.
                let uidnaHook = UIDNAHookICU.self
                #elseif hasFeature(Embedded)
                // IDNA encoding requires ICU.
                return false
                #else
                guard let uidnaHook = _uidnaHook() else { return false }
                #endif
                #if !hasFeature(Embedded) || ICU
                let encodedHostStart = outputSpan.count
                let success = T._withUTF16(input: span.extracting(range)) { utf16Span in
                    return uidnaHook.nameToASCII(
                        input: utf16Span,
                        output: &outputSpan
                    )
                }
                guard success, !containsInvalidASCII(host: outputSpan.span.extracting(encodedHostStart...)) else { return false }
                updateIndices(currentIndex: range.endIndex)
                return true
                #endif
            }

            // Returns false if there's not enough room in the output buffer.
            @inline(__always)
            func encodeZoneID(range: Range<Int>) -> Bool {
                assert(!range.isEmpty)
                guard flush() else { return false }
                let success = T._withUTF8(input: span.extracting(range)) { utf8Span in
                    return URLEncoder.percentEncode(
                        input: utf8Span,
                        output: &outputSpan,
                        component: .hostZoneID
                    )
                }
                guard success else { return false }
                updateIndices(currentIndex: range.endIndex)
                return true
            }

            // Returns false if there's not enough room in the output buffer.
            @inline(__always)
            func encodeColon(at index: Int) -> Bool {
                guard flush(), outputSpan.freeCapacity >= 3 else { return false }
                outputSpan.append(UInt8(ascii: "%"))
                outputSpan.append(UInt8(ascii: "3"))
                outputSpan.append(UInt8(ascii: "A"))
                updateIndices(currentIndex: index + 1)
                return true
            }

            @inline(__always)
            func updateUserRange(_ start: Int, _ end: Int) {
                guard updateRanges else { return }
                impl.pointee.userRange = start..<end
            }

            @inline(__always)
            func updatePasswordRange(_ start: Int, _ end: Int) {
                guard updateRanges else { return }
                impl.pointee.passwordRange = start..<end
            }

            @inline(__always)
            func updateHostRange(_ start: Int, _ end: Int) {
                guard updateRanges else { return }
                impl.pointee.hostRange = start..<end
            }

            @inline(__always)
            func updatePortRange(_ start: Int, _ end: Int) {
                guard updateRanges else { return }
                impl.pointee.portRange = start..<end
            }

            @inline(__always)
            func updatePathRange(_ start: Int, _ end: Int) {
                guard updateRanges else { return }
                impl.pointee.pathRange = start..<end
            }

            @inline(__always)
            func updateQueryRange(_ start: Int, _ end: Int) {
                guard updateRanges else { return }
                impl.pointee.queryRange = start..<end
            }

            @inline(__always)
            func updateFragmentRange(_ start: Int, _ end: Int) {
                guard updateRanges else { return }
                impl.pointee.fragmentRange = start..<end
            }

            if flags.contains(.hasScheme) {
                let schemeEnd = impl.pointee.schemeRange.endIndex
                copyEnd = schemeEnd + 1 // Include trailing ":"
            }

            if flags.contains(.hasHost) {
                copyEnd += 2 // Include "//" from the authority
            }

            if flags.contains(.hasUser) {
                // Note: user start will never change since scheme can't be encoded
                let userRange = impl.pointee.userRange
                if flags.contains(.shouldEncodeUser) {
                    guard encode(range: userRange, component: .user) else { return false }
                    updateUserRange(userRange.startIndex, userRange.endIndex + extraBytesAdded)
                } else {
                    copyEnd = userRange.endIndex
                }

                if flags.contains(.hasPassword) {
                    let passwordRange = impl.pointee.passwordRange
                    let newPasswordStart = passwordRange.startIndex + extraBytesAdded
                    if flags.contains(.shouldEncodePassword) {
                        copyEnd += 1 // Include ":" after the user
                        guard encode(range: passwordRange, component: .password) else { return false }
                    } else {
                        copyEnd = passwordRange.endIndex
                    }
                    updatePasswordRange(newPasswordStart, passwordRange.endIndex + extraBytesAdded)
                }

                copyEnd += 1 // Include trailing "@"
            }

            if flags.contains(.hasHost) {
                let hostRange = impl.pointee.hostRange
                let newHostStart = hostRange.startIndex + extraBytesAdded
                if flags.contains(.shouldEncodeHost) {
                    if flags.contains(.isIPLiteral) {
                        copyEnd += 1 // Include leading "["
                        let endBracketIndex = hostRange.endIndex - 1
                        if updateRanges {
                            // We can only be encoding a zone ID, find the start
                            while copyEnd < endBracketIndex && span[copyEnd] != UInt8(ascii: "%") {
                                copyEnd += 1
                            }
                            guard encodeZoneID(range: copyEnd..<endBracketIndex) else { return false }
                        } else {
                            // For CFURL, encode everything between the brackets
                            guard encode(range: copyEnd..<endBracketIndex, component: .hostIPvFuture) else { return false }
                        }
                        copyEnd += 1 // Include trailing "]"
                    } else if shouldIDNAEncodeHost {
                        guard idnaEncodeHost(range: hostRange) else { return false }
                    } else {
                        // Always percent-encode for CFURL compatibility
                        guard encode(range: hostRange, component: .host) else { return false }
                    }
                } else {
                    copyEnd = hostRange.endIndex
                }
                updateHostRange(newHostStart, hostRange.endIndex + extraBytesAdded)
            }

            // For compatibility, append the port *string*, which may not be
            // numeric. Allow any valid URL character to appear in the string.
            if flags.contains(.hasPort) {
                copyEnd += 1 // Include leading ":"
                let portRange = impl.pointee.portRange
                let newPortStart = portRange.startIndex + extraBytesAdded
                // Always encode since we don't know if the port was valid
                guard encode(range: portRange, component: .anyValid) else { return false }
                updatePortRange(newPortStart, portRange.endIndex + extraBytesAdded)
            }

            let pathRange = impl.pointee.pathRange
            let newPathStart = pathRange.startIndex + extraBytesAdded
            if flags.contains(.shouldEncodePath) {
                var encodeStart = pathRange.startIndex
                if updateRanges && flags.isDisjoint(with: [.hasScheme, .hasHost]) {
                    // For NSURL and URL, encode any ":" in the first segment of a relative-ref. CFURL leaves the ":" as-is.
                    var i = pathRange.startIndex
                    while i < pathRange.endIndex && span[i] != UInt8(ascii: "/") {
                        if span[i] == UInt8(ascii: ":") {
                            guard encode(range: encodeStart..<i, component: .rfc3986Path), encodeColon(at: i) else { return false }
                            encodeStart = i + 1
                        }
                        i += 1
                    }
                }
                guard encode(range: encodeStart..<pathRange.endIndex, component: .rfc3986Path) else { return false }
            } else {
                copyEnd = pathRange.endIndex
            }
            updatePathRange(newPathStart, pathRange.endIndex + extraBytesAdded)

            if flags.contains(.hasQuery) {
                copyEnd += 1 // Include leading "?"
                let queryRange = impl.pointee.queryRange
                let newQueryStart = queryRange.startIndex + extraBytesAdded
                if flags.contains(.shouldEncodeQuery) {
                    guard encode(range: queryRange, component: .rfc3986Query) else { return false }
                } else {
                    copyEnd = queryRange.endIndex
                }
                updateQueryRange(newQueryStart, queryRange.endIndex + extraBytesAdded)
            }

            if flags.contains(.hasFragment) {
                copyEnd += 1 // Include leading "#"
                let fragmentRange = impl.pointee.fragmentRange
                let newFragmentStart = fragmentRange.startIndex + extraBytesAdded
                if flags.contains(.shouldEncodeFragment) {
                    guard encode(range: fragmentRange, component: .rfc3986Fragment) else { return false }
                } else {
                    copyEnd = fragmentRange.endIndex
                }
                updateFragmentRange(newFragmentStart, fragmentRange.endIndex + extraBytesAdded)
            }

            // Copy remaining bytes from the original string
            guard flush() else { return false }
            return true
        }
    }

}
