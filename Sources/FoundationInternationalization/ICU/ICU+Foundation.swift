//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2020 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//

#if ICU
internal import _FoundationICU

#if canImport(os) && !hasFeature(Embedded)
internal import os
#endif

#if canImport(FoundationEssentials)
import FoundationEssentials
#endif

enum ICU { }

internal struct ICUError: Error, CustomDebugStringConvertible {
    var code: UErrorCode
    init(code: UErrorCode) {
        self.code = code
    }

    var debugDescription: String {
        guard let error = u_errorName(code) else {
            return "Unknown ICU error \(code.rawValue)"
        }
        return String(cString: error)
    }

#if FOUNDATION_FRAMEWORK && !hasFeature(Embedded)
    internal static let logger: Logger = {
        Logger(subsystem: "com.apple.foundation", category: "icu")
    }()
#endif
}

extension UErrorCode {
    func checkSuccess() throws(ICUError) {
        if !isSuccess {
            throw ICUError(code: self)
        }
    }

    var isSuccess: Bool {
        self.rawValue <= U_ZERO_ERROR.rawValue
    }

    func checkSuccessAndLogError(_ message: @escaping @autoclosure () -> String) -> Bool {
#if FOUNDATION_FRAMEWORK && !hasFeature(Embedded)
        if !isSuccess {
            ICUError.logger.error("\(message()). Error: \(ICUError(code: self).debugDescription)")
        }
#endif
        return isSuccess
    }
}

/// Allocate a buffer with `size` `UChar`s and execute the given block.
/// The closure should return the actual length of the string, or nil if there is an error in the ICU call or the result is zero length.
internal func _withResizingUCharBuffer(initialSize: Int32 = 32, _ body: (UnsafeMutablePointer<UChar>, Int32, inout UErrorCode) -> Int32?) -> String? {
    withUnsafeTemporaryAllocation(of: UChar.self, capacity: Int(initialSize)) {
        buffer in
        var status = U_ZERO_ERROR
        if let len = body(buffer.baseAddress!, initialSize, &status) {
            if status == U_BUFFER_OVERFLOW_ERROR {
                // Retry, once
                return withUnsafeTemporaryAllocation(of: UChar.self, capacity: Int(len + 1)) { innerBuffer in
                    var innerStatus = U_ZERO_ERROR
                    if let innerLen = body(innerBuffer.baseAddress!, len + 1, &innerStatus) {
                        if innerStatus.isSuccess && innerLen > 0 {
                            return String(_utf16: innerBuffer, count: Int(innerLen))
                        }
                    }
                    
                    // At this point the retry has also failed
                    return nil
                }
            } else if status.isSuccess && len > 0 {
                return String(_utf16: buffer, count: Int(len))
            }
        }
        
        return nil
    }
}

/// Calls `body` with an empty output span of `chunkSize` `UChar`s, again and again, until `body` sets `status` to a value other than `U_BUFFER_OVERFLOW_ERROR`. This is for ICU functions such as `ucnv_toUnicode` that keep their position from one call to the next, and report `U_BUFFER_OVERFLOW_ERROR` when the output buffer is full.
/// `body` appends its output to the span. Returns the text of all the chunks, or nil if the last status is a failure.
internal func _withPerpetuallyResizingUCharBuffer(chunkSize: Int = 1024, _ body: (inout OutputSpan<UChar>, inout UErrorCode) -> Void) -> String? {
    let chunkByteCount = chunkSize * MemoryLayout<UChar>.stride
    var data = Data(capacity: chunkByteCount)
    var status = U_ZERO_ERROR

    repeat {
        status = U_ZERO_ERROR
        data.append(addingCount: chunkByteCount) { rawOutputSpan in
            rawOutputSpan.withOutputSpan(of: UChar.self) { outputSpan in
                body(&outputSpan, &status)
            }
        }
    } while status == U_BUFFER_OVERFLOW_ERROR

    guard status.isSuccess else {
        return nil
    }

    // The UChars are in host byte order, so decode the code units instead of using a UTF-16 String.Encoding.
    return data.withUnsafeBytes { buffer in
        // Not String(_utf16:), which returns nil for unpaired surrogates. Some ICU converters (UTF-7) output them without calling the callback, and this replaces them with U+FFFD.
        String(decoding: buffer.assumingMemoryBound(to: UChar.self), as: UTF16.self)
    }
}

/// Allocate a buffer with `size` `UChar`s and execute the given block.
/// The closure should return the actual length of the string, or nil if there is an error in the ICU call or the result is zero length. If `defaultIsError` is set to `true`, then `U_USING_DEFAULT_WARNING` is treated as an error instead of a warning.
internal func _withFixedUCharBuffer(size: Int32 = ULOC_FULLNAME_CAPACITY + ULOC_KEYWORD_AND_VALUES_CAPACITY, defaultIsError: Bool = false, _ body: (UnsafeMutablePointer<UChar>, Int32, inout UErrorCode) -> Int32?) -> String? {
    withUnsafeTemporaryAllocation(of: UChar.self, capacity: Int(size)) {
        buffer in
        var status = U_ZERO_ERROR
        if let len = body(buffer.baseAddress!, size, &status) {
            if status.isSuccess && !(defaultIsError && status == U_USING_DEFAULT_WARNING) && len <= size && len > 0 {
                return String(_utf16: buffer, count: Int(len))
            }
        }
        
        return nil
    }
}

/// Allocate a UTF-8 buffer with `initialSize` bytes and retry once if the output does not fit.
/// The closure should return the actual length of the string, or nil if there is an error in the ICU call or the result is zero length.
internal func _withResizingCharBuffer(initialSize: Int32 = 32, _ body: (UnsafeMutablePointer<CChar>, Int32, inout UErrorCode) -> Int32?) -> String? {
    func decode(_ buffer: UnsafeMutableBufferPointer<CChar>, length: Int32) -> String? {
        guard length > 0, length <= buffer.count else { return nil }
        return buffer.withMemoryRebound(to: UInt8.self) { bytes in
            String(validating: bytes.prefix(Int(length)), as: UTF8.self)
        }
    }

    return withUnsafeTemporaryAllocation(of: CChar.self, capacity: Int(initialSize)) { buffer in
        var status = U_ZERO_ERROR
        guard let baseAddress = buffer.baseAddress, let length = body(baseAddress, initialSize, &status), length > 0 else { return nil }
        if status == U_BUFFER_OVERFLOW_ERROR {
            // Retry once with the reported byte count. The result can contain embedded nulls and does not need a terminator.
            return withUnsafeTemporaryAllocation(of: CChar.self, capacity: Int(length)) { resizedBuffer in
                var retryStatus = U_ZERO_ERROR
                guard let retryBaseAddress = resizedBuffer.baseAddress, let actualLength = body(retryBaseAddress, length, &retryStatus), retryStatus.isSuccess else { return nil }
                return decode(resizedBuffer, length: actualLength)
            }
        }
        guard status.isSuccess else { return nil }
        return decode(buffer, length: length)
    }
}

/// Allocate a buffer with `size` `CChar`s and execute the given block. The result is always null-terminated.
/// The closure should return the actual length of the string, or nil if there is an error in the ICU call or the result is zero length.
internal func _withFixedCharBuffer(size: Int32 = ULOC_FULLNAME_CAPACITY + ULOC_KEYWORD_AND_VALUES_CAPACITY, _ body: (UnsafeMutablePointer<CChar>, Int32, inout UErrorCode) -> Int32?) -> String? {
    withUnsafeTemporaryAllocation(of: CChar.self, capacity: Int(size + 1)) { buffer in
        var status = U_ZERO_ERROR
        if let len = body(buffer.baseAddress!, size, &status) {
            if status.isSuccess && len > 0 {
                buffer[Int(len)] = 0
                return String(validatingUTF8: buffer.baseAddress!)
            }
        }
        
        return nil
    }
}

/// Use this function for ICU API which takes a C string and returns a C string. ICU may choose to return the original pointer, making the usual pattern of simply calling `String(cString: result)` use deallocated memory.
/// See also: rdar://104711456 and rdar://104710940
internal func _withStringAsCString(_ input: String, _ body: (UnsafePointer<CChar>) -> UnsafePointer<CChar>?) -> String? {
    return input.withCString { base -> String? in
        guard let result = body(base) else {
            return nil
        }
        
        guard result != base else {
            // ICU has returned the same pointer to us, without a copy. In order to avoid using deallocated memory (the buffer that Swift inserted to wrap the String), avoid accessing the returned pointer.
            return input
        }
        
        return String(cString: result)
    }
}

#endif // ICU
