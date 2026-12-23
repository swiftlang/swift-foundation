//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2024-2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
//
//===----------------------------------------------------------------------===//

#if canImport(FoundationEssentials)
import FoundationEssentials
#endif
#if FOUNDATION_FRAMEWORK
internal import Foundation_Private
#endif

#if ICU
internal import _FoundationICU

#if !FOUNDATION_FRAMEWORK && !hasFeature(Embedded)
@_dynamicReplacement(for: _uidnaHook())
private func _uidnaHook_localized() -> UIDNAHook.Type? {
    return UIDNAHookICU.self
}
#endif

struct UIDNAHookICU: UIDNAHook {
    // `Sendable` notes: `UIDNA` from ICU is thread safe.
    struct UIDNAPointer : @unchecked Sendable {
        init(_ ptr: OpaquePointer?) { self.idnaTranscoder = ptr }
        var idnaTranscoder: OpaquePointer?
    }

    private static let idnaTranscoder: UIDNAPointer? = {
        var status = U_ZERO_ERROR
        let options = UInt32(
            UIDNA_CHECK_BIDI                    |
            UIDNA_CHECK_CONTEXTJ                |
            UIDNA_NONTRANSITIONAL_TO_UNICODE    |
            UIDNA_NONTRANSITIONAL_TO_ASCII
        )
        let encoder = uidna_openUTS46(options, &status)
        guard status.isSuccess else {
            return nil
        }
        return UIDNAPointer(encoder)
    }()

    /// Returns `true` if `errors` only contains errors that WHATWG URL processing ignores, matching browsers.
    private static func shouldAllow(_ errors: UInt32) -> Bool {
        let allowedErrors = UInt32(
            UIDNA_ERROR_EMPTY_LABEL
            | UIDNA_ERROR_LABEL_TOO_LONG
            | UIDNA_ERROR_DOMAIN_NAME_TOO_LONG
            | UIDNA_ERROR_LEADING_HYPHEN
            | UIDNA_ERROR_TRAILING_HYPHEN
            | UIDNA_ERROR_HYPHEN_3_4
        )
        return errors & ~allowedErrors == 0
    }

    /// Type of `uidna_nameToASCII` and `uidna_nameToUnicode` functions
    private typealias TranscodingFunction = (OpaquePointer?, UnsafePointer<UTF16.CodeUnit>?, Int32, UnsafeMutablePointer<UTF16.CodeUnit>?, Int32, UnsafeMutablePointer<UIDNAInfo>?, UnsafeMutablePointer<UErrorCode>?) -> Int32

    private static func withTranscodedOutput<R>(
        input: borrowing Span<UTF16.CodeUnit>,
        function: TranscodingFunction,
        _ body: (borrowing Span<UTF16.CodeUnit>) -> R?
    ) -> R? {
        guard input.count <= maxIDNAHostLength, let transcoder = idnaTranscoder else {
            return nil
        }
        return input.withUnsafeBufferPointer { inputBuffer in
            guard let inputPtr = inputBuffer.baseAddress else {
                return nil
            }
            // Returns the result of `body`, or the required capacity if `outputBuffer` is too small
            func transcode(into outputBuffer: UnsafeMutableBufferPointer<UTF16.CodeUnit>) -> (result: R?, requiredCapacity: Int?) {
                guard let outputPtr = outputBuffer.baseAddress else {
                    return (nil, nil)
                }
                var info = UIDNAInfo()
                info.size = Int16(MemoryLayout<UIDNAInfo>.size)
                var status = U_ZERO_ERROR
                let outputLength = function(
                    transcoder.idnaTranscoder,
                    inputPtr,
                    Int32(inputBuffer.count),
                    outputPtr,
                    Int32(outputBuffer.count),
                    &info,
                    &status
                )
                if status == U_BUFFER_OVERFLOW_ERROR {
                    return (nil, Int(outputLength))
                }
                // WHATWG fails an empty result, even though EMPTY_LABEL is allowed
                guard status.isSuccess, shouldAllow(info.errors), outputLength > 0 else {
                    return (nil, nil)
                }
                return (body(Span(_unsafeStart: outputPtr, count: Int(outputLength))), nil)
            }
            // First try 512 code units, which should stack-allocate
            let attempt = withUnsafeTemporaryAllocation(of: UTF16.CodeUnit.self, capacity: 512) {
                transcode(into: $0)
            }
            guard let requiredCapacity = attempt.requiredCapacity else {
                return attempt.result
            }
            guard requiredCapacity <= maxIDNAHostLength else {
                return nil
            }
            return withUnsafeTemporaryAllocation(of: UTF16.CodeUnit.self, capacity: requiredCapacity) {
                transcode(into: $0).result
            }
        }
    }

    private static func withUTF16<R>(
        host: some StringProtocol,
        _ body: (borrowing Span<UTF16.CodeUnit>) -> R?
    ) -> R? {
        if let result = host.utf8.withContiguousStorageIfAvailable({ withUTF16(utf8: $0, body) }) {
            return result
        }
        #if FOUNDATION_FRAMEWORK
        let nsHost = host._ns
        if let characters = nsHost._fastCharacterContents() {
            return withExtendedLifetime(nsHost) {
                body(Span(_unsafeStart: characters, count: nsHost.length))
            }
        }
        #endif
        var hostString = String(host)
        return hostString.withUTF8 { withUTF16(utf8: $0, body) }
    }

    private static func withUTF16<R>(
        utf8: UnsafeBufferPointer<UInt8>,
        _ body: (borrowing Span<UTF16.CodeUnit>) -> R?
    ) -> R? {
        guard utf8.count <= 3 * maxIDNAHostLength else {
            return nil
        }
        // The uidna UTF-8 functions convert to UTF-16 and back internally, so it's faster to transcode the input ourselves and use the UTF-16 functions.
        return UTF8._withUTF16(input: utf8.span, block: body)
    }

    private static func equalIgnoringASCIICase(
        _ a: borrowing Span<UTF16.CodeUnit>,
        _ b: borrowing Span<UTF16.CodeUnit>
    ) -> Bool {
        guard a.count == b.count else {
            return false
        }
        for i in a.indices {
            let x = a[unchecked: i]
            let y = b[unchecked: i]
            guard x == y || (x < 0x80 && y < 0x80 && UInt8(truncatingIfNeeded: x)._lowercased == UInt8(truncatingIfNeeded: y)._lowercased) else {
                return false
            }
        }
        return true
    }

    /// Returns `true` if `uidna_nameToUnicode` would succeed and only lowercase `utf8`.
    ///
    /// This mirrors ICU's ASCII fast path. If the host is ASCII and no label has hyphens in its 3rd and 4th positions (like the "xn--" Punycode prefix), ICU just lowercases any letters. Any error it might report is already allowed by `shouldAllow(_:)`.
    private static func isUnchangedByDecoding(_ utf8: UnsafeBufferPointer<UInt8>) -> Bool {
        // Transcoding fails for these lengths, so let it report the failure.
        guard !utf8.isEmpty, utf8.count <= maxIDNAHostLength else {
            return false
        }
        var labelStart = 0
        for i in utf8.indices {
            let byte = utf8[i]
            if byte >= 0x80 {
                return false
            } else if byte == UInt8(ascii: ".") {
                labelStart = i + 1
            } else if byte == UInt8(ascii: "-") && i == labelStart + 3 && utf8[i - 1] == UInt8(ascii: "-") {
                return false
            }
        }
        return true
    }

    /// Appends the `uidna_nameToASCII` output, which is ASCII, to `output` as bytes.
    @_lifetime(output: copy output)
    private static func appendASCII(
        _ utf16: borrowing Span<UTF16.CodeUnit>,
        to output: inout OutputSpan<UInt8>
    ) {
        for i in utf16.indices {
            assert(utf16[i] < 0x80)
            output.append(UInt8(truncatingIfNeeded: utf16[i]))
        }
    }

    static func encode(_ host: some StringProtocol) -> String? {
        return withUTF16(host: host) { hostSpan in
            withTranscodedOutput(input: hostSpan, function: uidna_nameToASCII) { output in
                String(_capacity: output.count) { appendASCII(output, to: &$0) }
            }
        }
    }

    static func decode(_ host: some StringProtocol) -> String? {
        // Most hosts are plain ASCII, so avoid ICU when it won't change them
        if host.utf8.withContiguousStorageIfAvailable(isUnchangedByDecoding) == true {
            return String(host)
        }
        return withUTF16(host: host) { hostSpan in
            withTranscodedOutput(input: hostSpan, function: uidna_nameToUnicode) { output in
                // Preserve the original case if decoding only lowercased the host
                if equalIgnoringASCIICase(hostSpan, output) {
                    return String(host)
                }
                return output.withUnsafeBufferPointer { String(validating: $0, as: UTF16.self) }
            }
        }
    }

    /// IDNA-encodes UTF16 characters from `input`, writing the ASCII result to `output`.
    ///
    /// - Note: This function checks the remaining capacity of `output` to ensure there's enough space to write.
    /// - Returns: `true` on success, `false` on failure or if `output` was too small.
    @_lifetime(output: copy output)
    static func nameToASCII(
        input: borrowing Span<UTF16.CodeUnit>,
        output: inout OutputSpan<Unicode.ASCII.CodeUnit>
    ) -> Bool {
        return withTranscodedOutput(input: input, function: uidna_nameToASCII) { result in
            guard output.freeCapacity >= result.count else {
                return false
            }
            appendASCII(result, to: &output)
            return true
        } ?? false
    }
}

#endif // ICU
