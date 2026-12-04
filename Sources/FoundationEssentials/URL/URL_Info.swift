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

#if FOUNDATION_FRAMEWORK
internal import _ForSwiftFoundation
internal typealias _URLImplType = __CFURLImplType
#else
internal enum _URLImplType: UInt32 {
    case file = 2
}

internal struct _URLFlags: OptionSet {
    let rawValue: UInt32

    static var implTypeMask:            Self { Self(rawValue: 0b11) }

    static var hasScheme:               Self { Self(rawValue: 1 << 2) }
    static var hasHost:                 Self { Self(rawValue: 1 << 3) }
    static var hasPort:                 Self { Self(rawValue: 1 << 4) }
    static var hasOldPath:              Self { Self(rawValue: 1 << 5) }
    static var hasQuery:                Self { Self(rawValue: 1 << 6) }
    static var hasFragment:             Self { Self(rawValue: 1 << 7) }

    static var hasUser:                 Self { Self(rawValue: 1 << 8) }
    static var hasPassword:             Self { Self(rawValue: 1 << 9) }

    // Frequently used flags for compatibility
    static var isDecomposable:          Self { Self(rawValue: 1 << 10) }
    static var hasOldNetLocation:       Self { Self(rawValue: 1 << 11) }

    static var isFileURL:               Self { Self(rawValue: 1 << 12) }
    static var isFileReferenceURL:      Self { Self(rawValue: 1 << 13) }
    static var hasDirectoryPath:        Self { Self(rawValue: 1 << 14) }
    static var hasEncodedPath:          Self { Self(rawValue: 1 << 15) }

    static var hasNonUTF8Encoding:      Self { Self(rawValue: 1 << 16) }
    static var isIPLiteral:             Self { Self(rawValue: 1 << 17) }
    static var shouldEncodeUser:        Self { Self(rawValue: 1 << 18) }
    static var shouldEncodePassword:    Self { Self(rawValue: 1 << 19) }
    static var shouldEncodeHost:        Self { Self(rawValue: 1 << 20) }
    static var shouldEncodePath:        Self { Self(rawValue: 1 << 21) }
    static var shouldEncodeQuery:       Self { Self(rawValue: 1 << 22) }
    static var shouldEncodeFragment:    Self { Self(rawValue: 1 << 23) }

    // WHATWG URL special schemes (ftp, file, http, https, ws, wss)
    static var hasSpecialScheme:         Self { Self(rawValue: 1 << 24) }

    // Flags that are guaranteed to be set in a canonical file URL
    static var fileImplFlags: Self { [.init(type: .file), .hasOldPath, .isDecomposable] }
}
#endif

extension _URLFlags {
    init(type: _URLImplType) {
        self.init(rawValue: type.rawValue)
    }

    // Swift URL only stores the fully-encoded URL string, so the presence of
    // these "should" encode flags imply that those components were encoded.
    static var didEncodeUser:       Self { .shouldEncodeUser }
    static var didEncodePassword:   Self { .shouldEncodePassword }
    static var didEncodeHost:       Self { .shouldEncodeHost }
    static var didEncodePath:       Self { .shouldEncodePath }
    static var didEncodeQuery:      Self { .shouldEncodeQuery }
    static var didEncodeFragment:   Self { .shouldEncodeFragment }
}

private extension _URLFlags {
    mutating func set(_ flags: _URLFlags, _ value: Bool) {
        if value { insert(flags) } else { remove(flags) }
    }
}

internal struct _URLInfo: _URLParseable, _URLHeader {
    static var maxStringLength: Int { Int.max }
    var string: String
    var flags: _URLFlags = []

    // Ranges are valid for the string's UTF8 bytes
    var schemeRange:    Range<Int> = 0..<0
    var hostRange:      Range<Int> = 0..<0
    var portRange:      Range<Int> = 0..<0
    var pathRange:      Range<Int> = 0..<0
    var queryRange:     Range<Int> = 0..<0
    var fragmentRange:  Range<Int> = 0..<0
    var userRange:      Range<Int> = 0..<0
    var passwordRange:  Range<Int> = 0..<0

    var hasScheme: Bool     { flags.contains(.hasScheme) }
    var hasUser: Bool       { flags.contains(.hasUser) }
    var hasPassword: Bool   { flags.contains(.hasPassword) }
    var hasHost: Bool       { flags.contains(.hasHost) }
    var hasPort: Bool       { flags.contains(.hasPort) }
    var hasPath: Bool       { true } // Path always exists
    var hasQuery: Bool      { flags.contains(.hasQuery) }
    var hasFragment: Bool   { flags.contains(.hasFragment) }

    mutating func setOriginalString(_ string: String) {
        self.string = string
    }

    mutating func setEncodedString(_ string: String) {
        // This function is used by CFURL to set an additional encoded string.
        // Since URL only ever stores one string (which may be encoded), this
        // function should never be called.
        fatalError("Unreachable")
    }

    func withSpan<R>(_ block: (borrowing Span<UInt8>) -> R) -> R {
        var s = string
        return s.withUTF8 { block($0.span) }
    }

    private func substring(_ range: Range<Int>) -> Substring {
        let start = string.utf8.index(string.startIndex, offsetBy: range.startIndex)
        let end = string.utf8.index(string.startIndex, offsetBy: range.endIndex)
        return string[start..<end]
    }

    var scheme: Substring? {
        flags.contains(.hasScheme) ? substring(schemeRange) : nil
    }

    var user: Substring? {
        flags.contains(.hasUser) ? substring(userRange) : nil
    }

    var password: Substring? {
        flags.contains(.hasPassword) ? substring(passwordRange) : nil
    }

    var host: Substring? {
        flags.contains(.hasHost) ? substring(hostRange) : nil
    }

    var portString: Substring? {
        flags.contains(.hasPort) ? substring(portRange) : nil
    }

    var port: Int? {
        portString.flatMap { Int($0) }
    }

    var path: Substring {
        substring(pathRange)
    }

    var query: Substring? {
        flags.contains(.hasQuery) ? substring(queryRange) : nil
    }

    var fragment: Substring? {
        flags.contains(.hasFragment) ? substring(fragmentRange) : nil
    }

    static func parse(
        string: String,
        encodingInvalidCharacters: Bool
    ) -> _URLInfo? {
        var info = _URLInfo(string: string)
        var flags: _URLFlags = []
        var s = string
        return s.withUTF8 {
            guard URL.parse(
                UTF8.self,
                span: $0.span,
                flags: &flags,
                into: &info,
                allowEncoding: encodingInvalidCharacters,
                useModernParsing: true
            ) else {
                return nil
            }
            info.flags = flags
            return info
        }
    }
}

// MARK: - File path parsing

extension _URLInfo {
    @inline(__always)
    private static func filePathInfo(string: String, flags: _URLFlags) -> _URLInfo {
        // String is the fully-encoded URL string such as "file:///path"
        let schemeRange: Range<Int>
        let hostRange: Range<Int>
        let pathRange: Range<Int>
        if flags.contains(.hasScheme) {
            schemeRange = 0..<4 // "file"
            hostRange = 7..<7 // Empty host in "file:///path"
            pathRange = 7..<string.utf8.count
        } else {
            // Relative path only
            schemeRange = 0..<0
            hostRange = 0..<0
            pathRange = 0..<string.utf8.count
        }
        return _URLInfo(
            string: string,
            flags: flags,
            schemeRange: schemeRange,
            hostRange: hostRange,
            portRange: 0..<0,
            pathRange: pathRange,
            queryRange: 0..<0,
            fragmentRange: 0..<0,
            userRange: 0..<0,
            passwordRange: 0..<0
        )
    }

    private static func resolveBaseURL(_ base: URL?, updating flags: inout _URLFlags) -> URL? {
        if flags.contains(.hasScheme) {
            // Absolute file path, drop the base URL
            return nil
        }
        // Relative file path
        if let base = base?.absoluteURL {
            if base.isFileURL {
                flags.insert(.isFileURL)
            }
            return base
        }
        #if !NO_FILESYSTEM && !hasFeature(Embedded)
        if let cwd = URL.currentDirectoryOrNil() {
            flags.insert(.isFileURL)
            return cwd
        }
        #endif
        return nil
    }

    static func parse(
        filePath: String,
        pathStyle: URL.PathStyle,
        isDirectory: Bool,
        relativeTo base: URL?
    ) -> (info: _URLInfo, baseURL: URL?) {
        var flags = _URLFlags.fileImplFlags
        guard !filePath.isEmpty else {
            flags.insert(.hasDirectoryPath)
            let base = resolveBaseURL(base, updating: &flags)
            return (filePathInfo(string: "./", flags: flags), base)
        }

        let urlString = switch pathStyle {
        case .posix: URL.parsePOSIXPath(filePath, flags: &flags, isDirectory: isDirectory)
        case .windows: URL.parseWindowsPath(filePath, flags: &flags, isDirectory: isDirectory)
        }

        let base = resolveBaseURL(base, updating: &flags)
        return (filePathInfo(string: urlString, flags: flags), base)
    }

    static func parse(
        fileSystemRepresentation: UnsafePointer<Int8>,
        length: Int,
        isDirectory: Bool,
        relativeTo base: URL?
    ) -> (info: _URLInfo, baseURL: URL?) {
        var flags = _URLFlags.fileImplFlags
        guard length > 0 else {
            flags.insert(.hasDirectoryPath)
            let base = resolveBaseURL(base, updating: &flags)
            return (filePathInfo(string: "./", flags: flags), base)
        }

#if os(Windows)
        // Like the Windows file path parser: "\" is a separator, and an absolute path like "C:/" is standardized to "/C:/". Leave room for that "/" and for a trailing "/".
        let urlString = withUnsafeTemporaryAllocation(of: UInt8.self, capacity: length + 2) { buffer in
            fileSystemRepresentation.withMemoryRebound(to: UInt8.self, capacity: length) {
                (buffer.baseAddress! + 1).initialize(from: $0, count: length)
            }
            for i in 1...length where buffer[i] == ._backslash {
                buffer[i] = ._slash
            }
            var start = 1
            if length >= 3 && buffer[1].isAlpha && (buffer[2] == ._colon || buffer[2] == ._pipe) && buffer[3] == ._slash {
                buffer[0] = ._slash
                buffer[2] = ._colon
                start = 0
            }
            let pathBuffer = UnsafeMutableBufferPointer(rebasing: buffer[start...])
            let finalLength = URL.finalPathLength(
                updating: pathBuffer,
                currentLength: length + 1 - start,
                flags: &flags,
                isDirectory: isDirectory
            )
            let path = pathBuffer.span.extracting(first: finalLength)
            return URL.parseFinalFileSystemRepresentation(path: path, flags: &flags, compatibility: .swiftURL)
        }
#else
        let urlString = withUnsafeTemporaryAllocation(of: UInt8.self, capacity: length + 1) { buffer in
            fileSystemRepresentation.withMemoryRebound(to: UInt8.self, capacity: length) {
                buffer.baseAddress!.initialize(from: $0, count: length)
            }
            let finalLength = URL.finalPathLength(
                updating: buffer,
                currentLength: length,
                flags: &flags,
                isDirectory: isDirectory
            )
            let path = buffer.span.extracting(first: finalLength)
            return URL.parseFinalFileSystemRepresentation(path: path, flags: &flags, compatibility: .swiftURL)
        }
#endif

        let base = resolveBaseURL(base, updating: &flags)
        return (filePathInfo(string: urlString, flags: flags), base)
    }
}


// MARK: - Updating _URLInfo

extension _URLInfo {
    func inserting(flags: _URLFlags) -> _URLInfo {
        var result = self
        result.flags.formUnion(flags)
        return result
    }

    enum PathEncodingState {
        case notEncoded
        case encoded
        case unknown
    }

    func replacingPath(
        capacity: Int,
        initializingWith initializer: (
            _ newPath: inout OutputSpan<UInt8>
        ) -> PathEncodingState
    ) -> _URLInfo {
        withSpan { stringSpan in
            // Values the String closure reports back to us
            var pathLength = 0
            var hasAbsolutePath = false
            var hasDirectoryPath = false
            var hasEncodedPath = false

            let newCapacity = stringSpan.count - pathRange.count + capacity
            let newString = String(unsafeUninitializedCapacity: newCapacity) { buffer in
                var writeIndex = buffer.initialize(
                    fromSpan: stringSpan.extracting(..<pathRange.startIndex)
                )

                let reserved = UnsafeMutableBufferPointer(
                    rebasing: buffer[writeIndex..<writeIndex + capacity]
                )
                var pathOutputSpan = OutputSpan(buffer: reserved, initializedCount: 0)
                let encodingState = initializer(&pathOutputSpan)

                // Scope the borrow of `pathOutputSpan` so we can finalize (consume it) below
                do {
                    let path = pathOutputSpan.span
                    hasAbsolutePath = (path.first == ._slash)
                    hasDirectoryPath = path.hasDirectoryPath
                    hasEncodedPath = switch encodingState {
                    case .notEncoded: false
                    case .encoded: true
                    case .unknown: path.contains(UInt8(ascii: "%"))
                    }
                    assert(hasEncodedPath == path.contains(UInt8(ascii: "%")))
                }

                pathLength = pathOutputSpan.finalize(for: reserved)
                writeIndex += pathLength
                return buffer[writeIndex...].initialize(
                    fromSpan: stringSpan.extracting(pathRange.endIndex...)
                )
            }

            var flags = flags
            if hasAbsolutePath {
                flags.insert([.hasOldPath, .isDecomposable])
            } else if pathLength == 0 {
                flags.set(.hasOldPath, flags.contains(.hasOldNetLocation))
            } else {
                flags.set(.hasOldPath, flags.contains(.isDecomposable))
            }
            flags.set(.hasDirectoryPath, hasDirectoryPath)
            flags.set(.hasEncodedPath, hasEncodedPath)
            // Remove all .didEncode flags since we're treating this
            // as a new, validly percent-encoded (UTF8) URL string.
            flags.remove([
                .hasNonUTF8Encoding,
                .didEncodeUser, .didEncodePassword, .didEncodeHost,
                .didEncodePath, .didEncodeQuery, .didEncodeFragment
            ])

            let pathDelta = pathLength - pathRange.count

            var result = self
            result.string = newString
            result.flags = flags
            result.pathRange = pathRange.extended(by: pathDelta)

            // Shift the query and fragment ranges to account for the new path
            if flags.contains(.hasQuery) {
                result.queryRange = queryRange.shifted(by: pathDelta)
            }
            if flags.contains(.hasFragment) {
                result.fragmentRange = fragmentRange.shifted(by: pathDelta)
            }

            // We should have the exact same ranges and flags if we re-parse
            assert(result.isEquivalent(to: _URLInfo.parse(string: newString, encodingInvalidCharacters: false)))
            return result
        }
    }

    private func isEquivalent(to other: _URLInfo?) -> Bool {
        guard let other else { return false }
        // Don't include the Impl type flags or flags that might depend
        // on the base URL such as .isFileURL and .isFileReferenceURL.
        let flagsToIgnore: _URLFlags = [.implTypeMask, .isFileURL, .isFileReferenceURL]
        return string == other.string
        && flags.subtracting(flagsToIgnore) == other.flags.subtracting(flagsToIgnore)
        && schemeRange == other.schemeRange
        && hostRange == other.hostRange
        && portRange == other.portRange
        && pathRange == other.pathRange
        && queryRange == other.queryRange
        && fragmentRange == other.fragmentRange
        && userRange == other.userRange
        && passwordRange == other.passwordRange
    }

    func appendingTrailingSlash() -> _URLInfo {
        withSpan { stringSpan in
            let path = stringSpan.extracting(pathRange)
            guard path.last != ._slash else {
                return self
            }
            return replacingPath(capacity: path.count + 1) { newPath in
                newPath._append(copying: path)
                newPath.append(._slash)
                return flags.contains(.hasEncodedPath) ? .encoded : .notEncoded
            }
        }
    }
}

private extension Range<Int> {
    func extended(by delta: Int) -> Range<Int> {
        lowerBound..<(upperBound + delta)
    }

    func shifted(by delta: Int) -> Range<Int> {
        (lowerBound + delta)..<(upperBound + delta)
    }
}

// MARK: - Original string

extension _URLInfo {
    var originalString: String {
        if flags.isDisjoint(with: [
            .didEncodeUser, .didEncodePassword, .didEncodeHost,
            .didEncodePath, .didEncodeQuery, .didEncodeFragment
        ]) {
            return string
        }
        return withSpan { stringSpan in
            String(_capacity: stringSpan.count) { original in
                // Components flagged `.didEncode` were escaped by the parser, which never leaves a bare "%", so decoding can't fail.
                @inline(__always)
                func decodeAndAppend(_ range: Range<Int>) {
                    URLEncoder.percentDecodeValidUnchecked(
                        input: stringSpan.extracting(range),
                        output: &original
                    )
                }

                if hasScheme {
                    original._append(copying: stringSpan.extracting(schemeRange))
                    original.append(UInt8(ascii: ":"))
                }
                if hasHost {
                    original.append(UInt8(ascii: "/"))
                    original.append(UInt8(ascii: "/"))
                }
                if hasUser {
                    if flags.contains(.didEncodeUser) {
                        decodeAndAppend(userRange)
                    } else {
                        original._append(copying: stringSpan.extracting(userRange))
                    }
                    if hasPassword {
                        original.append(UInt8(ascii: ":"))
                        if flags.contains(.didEncodePassword) {
                            decodeAndAppend(passwordRange)
                        } else {
                            original._append(copying: stringSpan.extracting(passwordRange))
                        }
                    }
                    original.append(UInt8(ascii: "@"))
                }
                if hasHost {
                    if !flags.contains(.didEncodeHost) {
                        original._append(copying: stringSpan.extracting(hostRange))
                    } else {
                        let shouldPercentDecode = (
                            !flags.contains(.hasSpecialScheme) || flags.contains(.isIPLiteral) || !RFC3986Parser.supportsIDNA
                        )
                        if shouldPercentDecode {
                            decodeAndAppend(hostRange)
                        } else {
                            original._append(copying: stringSpan.extracting(hostRange))
                        }
                    }
                }
                if hasPort {
                    original.append(UInt8(ascii: ":"))
                    original._append(copying: stringSpan.extracting(portRange))
                }
                if flags.contains(.didEncodePath) {
                    decodeAndAppend(pathRange)
                } else {
                    original._append(copying: stringSpan.extracting(pathRange))
                }
                if hasQuery {
                    original.append(UInt8(ascii: "?"))
                    if flags.contains(.didEncodeQuery) {
                        decodeAndAppend(queryRange)
                    } else {
                        original._append(copying: stringSpan.extracting(queryRange))
                    }
                }
                if hasFragment {
                    original.append(UInt8(ascii: "#"))
                    if flags.contains(.didEncodeFragment) {
                        decodeAndAppend(fragmentRange)
                    } else {
                        original._append(copying: stringSpan.extracting(fragmentRange))
                    }
                }
            }
        }
    }
}
