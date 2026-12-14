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

#if canImport(Darwin)
import Darwin
#elseif canImport(Android)
@preconcurrency import Android
#elseif canImport(Glibc)
@preconcurrency import Glibc
#elseif canImport(Musl)
@preconcurrency import Musl
#elseif os(Windows)
import WinSDK
#elseif os(WASI)
@preconcurrency import WASILibc
#elseif os(Emscripten)
@preconcurrency import EmscriptenLibc
#elseif canImport(string_h)
import string_h
#elseif canImport(_FoundationEmbeddedExtras)
import _FoundationEmbeddedExtras
#endif

#if FOUNDATION_FRAMEWORK
internal import _ForSwiftFoundation
internal import Synchronization
#if canImport(os) && !hasFeature(Embedded)
internal import os
#endif
#endif

/// `_URL` provides the newer, faster Swift implementation for `URL`.
///
/// Outside of `FOUNDATION_FRAMEWORK`, `_URL` will provide the sole implementation
/// for `URL`. In `FOUNDATION_FRAMEWORK`, there is an additional class to handle `NSURL`
/// subclassing and bridging from ObjC.
///
/// - Note: For functions returning `URL?`, a `nil` return value allows `struct URL` to return `self` without creating a new struct.
final class _URL: Sendable {
    private let _info: _URLInfo
    private let _baseURL: URL._Impl?

    #if FOUNDATION_FRAMEWORK
    // Note: We use a lock instead of a lazy var to ensure that we always
    // bridge to the same NSURL even if the URL was copied across threads.
    private let _nsurlLock = Mutex<NSURL?>(nil)
    private var _nsurl: NSURL {
        return _nsurlLock.withLock {
            if let nsurl = $0 { return nsurl }
            let nsurl = _swiftCFURL() as NSURL
            $0 = nsurl
            return nsurl
        }
    }
    #endif

    private init(_info: _URLInfo, _baseURL: URL._Impl?) {
        // We shouldn't be passing a base URL if we have a scheme
        assert(_baseURL == nil || !_info.hasScheme)
        self._info = _info
        self._baseURL = _baseURL
    }
}

#if FOUNDATION_FRAMEWORK
extension _URL: _URLProtocol {}
#endif

private func hasTrailingSeparator(_ path: String) -> Bool {
    #if os(Windows)
    path.utf8.last == ._backslash || path.utf8.last == ._slash
    #else
    path.utf8.last == ._slash
    #endif
}

extension _URL {
    private var url: URL {
        URL(self)
    }

    private var flags: _URLFlags {
        _info.flags
    }

    private func replacing(info: _URLInfo) -> _URL {
        _URL(_info: info, _baseURL: _baseURL)
    }

    @inline(__always)
    private convenience init(info: _URLInfo, relativeTo base: URL?) {
        let _base = info.hasScheme ? nil : base?.absoluteURL._url
        if let _base, _base.isFileURL {
            self.init(_info: info.inserting(flags: .isFileURL), _baseURL: _base)
        } else {
            self.init(_info: info, _baseURL: _base)
        }
    }

    private convenience init(url: _URL) {
        self.init(_info: url._info, _baseURL: url._baseURL)
    }

    private convenience init?(_ string: String, relativeTo base: URL? = nil, encodingInvalidCharacters: Bool = true) {
        guard let parseInfo = _URLInfo.parse(
            string: string,
            encodingInvalidCharacters: encodingInvalidCharacters
        ) else {
            return nil
        }
        self.init(info: parseInfo, relativeTo: base)
    }

    convenience init?(string: String) {
        guard !string.isEmpty else { return nil }
        self.init(string)
    }
    
    convenience init?(string: String, relativeTo base: URL?) {
        guard !string.isEmpty else { return nil }
        self.init(string, relativeTo: base)
    }
    
    convenience init?(string: String, encodingInvalidCharacters: Bool) {
        guard !string.isEmpty else { return nil }
        self.init(string, encodingInvalidCharacters: encodingInvalidCharacters)
    }

    convenience init?(stringOrEmpty: String, relativeTo base: URL?) {
        self.init(stringOrEmpty, relativeTo: base)
    }

    convenience init(fileURLWithPath path: String, isDirectory: Bool, relativeTo base: URL?) {
        self.init(
            filePath: path.isEmpty ? "." : path,
            directoryHint: isDirectory ? .isDirectory : .notDirectory,
            relativeTo: base
        )
    }
    
    convenience init(fileURLWithPath path: String, relativeTo base: URL?) {
        self.init(
            filePath: path.isEmpty ? "." : path,
            directoryHint: hasTrailingSeparator(path) ? .isDirectory : .checkFileSystem,
            relativeTo: base
        )
    }
    
    convenience init(fileURLWithPath path: String, isDirectory: Bool) {
        self.init(
            filePath: path.isEmpty ? "." : path,
            directoryHint: isDirectory ? .isDirectory : .notDirectory
        )
    }
    
    convenience init(fileURLWithPath path: String) {
        self.init(
            filePath: path.isEmpty ? "." : path,
            directoryHint: hasTrailingSeparator(path) ? .isDirectory : .checkFileSystem
        )
    }

    convenience init(filePath path: String, directoryHint: URL.DirectoryHint = .inferFromPath, relativeTo base: URL? = nil) {
        self.init(filePath: path, pathStyle: URL.defaultPathStyle, directoryHint: directoryHint, relativeTo: base)
    }

    private convenience init(filePath path: String, pathStyle: URL.PathStyle, directoryHint: URL.DirectoryHint = .inferFromPath, relativeTo base: URL? = nil) {
        #if FOUNDATION_FRAMEWORK
        var path = path
        // Linked-on-or-after check for apps which incorrectly pass a full URL
        // string with a scheme. In the old implementation, this could work
        // rarely if the app immediately called .appendingPathComponent(_:),
        // which used to accidentally interpret a relative path starting with
        // "scheme:" as an absolute "scheme:" URL string.
        if URL.compatibility1 {
            // Best-effort fixes for lowercase "http(s)" and "file" schemes
            enum SchemeMisuse { case http, file(String), none }
            let misuse: SchemeMisuse = path.withUTF8 { utf8 in
                let span = utf8.span
                if span.starts(with: "http:") || span.starts(with: "https:") {
                    return .http
                }
                if span.starts(with: "file:") {
                    return .file(span.extracting(droppingFirst: 5).slashCompressedString())
                }
                return .none
            }
            switch misuse {
            case .http:
                #if FOUNDATION_FRAMEWORK && !hasFeature(Embedded)
                URL.logger.error("API MISUSE: URL(filePath:) called with an HTTP URL string. Using URL(string:) instead.")
                #endif
                // Drop any base URL since we have an HTTP scheme
                if let url = _URL(string: path) {
                    self.init(url: url)
                    return
                }
                // Fall through to file path handling
            case .file(let compressed):
                #if FOUNDATION_FRAMEWORK && !hasFeature(Embedded)
                URL.logger.error("API MISUSE: URL(filePath:) called with a \"file:\" scheme. Input must only contain a path. Dropping \"file:\" scheme.")
                #endif
                path = compressed
            case .none:
                break
            }
        }
        #endif // FOUNDATION_FRAMEWORK

        var directoryHint = directoryHint
        if directoryHint == .checkFileSystem {
            #if NO_FILESYSTEM
            directoryHint = .inferFromPath
            #else
            // Don't check the file system using a path
            // style that doesn't match the current OS.
            if pathStyle != URL.defaultPathStyle {
                directoryHint = .inferFromPath
            }
            #endif
        }

        func hasTrailingSeparator() -> Bool {
            path.utf8.last == ._slash || (pathStyle == .windows && path.utf8.last == ._backslash)
        }

        let isDirectory: Bool? = switch directoryHint {
        case .isDirectory: true
        case .notDirectory: false
        case .checkFileSystem: nil
        case .inferFromPath: hasTrailingSeparator()
        }

        var (info, base) = _URLInfo.parse(
            filePath: path,
            pathStyle: pathStyle,
            // Strip the trailing slash if we're checking the file system
            isDirectory: isDirectory ?? false,
            relativeTo: base
        )

        #if NO_FILESYSTEM
        self.init(info: info, relativeTo: base)
        #else
        if isDirectory != nil || path.isEmpty {
            self.init(info: info, relativeTo: base)
            return
        }

        // Now we must check the file system
        let url = _URL(info: info, relativeTo: base)
        let resourceIsDirectory = url.checkResourceIsDirectory()
        if resourceIsDirectory == false || (resourceIsDirectory == nil && !hasTrailingSeparator()) {
            self.init(url: url)
            return
        }

        // Checked the file system and path points to a directory, or
        // it's non-existent and we're honoring the trailing slash.
        self.init(url: url.appendingTrailingSlash())
        #endif
    }

    convenience init?(dataRepresentation: Data, relativeTo base: URL?, isAbsolute: Bool) {
        guard !dataRepresentation.isEmpty else { return nil }
        var info: _URLInfo?
        if let string = String(data: dataRepresentation, encoding: .utf8) {
            info = _URLInfo.parse(string: string, encodingInvalidCharacters: true)
        }
        if info == nil, let string = String(data: dataRepresentation, encoding: .isoLatin1) {
            info = _URLInfo.parse(
                string: string,
                encodingInvalidCharacters: true
            )?.inserting(flags: .hasNonUTF8Encoding)
        }
        guard let info else {
            return nil
        }
        if isAbsolute && base != nil {
            self.init(url: _URL(info: info, relativeTo: base)._absoluteURL)
        } else {
            self.init(info: info, relativeTo: base)
        }
    }
    
    convenience init(fileURLWithFileSystemRepresentation path: UnsafePointer<Int8>, isDirectory: Bool, relativeTo base: URL?) {
        let (info, base) = _URLInfo.parse(
            fileSystemRepresentation: path,
            length: strlen(path),
            isDirectory: isDirectory,
            relativeTo: base
        )
        self.init(info: info, relativeTo: base)
    }

    // MARK: - Strings, Data, and URLs

    var dataRepresentation: Data {
        let encoding: String.Encoding = flags.contains(.hasNonUTF8Encoding) ? .isoLatin1 : .utf8
        guard let result = _info.originalString.data(using: encoding) else {
            fatalError("Could not convert URL string to data using \(encoding)")
        }
        return result
    }

    var relativeString: String {
        _info.string
    }

    var absoluteString: String {
        guard let base = _baseURL else {
            return relativeString
        }
        #if FOUNDATION_FRAMEWORK
        guard let base = base as? _URL ?? _URL(base.relativeString) else {
            return relativeString
        }
        #endif
        let relativeInfo = _info
        let baseInfo = base._info
        return relativeInfo.withSpan { relativeSpan in
            return baseInfo.withSpan { baseSpan in
                // We may need to prepend a "/" to a relative path
                let maxLength = baseSpan.count + 1 + relativeSpan.count
                return withUnsafeTemporaryAllocation(of: UInt8.self, capacity: maxLength) { absoluteBuffer in
                    let length = resolveURLBuffers(
                        relativeSpan: relativeSpan,
                        relativeHeader: relativeInfo,
                        baseSpan: baseSpan,
                        baseHeader: baseInfo,
                        into: absoluteBuffer,
                        useRFC1808: false
                    )
                    return String(decoding: absoluteBuffer[..<length], as: UTF8.self)
                }
            }
        }
    }

    var baseURL: URL? {
        _baseURL.map(URL.init)
    }

    private var _absoluteURL: _URL {
        guard _baseURL != nil else { return self }
        return _URL(absoluteString) ?? self
    }

    var absoluteURL: URL? {
        guard _baseURL != nil else { return nil }
        return _absoluteURL.url
    }

    // MARK: - Components

    var scheme: String? {
        _info.scheme.map(String.init) ?? _baseURL?.scheme
    }

    var isFileURL: Bool {
        flags.contains(.isFileURL)
    }

    // True for an absolute file URL created via a file path initializer
    private var isCanonicalFileURL: Bool {
        flags.intersection([.implTypeMask, .hasScheme]) == [_URLFlags(type: .file), .hasScheme]
    }

    internal var hasAuthority: Bool {
        flags.contains(.hasHost)
    }

    var user: String? {
        user(percentEncoded: false)
    }

    func user(percentEncoded: Bool) -> String? {
        guard hasAuthority else {
            return _baseURL?.user(percentEncoded: percentEncoded)
        }
        guard let user = _info.user.map(String.init) else {
            return nil
        }
        return percentEncoded ? user : URLEncoder.percentDecode(string: user)
    }
    
    var password: String? {
        password(percentEncoded: true)
    }

    func password(percentEncoded: Bool) -> String? {
        guard hasAuthority else  {
            return _baseURL?.password(percentEncoded: percentEncoded)
        }
        guard let password = _info.password.map(String.init) else {
            return nil
        }
        return percentEncoded ? password : URLEncoder.percentDecode(string: password)
    }

    var host: String? {
        host(percentEncoded: false)
    }

    func host(percentEncoded: Bool) -> String? {
        guard hasAuthority else {
            return _baseURL?.host(percentEncoded: percentEncoded)
        }

        // According to RFC 3986, a host always exists if there is an authority
        // component, it just might be empty. However, the old implementation
        // of URL.host() returned nil for URLs like "https:///", and apps rely
        // on this behavior, so keep it for bincompat.
        guard flags.contains(.hasOldNetLocation) else {
            return nil
        }

        guard let encodedHost = _info.host.map(String.init) else {
            return nil
        }

        let requestedHost: String? = {
            let idnaEncoded = (
                flags.contains([.didEncodeHost, .hasSpecialScheme]) &&
                !flags.contains(.isIPLiteral) &&
                RFC3986Parser.supportsIDNA
            )
            if percentEncoded {
                if !idnaEncoded {
                    return encodedHost
                }
                // Now we need to IDNA-decode, then percent-encode
                guard let decoded = RFC3986Parser.IDNADecodeHost(encodedHost) else {
                    return encodedHost
                }
                // The decoded host does not contain percent-escapes or
                // else the initial IDNA-encoding would have failed.
                return URLEncoder.percentEncode(
                    string: decoded,
                    component: .host,
                    skipAlreadyEncoded: false
                )
            } else if idnaEncoded {
                // Return IDNA-encoded host, which is technically not percent-encoded
                return encodedHost
            } else {
                return URLEncoder.percentDecode(string: encodedHost, excludingASCII: .null)
            }
        }()

        guard let requestedHost else {
            return nil
        }

        if flags.contains(.isIPLiteral) {
            // Strip square brackets to be compatible with old URL.host behavior
            let start = requestedHost.utf8.index(after: requestedHost.startIndex)
            let end = requestedHost.utf8.index(before: requestedHost.endIndex)
            return String(requestedHost[start..<end])
        } else {
            return requestedHost
        }
    }

    var port: Int? {
        hasAuthority ? _info.port : _baseURL?.port
    }

    // MARK: - Path Info

    private var pathIsEmpty: Bool {
        _info.pathRange.isEmpty
    }

    private var hasEncodedPath: Bool {
        flags.contains(.hasEncodedPath)
    }

//    // Note: Doesn't work due to lifetime issues
//    private var pathSpan: Span<UInt8> {
//        @_lifetime(borrow self)
//        borrowing get {
//            let span = _info.pathSpan
//            return _overrideLifetime(span, borrowing: self)
//        }
//    }

    private func withPathSpan<R>(_ block: (borrowing Span<UInt8>) -> R) -> R {
        var s = _info.string
        return s.withUTF8 { buffer in
            block(buffer.span.extracting(_info.pathRange))
        }
    }

    // Closure since we may depend on the lifetime of the absolute URL created
    private func withAbsolutePathSpan<R>(_ block: (borrowing Span<UInt8>) -> R) -> R {
        if _baseURL == nil {
            return withPathSpan(block)
        }
        return _absoluteURL.withPathSpan(block)
    }

    // Behaves like `var path` but without resolving against the base
    var relativePath: String {
        withPathSpan { pathSpan in
            if isFileURL {
                return Self.fileSystemPath(for: pathSpan, isKnownUnencoded: !hasEncodedPath)
            }
            let path = pathSpan
            return String(unsafeUninitializedCapacity: path.count) { buffer in
                guard var pathLength = URLEncoder.percentDecodeUnchecked(
                    input: path,
                    output: buffer
                ) else {
                    return 0
                }
                // Don't check root length for non-file URLs
                while pathLength > 1 && buffer[pathLength - 1] == ._slash {
                    pathLength -= 1
                }
                return pathLength
            }
        }
    }

    internal func relativePath(percentEncoded: Bool) -> String {
        let path = String(_info.path)
        return percentEncoded ? path : URLEncoder.percentDecode(string: path) ?? ""
    }

    internal func absolutePath(percentEncoded: Bool) -> String {
        if _baseURL == nil {
            return relativePath(percentEncoded: percentEncoded)
        }
        return _absoluteURL.relativePath(percentEncoded: percentEncoded)
    }

    var path: String {
        if isFileURL {
            return fileSystemPath
        }
        return withAbsolutePathSpan { absolutePath in
            String(unsafeUninitializedCapacity: absolutePath.count) { buffer in
                guard var pathLength = URLEncoder.percentDecodeUnchecked(
                    input: absolutePath,
                    output: buffer
                ) else {
                    return 0
                }
                while pathLength > 1 && buffer[pathLength - 1] == ._slash {
                    pathLength -= 1
                }
                return pathLength
            }
        }
    }

    func path(percentEncoded: Bool) -> String {
        absolutePath(percentEncoded: percentEncoded)
    }

    var query: String? {
        query(percentEncoded: true)
    }

    func query(percentEncoded: Bool) -> String? {
        guard let query = _info.query.map(String.init) else {
            if !hasAuthority && pathIsEmpty {
                return _baseURL?.query(percentEncoded: percentEncoded)
            }
            return nil
        }
        return percentEncoded ? query : URLEncoder.percentDecode(string: query)
    }
    
    var fragment: String? {
        fragment(percentEncoded: true)
    }

    func fragment(percentEncoded: Bool) -> String? {
        guard let fragment = _info.fragment.map(String.init) else {
            return nil
        }
        return percentEncoded ? fragment : URLEncoder.percentDecode(string: fragment)
    }

    // MARK: - File Paths

    private static func fileSystemPath(
        for urlPath: borrowing Span<UInt8>,
        isKnownUnencoded: Bool = false,
        stripTrailingSlashes: Bool = true
    ) -> String {
        #if os(Windows)
        windowsFilePath(for: urlPath, isKnownUnencoded: isKnownUnencoded, stripTrailingSlashes: stripTrailingSlashes)
        #else
        posixFilePath(for: urlPath, isKnownUnencoded: isKnownUnencoded, stripTrailingSlashes: stripTrailingSlashes)
        #endif
    }

    private static func posixFilePath(
        for urlPath: borrowing Span<UInt8>,
        isKnownUnencoded: Bool = false,
        stripTrailingSlashes: Bool = true
    ) -> String {
        guard !urlPath.isEmpty else {
            return ""
        }
        return String(unsafeUninitializedCapacity: urlPath.count) { outBuffer in
            var pathLength = if isKnownUnencoded {
                outBuffer.initialize(fromSpan: urlPath)
            } else {
                URLEncoder.percentDecodeUnchecked(
                    input: urlPath,
                    output: outBuffer,
                    excludingASCII: .posixPath // Don't decode "%00" or "%2F"
                ) ?? 0
            }

            if stripTrailingSlashes {
                // Strip trailing slashes up to the root prefix
                let rootLength = rootLength(pathBuffer: UnsafeBufferPointer(outBuffer), length: pathLength)
                while pathLength > rootLength && outBuffer[pathLength - 1] == ._slash {
                    pathLength -= 1
                }
            }
            return pathLength
        }
    }

    private static func windowsFilePath(
        for urlPath: borrowing Span<UInt8>,
        isKnownUnencoded: Bool = false,
        stripTrailingSlashes: Bool = true
    ) -> String {
        guard !urlPath.isEmpty else {
            return ""
        }
        return String(unsafeUninitializedCapacity: urlPath.count) { outBuffer in
            var rootLength = 0
            var inputStart = 0

            // "C:\" is standardized to "/C:/" on initialization.
            // Strip the leading slash to recover the drive letter root.
            if urlPath.count >= 4,
               urlPath[0] == ._slash,
               urlPath[1].isAlpha,
               urlPath[2] == ._colon,
               urlPath[3] == ._slash {
                rootLength = outBuffer[0...2].initialize(fromSpan: urlPath.extracting(1...3))
                inputStart = 4
            }

            var pathLength: Int
            if isKnownUnencoded {
                pathLength = outBuffer[rootLength...].initialize(
                    fromSpan: urlPath.extracting(inputStart...)
                )
            } else {
                // Percent-decode, excluding "%00", "%2F"
                guard let decodedLength = URLEncoder.percentDecodeUnchecked(
                    input: urlPath.extracting(inputStart...),
                    output: .init(rebasing: outBuffer[rootLength...]),
                    // Using .posixPath (not .windowsPath) because URL(string:)
                    // percent-encodes "\" to "%5C", and clients may expect it
                    // to return decoded.
                    excludingASCII: .posixPath
                ) else {
                    return 0
                }
                pathLength = rootLength + decodedLength
            }

            // Strip trailing slashes if requested
            guard stripTrailingSlashes, outBuffer[pathLength - 1] == ._slash else {
                return pathLength
            }
            if rootLength == 0, outBuffer[0] == ._slash {
                #if os(Windows)
                // Convert forward slashes to backslashes
                for i in 0..<pathLength {
                    if outBuffer[i] == ._slash {
                        outBuffer[i] = ._backslash
                    }
                }
                // Use PathCchSkipRoot to find where the root ends
                rootLength = String(
                    decoding: outBuffer[..<pathLength], as: UTF8.self
                ).withCString(encodedAs: UTF16.self) { pwszPath -> Int in
                    var pRootEnd: PCWSTR?
                    guard PathCchSkipRoot(pwszPath, &pRootEnd) == S_OK, let pRootEnd else {
                        return pathLength
                    }
                    return pRootEnd - pwszPath
                }
                // Convert back to slashes
                for i in 0..<pathLength {
                    if outBuffer[i] == ._backslash {
                        outBuffer[i] = ._slash
                    }
                }
                // TODO: Investigate returning a path with backslashes...
                // ...though it may be too breaking, and would require
                // significant updates to unit tests.
                #else
                // Don't strip any trailing slashes since we
                // might accidentally strip a root backslash.
                return pathLength
                #endif
            }
            while pathLength > rootLength, outBuffer[pathLength - 1] == ._slash {
                pathLength -= 1
            }
            return pathLength
        }
    }

    internal var fileSystemPath: String {
        fileSystemPath()
    }

    internal func fileSystemPath(style: URL.PathStyle = URL.defaultPathStyle) -> String {
        let isKnownUnencoded = _baseURL == nil && !hasEncodedPath
        return withAbsolutePathSpan { absolutePath in
            switch style {
            case .posix: Self.posixFilePath(for: absolutePath, isKnownUnencoded: isKnownUnencoded)
            case .windows: Self.windowsFilePath(for: absolutePath, isKnownUnencoded: isKnownUnencoded)
            }
        }
    }

    func withUnsafeFileSystemRepresentation<ResultType>(_ block: (UnsafePointer<Int8>?) throws -> ResultType) rethrows -> ResultType {
        #if !os(Windows)
        if isCanonicalFileURL {
            return try fileSystemPath.withCString { try block($0) }
        }
        #endif
        return try fileSystemPath.withFileSystemRepresentation { try block($0) }
    }

    var hasDirectoryPath: Bool {
        if !flags.contains(.hasOldPath), let _baseURL {
            return _baseURL.hasDirectoryPath
        }
        return flags.contains(.hasDirectoryPath)
    }

    var pathComponents: [String] {
        withAbsolutePathSpan { absolutePath in
            absolutePath.mapPathComponents(
                root: { _ in "/" },
                component: { span in
                    String(unsafeUninitializedCapacity: span.count) {
                        URLEncoder.percentDecodeUnchecked(input: span, output: $0) ?? 0
                    }
                }
            )
        }
    }

    var lastPathComponent: String {
        withAbsolutePathSpan { path in
            guard !path.isEmpty else {
                return ""
            }
            // Find the last component before decoding to
            // prevent "%2F" from acting as a delimiter.
            let componentRange = path.urlLastPathComponentRange
            guard !componentRange.isEmpty else {
                return "/"
            }
            let component = path.extracting(componentRange)
            // Note: .windowsPath is not used for Windows here because "\"
            // is percent-encoded in URL(string:) initializers, so clients
            // may expect it to return decoded.
            let mask: PercentDecodingASCIIExclusionMask = isFileURL ? .posixPath : .none
            return String(unsafeUninitializedCapacity: component.count) { buffer in
                URLEncoder.percentDecodeUnchecked(
                    input: component,
                    output: buffer,
                    excludingASCII: mask
                ) ?? 0
            }
        }
    }

    var pathExtension: String {
        var s = path
        return s.withUTF8 {
            let path = $0.span
            guard !path.isEmpty else {
                return ""
            }
            let componentRange = path.urlLastPathComponentRange
            guard !componentRange.isEmpty else {
                return ""
            }
            let component = path.extracting(componentRange)
            guard let dotIndex = component.pathExtensionDotIndex else {
                return ""
            }
            let ext = component.extracting((dotIndex + 1)...)
            return String(unsafeUninitializedCapacity: ext.count) { $0.initialize(fromSpan: ext) }
        }
    }

    // MARK: - Helpers for Path Manipulation

    private func replacing(
        path: borrowing Span<UInt8>,
        encodingState: _URLInfo.PathEncodingState
    ) -> URL {
        let info = _info.replacingPath(capacity: path.count) { newPath in
            newPath._append(copying: path)
            return encodingState
        }
        return replacing(info: info).url
    }

    private func replacing(
        path: StaticString,
        encodingState: _URLInfo.PathEncodingState
    ) -> URL {
        let info = _info.replacingPath(capacity: path.utf8CodeUnitCount) { newPath in
            newPath._append(copying: path)
            return encodingState
        }
        return replacing(info: info).url
    }

    // Prepends "./" to a relative path whose first segment would otherwise be mistaken for a scheme (RFC 3986 Section 4.2), or "/." to a path whose leading "//" would otherwise be mistaken for an authority (RFC 3986 Section 3.3).
    private func prependDotSegmentIfNeeded(_ path: inout OutputSpan<UInt8>) {
        precondition(path.freeCapacity >= 2, "prependDotSegmentIfNeeded requires 2 spare bytes")
        guard flags.isDisjoint(with: [.hasScheme, .hasHost]) else {
            return
        }
        let startsWithDoubleSlash = path.span.starts(with: "//")
        let hasColonInFirstSegment = {
            for i in 0..<path.count {
                let byte = path[i]
                if byte == ._slash {
                    return false
                } else if byte == ._colon {
                    return true
                }
            }
            return false
        }()
        guard startsWithDoubleSlash || hasColonInFirstSegment else {
            return
        }
        // Shift path by 2 and prepend "/." or "./"
        path.append(repeating: 0, count: 2)
        for i in (2..<path.count).reversed() {
            path[i] = path[i - 2]
        }
        if startsWithDoubleSlash {
            path[0] = ._slash
            path[1] = ._dot
        } else {
            path[0] = ._dot
            path[1] = ._slash
        }
    }

    private static func withEncodedURLPath<R>(
        for path: borrowing Span<UInt8>,
        encodingSlashes: Bool,
        isFileURL: Bool,
        block: (borrowing Span<UInt8>) -> R
    ) -> R {
        func withPercentEncoded(_ input: UnsafeBufferPointer<UInt8>) -> R {
            return withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 3 * input.count) {
                let length = URLEncoder.percentEncodeUnchecked(
                    input: input,
                    output: $0,
                    component: encodingSlashes ? .pathNoSlash : .path,
                    skipAlreadyEncoded: false
                )
                return block($0.span.extracting(first: length))
            }
        }

        #if FOUNDATION_FRAMEWORK
        if isFileURL {
            let maxFSRSize = 3 * path.count
            return withUnsafeTemporaryAllocation(of: UInt8.self, capacity: maxFSRSize) { fsrBuffer in
                return path.withUnsafeBufferPointer {
                    guard let length = try? $0._decomposed(.hfsPlus, as: UTF8.self, into: fsrBuffer) else {
                        // Decomposition failed, just use the original buffer
                        return withPercentEncoded($0)
                    }
                    return withPercentEncoded(.init(rebasing: fsrBuffer[..<length]))
                }
            }
        }
        #endif

        #if os(Windows)
        return withUnsafeTemporaryAllocation(of: UInt8.self, capacity: path.count) { buffer in
            _ = buffer.initialize(fromSpan: path)
            for i in 0..<buffer.count {
                if buffer[i] == ._backslash {
                    buffer[i] = ._slash
                }
            }
            return withPercentEncoded(.init(buffer))
        }
        #else
        return path.withUnsafeBufferPointer { withPercentEncoded($0) }
        #endif
    }

    // MARK: - Path Manipulation

    func appendingPathComponent(_ pathComponent: String, isDirectory: Bool) -> URL? {
        let directoryHint: URL.DirectoryHint = isDirectory ? .isDirectory : .notDirectory
        return appending(path: pathComponent, directoryHint: directoryHint)
    }
    
    func appendingPathComponent(_ pathComponent: String) -> URL? {
        appending(path: pathComponent, directoryHint: .checkFileSystem)
    }

    func appending<S: StringProtocol>(path: S, directoryHint: URL.DirectoryHint) -> URL? {
        appending(path: path, directoryHint: directoryHint, encodingSlashes: false)
    }

    func appending<S: StringProtocol>(component: S, directoryHint: URL.DirectoryHint) -> URL? {
        // The old .appending(component:) implementation did not actually percent-encode
        // "/" for file URLs as the documentation suggests. Many apps accidentally use
        // .appending(component: "path/with/slashes") instead of using .appending(path:),
        // so changing this behavior would cause breakage.
        if isFileURL {
            return appending(path: component, directoryHint: directoryHint, encodingSlashes: false)
        }
        return appending(path: component, directoryHint: directoryHint, encodingSlashes: true)
    }

    private func appending<S: StringProtocol>(path toAppend: S, directoryHint: URL.DirectoryHint, encodingSlashes: Bool) -> URL? {
        var directoryHint = directoryHint
        if directoryHint == .checkFileSystem {
            #if NO_FILESYSTEM
            directoryHint = .inferFromPath
            #else
            if !isFileURL {
                directoryHint = .inferFromPath
            }
            #endif
        }

        // When encodeSlashes is true, "component/" becomes "component%2F".
        // Since "/" is part of the encoded component, it shouldn't also serve
        // as a directory-ness hint, so treat .inferFromPath as .notDirectory.
        // This matters especially because .inferFromPath is the default, which
        // would otherwise make base.appending(component: "folder/") confusing.
        if encodingSlashes && directoryHint == .inferFromPath {
            directoryHint = .notDirectory
        }

        var stringToAppend = _specialize(toAppend, for: String.self) ?? String(toAppend)
        return stringToAppend.withUTF8 {
            let spanToAppend = $0.span(trailingNullsRemoved: isFileURL)

            func hasTrailingSeparator() -> Bool {
                #if os(Windows)
                spanToAppend.last == ._backslash || spanToAppend.last == ._slash
                #else
                spanToAppend.last == ._slash
                #endif
            }

            let isDirectory: Bool? = switch directoryHint {
            case .isDirectory: true
            case .notDirectory: false
            case .checkFileSystem: nil
            case .inferFromPath: hasTrailingSeparator()
            }

            let url = if !encodingSlashes && strictValidate(path: spanToAppend) {
                // If we're not encoding slashes and the appended component is
                // valid, the resulting path keeps the current encoding state.
                appending(
                    span: spanToAppend,
                    encodingState: hasEncodedPath ? .encoded : .notEncoded,
                    // Strip trailing slashes before checking the file system
                    isDirectory: isDirectory ?? false
                )
            } else {
                // If encodingSlashes is false, we know validation failed above,
                // so we must have encoded the appended path; however, Windows
                // paths may have backslashes that fail strictValidate but are
                // now converted to "/", leaving a possibly un-encoded path.
                Self.withEncodedURLPath(for: spanToAppend, encodingSlashes: encodingSlashes, isFileURL: isFileURL) {
                    #if os(Windows)
                    let state: _URLInfo.PathEncodingState = .unknown
                    #else
                    let state: _URLInfo.PathEncodingState = encodingSlashes ? .unknown : .encoded
                    #endif
                    return appending(
                        span: $0,
                        encodingState: state,
                        isDirectory: isDirectory ?? false
                    )
                }
            }

            guard let url else {
                return nil
            }

            #if NO_FILESYSTEM
            return url.url
            #else
            if isDirectory != nil {
                return url.url
            }

            let resourceIsDirectory = url.checkResourceIsDirectory()
            if resourceIsDirectory == false || (resourceIsDirectory == nil && !hasTrailingSeparator()) {
                return url.url
            }

            // Checked the file system and path points to a directory, or
            // it's non-existent and we're honoring the trailing slash.
            return url.appendingTrailingSlash().url
            #endif
        }
    }

    private func appendingTrailingSlash() -> _URL {
        replacing(info: _info.appendingTrailingSlash())
    }

    private func appending(
        span: borrowing Span<UInt8>,
        encodingState: _URLInfo.PathEncodingState,
        isDirectory: Bool
    ) -> _URL? {
        if pathIsEmpty && !hasAuthority {
            // E.g. "scheme:" or "scheme:?query" or "?query"
            if _info.hasScheme {
                return appendingToSchemeOnly(
                    span: span,
                    encodingState: encodingState,
                    isDirectory: isDirectory
                )
            }

            if span.isEmpty && !isDirectory {
                return nil // Return the URL unchanged
            }

            // E.g. "?query" or "#fragment". A few cases of ambiguity to avoid:
            // - Appending "//path" shouldn't interpret "//" as the authority
            // - Appending "/path" shouldn't change a relative path to absolute
            // - Appending "foo:bar" shouldn't interpret "foo" as the scheme
            // To achieve this, we always treat the current empty path as "."
            return ("." as StaticString).withUTF8Buffer { dotBuffer in
                appending(
                    currentPath: dotBuffer.span,
                    toAppend: span,
                    encodingState: encodingState,
                    isDirectory: isDirectory
                )
            }
        }
        if pathIsEmpty && span.isEmpty && !isDirectory && !flags.contains(.hasOldNetLocation) {
            // E.g. "scheme://", return the URL unchanged for compatibility.
            return nil
        }
        return withPathSpan { path in
            appending(
                currentPath: path,
                toAppend: span,
                encodingState: encodingState,
                isDirectory: isDirectory
            )
        }
    }

    private func appendingToSchemeOnly(
        span: borrowing Span<UInt8>,
        encodingState: _URLInfo.PathEncodingState,
        isDirectory: Bool
    ) -> _URL? {
        // E.g. "scheme:" or "scheme:?query", append directly such that
        // URL(string: "mailto:").appending(path: "user@example.com")
        // returns "mailto:user@example.com"
        assert(_info.hasScheme)
        assert(!hasAuthority)
        assert(pathIsEmpty)
        guard !span.isEmpty else {
            // Empty path + empty component: return the URL unchanged,
            // or with "/" path for consistency with isDirectory: true.
            return isDirectory ? appendingTrailingSlash() : nil
        }

        let info = _info.replacingPath(capacity: span.count + 1) { newPath in
            var offset = 0
            // Compress leading slashes so "//" isn't mistaken as an authority
            if span[0] == ._slash {
                while offset + 1 < span.count, span[offset + 1] == ._slash {
                    offset += 1
                }
            }
            newPath._append(copying: span.extracting(offset...))
            if !isDirectory {
                while newPath.count > 1, newPath.last == ._slash {
                    _ = newPath.removeLast()
                }
            } else if newPath.last != ._slash {
                newPath.append(._slash)
            }
            return encodingState
        }
        return replacing(info: info)
    }

    private func appending(
        currentPath path: borrowing Span<UInt8>,
        toAppend: borrowing Span<UInt8>,
        encodingState: _URLInfo.PathEncodingState,
        isDirectory: Bool
    ) -> _URL {
        // Backslashes should be encoded, or converted to "/" on Windows
        assert(!toAppend.contains(._backslash))

        let maxLength = path.count + toAppend.count + 2
        let info = _info.replacingPath(capacity: maxLength) { newPath in
            newPath._append(copying: path)
            var offset = 0
            if path.last != ._slash && toAppend.first != ._slash {
                // Insert a slash if one doesn't already exist
                newPath.append(._slash)
            } else if path.last == ._slash && toAppend.first == ._slash {
                // Skip a slash if both parties already have one
                offset += 1
                if path.count == 1 && !hasAuthority {
                    // path is "/". Strip leading slashes from toAppend
                    // so that "//" isn't mistaken as an authority.
                    while offset < toAppend.count, toAppend[offset] == ._slash {
                        offset += 1
                    }
                }
            }
            newPath._append(copying: toAppend.extracting(offset...))
            if !isDirectory {
                // Strip component's trailing slashes
                while newPath.count > path.count + 1, newPath.last == ._slash {
                    _ = newPath.removeLast()
                }
            } else if newPath.last != ._slash {
                // Append a trailing slash if one doesn't already exist
                newPath.append(._slash)
            }
            return encodingState
        }
        return replacing(info: info)
    }

    #if !NO_FILESYSTEM
    private func checkResourceIsDirectory() -> Bool? {
        guard isFileURL else {
            return nil
        }
        #if os(Windows)
        let path = fileSystemPath
        guard !path.isEmpty else { return nil }
        return (try? path.withNTPathRepresentation { pwszPath in
            // If path points to a symlink (reparse point), get a handle to
            // the symlink itself using FILE_FLAG_OPEN_REPARSE_POINT.
            let handle = CreateFileW(pwszPath, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nil, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, nil)
            guard handle != INVALID_HANDLE_VALUE else { return nil }
            defer { CloseHandle(handle) }
            var info: BY_HANDLE_FILE_INFORMATION = BY_HANDLE_FILE_INFORMATION()
            guard GetFileInformationByHandle(handle, &info) else { return nil }
            if (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) == FILE_ATTRIBUTE_REPARSE_POINT { return false }
            return (info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) == FILE_ATTRIBUTE_DIRECTORY
        }) ?? nil
        #else
        // FileManager uses stat() to check if the file exists.
        // URL historically won't follow a symlink at the end
        // of the path, so use lstat() here instead.
        return withUnsafeFileSystemRepresentation { fsRep in
            guard let fsRep else { return nil }
            var fileInfo = stat()
            guard lstat(fsRep, &fileInfo) == 0 else { return nil }
            return (mode_t(fileInfo.st_mode) & mode_t(S_IFMT)) == mode_t(S_IFDIR)
        }
        #endif
    }
    #endif // !NO_FILESYSTEM

    func deletingLastPathComponent() -> URL? {
        @inline(__always)
        func result(path: borrowing Span<UInt8>) -> URL? {
            // We'll always generate a path ending in "/", and if the
            // path is currently unencoded, it will remain unencoded.
            // If it was encoded in the past, we can't be sure if we
            // just deleted the only percent-encoded component.
            assert(path.count > 0 && path[path.count - 1] == ._slash)
            return replacing(
                path: path,
                encodingState: hasEncodedPath ? .unknown : .notEncoded
            )
        }

        @inline(__always)
        func result(path: StaticString) -> URL? {
            return replacing(path: path, encodingState: .notEncoded)
        }

        guard !pathIsEmpty else {
            guard flags.isDisjoint(with: [.hasScheme, .hasHost]) else {
                // If we have a scheme or host, e.g. "http://example.com",
                // don't delete the empty component. Return the original URL.
                return nil
            }
            return result(path: "../")
        }

        return withPathSpan { path -> URL? in
            // First check common cases of last component length, then
            // fall back to checking "." and ".." edge cases where we
            // need to replace or append another ".." component.
            let componentRange = path.urlLastPathComponentRange

            if componentRange.count > 2 {
                if componentRange.count <= 6 && hasEncodedPath {
                    let dotCount = path.withUnsafeBufferPointer {
                        dotSegmentLengthIfEncoded(UnsafeBufferPointer(rebasing: $0[componentRange]))
                    }
                    if dotCount > 0 && foundation_swift_url_strict_validation_enabled() {
                        // Same result as the "." and ".." cases below
                        let replacement: StaticString = dotCount == 1 ? "../" : "../../"
                        let info = _info.replacingPath(capacity: componentRange.startIndex + replacement.utf8CodeUnitCount) { newPath in
                            newPath._append(copying: path.extracting(..<componentRange.startIndex))
                            newPath._append(copying: replacement)
                            assert(newPath.isFull)
                            return .unknown
                        }
                        return replacing(info: info).url
                    }
                }
                // Not a special case like ".." or "." or "/"
                if componentRange.startIndex == 0 {
                    // Relative path with a single component (e.g. "path").
                    // Note we cannot have a host with a relative path.
                    if _info.hasScheme {
                        // Don't append "." or ".." to a lone "scheme:"
                        return result(path: "")
                    }
                    // Replace a single component like "path" with "./"
                    return result(path: "./")
                }
                // Delete the last component as usual
                return result(path: path.extracting(first: componentRange.startIndex))
            }

            if componentRange.isEmpty {
                if path.count == 1 {
                    // Path is a root "/"
                    #if FOUNDATION_FRAMEWORK
                    if URL.compatibility1 {
                        // Compatibility path for apps that loop on:
                        // while !url.path.isEmpty {
                        //     url = url.deletingPathComponent().standardized
                        // }
                        //
                        // This used to work due to a combination of bugs where:
                        // URL("/").deletingLastPathComponent == URL("/../")
                        // URL("/../").standardized == URL("")
                        return result(path: "/../")
                    }
                    #endif
                    return nil // Return the original URL with "/"
                } else {
                    // Path is all separators, so compress e.g. "///" to "/"
                    return result(path: "/")
                }
            }

            // Last path component has length 1 or 2.
            // Check for edge cases like "." and ".."
            let component = path.extracting(componentRange)

            if component.count == 2,
               component[0] == ._dot,
               component[1] == ._dot {
                // ".." - append another "/../"
                let info = _info.replacingPath(capacity: componentRange.endIndex + 4) { newPath in
                    newPath._append(copying: path.extracting(..<componentRange.endIndex))
                    newPath.append(._slash)
                    newPath.append(._dot)
                    newPath.append(._dot)
                    newPath.append(._slash)
                    assert(newPath.isFull)
                    return hasEncodedPath ? .unknown : .notEncoded
                }
                return replacing(info: info).url
            }

            if component.count == 1, component[0] == ._dot {
                // "." - replace with "../" by appending "./"
                let info = _info.replacingPath(capacity: componentRange.endIndex + 2) { newPath in
                    newPath._append(copying: path.extracting(..<componentRange.endIndex))
                    newPath.append(._dot)
                    newPath.append(._slash)
                    assert(newPath.isFull)
                    return hasEncodedPath ? .unknown : .notEncoded
                }
                return replacing(info: info).url
            }

            // Non-dot component of length 1 or 2
            if componentRange.startIndex == 0 {
                if _info.hasScheme {
                    // Don't append "." or ".." to a lone "scheme:"
                    return result(path: "")
                }
                // Replace a single component like "path" with "./"
                return result(path: "./")
            }
            return result(path: path.extracting(first: componentRange.startIndex))
        }
    }

    func appendingPathExtension(_ pathExtension: String) -> URL? {
        guard !pathExtension.isEmpty && !pathIsEmpty else {
            return nil
        }

        return withPathSpan { path in
            let componentRange = path.urlLastPathComponentRange
            guard !componentRange.isEmpty else {
                // Don't append an extension to "/" or "///"
                return nil
            }

            var s = pathExtension
            return s.withUTF8 {
                let pathExtension = $0.span(trailingNullsRemoved: isFileURL)
                guard pathExtension.isValidPathExtension else {
                    return nil
                }
                let isDirectory = (path.last == ._slash)

                func append(_ ext: borrowing Span<UInt8>, encodingState: _URLInfo.PathEncodingState) -> URL {
                    // Append ".\(pathExtension)" with a potential trailing
                    // slash and extra room to prepend "./" if needed.
                    let maxLength = componentRange.endIndex + ext.count + 4
                    let info = _info.replacingPath(capacity: maxLength) { newPath in
                        newPath._append(copying: path.extracting(first: componentRange.endIndex))
                        newPath.append(._dot)
                        newPath._append(copying: ext)
                        if isDirectory {
                            newPath.append(._slash)
                        }
                        prependDotSegmentIfNeeded(&newPath)
                        return encodingState
                    }
                    return replacing(info: info).url
                }

                // Fast path for the common case that doesn't require encoding
                if strictValidate(path: pathExtension) {
                    return append(pathExtension, encodingState: hasEncodedPath ? .encoded : .notEncoded)
                }

                return Self.withEncodedURLPath(for: pathExtension, encodingSlashes: false, isFileURL: isFileURL) { encoded in
                    return append(encoded, encodingState: .encoded)
                }
            }
        }
    }

    func deletingPathExtension() -> URL? {
        guard !pathIsEmpty else {
            return nil
        }
        return withPathSpan { path in
            guard let dotIndex = path.pathExtensionDotIndex else {
                return nil
            }
            let isDirectory = (path.last == ._slash)
            let info = _info.replacingPath(capacity: dotIndex + 1) { newPath in
                newPath._append(copying: path.extracting(first: dotIndex))
                if isDirectory {
                    newPath.append(._slash)
                }
                return hasEncodedPath ? .unknown : .notEncoded
            }
            return replacing(info: info).url
        }
    }

    var standardized: URL? {
        guard flags.contains(.isDecomposable) else {
            return nil
        }
        return withPathSpan { path -> URL? in
            #if FOUNDATION_FRAMEWORK
            // Compatibility path for apps that loop on:
            // while !url.path.isEmpty {
            //     url = url.deletingPathComponent().standardized
            // }
            //
            // This used to work due to a combination of bugs where:
            // URL("/").deletingLastPathComponent == URL("/../")
            // URL("/../").standardized == URL("")
            if URL.compatibility1, path.count == 4, path.starts(with: "/../") {
                return replacing(path: "", encodingState: .notEncoded)
            }
            #endif
            guard !path.isEmpty else {
                if flags.contains([.hasScheme, .hasHost]) && !flags.contains(.hasOldNetLocation) {
                    // Standardize "scheme://" to "scheme:///"
                    return replacing(path: "/", encodingState: .notEncoded)
                }
                return nil
            }
            var info = _info
            if flags.contains(.hasScheme) && !flags.contains(.hasHost) && path[0] == ._slash {
                // Standardize e.g. "file:/path" -> "file:///path"
                let newString = _info.withSpan { stringSpan in
                    // Note: the new string must be path-preserving, since the
                    // resolution code below uses the original path span.
                    String(_capacity: stringSpan.count + 2) { output in
                        output._append(copying: stringSpan.extracting(info.schemeRange))
                        output.append(._colon)
                        output.append(._slash)
                        output.append(._slash)
                        output._append(copying: stringSpan.extracting((info.schemeRange.endIndex + 1)...))
                        assert(output.isFull)
                    }
                }
                info = _URLInfo.parse(string: newString, encodingInvalidCharacters: true) ?? info
            }
            // The potential re-parse above must preserve the path bytes
            assert(path.count == info.pathRange.count)
            // + 2 reserves room to prepend "./" if needed
            let newInfo = info.replacingPath(capacity: path.count + 2) { newPath in
                newPath._append(copying: path)
                newPath.withUnsafeMutableBufferPointer { pathBuffer, initializedCount in
                    initializedCount = resolveDotSegmentsInPlace(
                        buffer: .init(rebasing: pathBuffer[..<initializedCount]),
                        useRFC1808: true
                    )
                }
                // newPath.count == path.count iff no resolution occurred
                guard newPath.count != path.count else {
                    return hasEncodedPath ? .unknown : .notEncoded
                }
                prependDotSegmentIfNeeded(&newPath)
                return hasEncodedPath ? .unknown : .notEncoded
            }
            return replacing(info: newInfo).url
        }
    }

    #if !NO_FILESYSTEM && !hasFeature(Embedded)
    var standardizedFileURL: URL? {
        guard isFileURL else {
            return nil
        }
        let path = fileSystemPath
        guard !path.isEmpty else {
            return nil
        }
        // The file-path initializers don't set .hasDirectoryPath for a trailing "." or ".." component, so re-check the unresolved path here.
        let isDirectory = hasDirectoryPath || withPathSpan { $0.hasDirectoryPath }
        return _URL(filePath: path.standardizingPath, directoryHint: isDirectory ? .isDirectory : .notDirectory).url
    }

    func resolvingSymlinksInPath() -> URL? {
        guard isFileURL else {
            return nil
        }
        let path = fileSystemPath
        guard !path.isEmpty else {
            return nil
        }
        return _URL(filePath: path.resolvingSymlinksInPath, directoryHint: hasDirectoryPath ? .isDirectory : .notDirectory).url
    }
    #endif

    private var isDataURL: Bool {
        guard var scheme, scheme.utf8.count == 4 else { return false }
        return scheme.withUTF8 {
            ($0[0] | 0x20) == UInt8(ascii: "d") &&
            ($0[1] | 0x20) == UInt8(ascii: "a") &&
            ($0[2] | 0x20) == UInt8(ascii: "t") &&
            ($0[3] | 0x20) == UInt8(ascii: "a")
        }
    }

    var description: String {
        var urlString = relativeString
        if isDataURL && urlString.utf8.count > 128 {
            let prefix = Substring(urlString.utf8.prefix(120))
            let suffix = Substring(urlString.utf8.suffix(8))
            urlString = "\(prefix) ... \(suffix)"
        }
        if let _baseURL {
            return "\(urlString) -- \(_baseURL.description)"
        }
        return urlString
    }

    var debugDescription: String {
        return description
    }
}

// MARK: - FOUNDATION_FRAMEWORK NSURL/file reference handling

#if FOUNDATION_FRAMEWORK

internal import CoreFoundation_Private.CFURL

extension _URL {
    func bridgeToNSURL() -> NSURL {
        return _nsurl
    }

    private func isFileReferenceURL() -> Bool {
        #if NO_FILESYSTEM
        return false
        #else
        return flags.contains(.isFileReferenceURL)
        #endif
    }

    internal func convertingFileReference() -> any _URLProtocol & AnyObject {
        #if NO_FILESYSTEM
        return self
        #else
        guard isFileReferenceURL() else { return self }
        guard let url = _nsurl.filePathURL else {
            return _URL(string: "com-apple-unresolvable-file-reference-url:")!
        }
        return url._url
        #endif
    }

    private func _swiftCFURL() -> CFURL {
        let string = _info.string
        if isCanonicalFileURL {
            return _CFURLCreateWithCanonicalFileURLString(string as CFString, flags.rawValue)
        }
        var flags = flags
        flags.remove(.implTypeMask)
        if string.utf8.count <= __CFSmallURLImpl.maxStringLength {
            flags.insert(__CFURLFlags(type: .small))
            var impl = __CFSmallURLImpl()
            fillCFURLImpl(&impl)
            impl._header._flags = flags
            impl._header._string = Unmanaged.passRetained(string as CFString)
            if let base = baseURL as CFURL? {
                impl._header._base = Unmanaged.passRetained(base)
            }
            return withUnsafePointer(to: impl) { _CFURLCreateWithSmallImpl($0) }
        } else {
            flags.insert(__CFURLFlags(type: .big))
            var impl = __CFBigURLImpl()
            fillCFURLImpl(&impl)
            impl._header._flags = flags
            impl._header._string = Unmanaged.passRetained(string as CFString)
            if let base = baseURL as CFURL? {
                impl._header._base = Unmanaged.passRetained(base)
            }
            return withUnsafePointer(to: impl) { _CFURLCreateWithBigImpl($0) }
        }
    }

    @inline(__always)
    private func fillCFURLImpl<Impl: _URLParseable>(_ impl: inout Impl) {
        impl.schemeRange = _info.schemeRange
        impl.hostRange = _info.hostRange
        impl.portRange = _info.portRange
        impl.pathRange = _info.pathRange
        impl.queryRange = _info.queryRange
        impl.fragmentRange = _info.fragmentRange
        impl.userRange = _info.userRange
        impl.passwordRange = _info.passwordRange
    }
}

#else // FOUNDATION_FRAMEWORK

extension _URL {
    internal func convertingFileReference() -> _URL {
        return self
    }
}

#endif // FOUNDATION_FRAMEWORK
