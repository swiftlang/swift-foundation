//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2022 - 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
//
//===----------------------------------------------------------------------===//

internal import _FoundationCShims

internal import Synchronization

#if FOUNDATION_FRAMEWORK
@_spi(Unstable) internal import CollectionsInternal
#elseif canImport(_RopeModule)
internal import _RopeModule
#elseif canImport(_FoundationCollections)
internal import _FoundationCollections
#endif

// Native implementation of CFCharacterSet.
// Represents sets of unicode scalars of those whose bitmap data we own.
// whitespace, whitespaceAndNewline, and newline are not included since they're not stored with bitmaps
// This only contains a subset of predefined CFCharacterSet that are in use for now.
internal struct BuiltInUnicodeScalarSet {
    enum SetType {
        case control
        case whitespace
        case whitespaceAndNewline
        case decimalDigit
        case letter
        case lowercaseLetter
        case uppercaseLetter
        case nonBase
        case canonicalDecomposable
        case alphanumeric
        case punctuation
        case illegal
        case titlecase
        case symbolAndOperator
        case newline

        // Below are internal
        case compatibilityDecomposable
        case hfsPlusDecomposable
        case strongRightToLeft
        case hasNonSelfLowercase
        case hasNonSelfUppercase
        case hasNonSelfTitlecase
        case hasNonSelfCaseFolding
        case hasNonSelfMirrorMapping
        case caseIgnorable
        case graphemeExtend
        
        // duplicates
        case controlAndFormatter
        case decomposable
    }

    let charset: SetType
    init(type: SetType) {
        charset = type
    }

    // __CFUniCharMapExternalSetToInternalIndex(__CFUniCharMapCompatibilitySetID())
    private var _bitmapTableIndex: Int? {
        switch charset {
        case .decimalDigit:
            return 0
        case .letter:
            return 1
        case .lowercaseLetter:
            return 2
        case .uppercaseLetter:
            return 3
        case .nonBase:
            return 4
        case .canonicalDecomposable:
            return 5
        case .alphanumeric:
            return 6
        case .punctuation:
            return 7
        case .illegal:
            return 8
        case .titlecase:
            return 9
        case .symbolAndOperator:
            return 10
        case .compatibilityDecomposable:
            return 11
        case .hfsPlusDecomposable:
            return 12
        case .strongRightToLeft:
            return 13
        case .hasNonSelfLowercase:
            return 14
        case .hasNonSelfUppercase:
            return 15
        case .hasNonSelfTitlecase:
            return 16
        case .hasNonSelfCaseFolding:
            return 17
        case .hasNonSelfMirrorMapping:
            return 18
        case .control:
            return 19
        case .caseIgnorable:
            return 20
        case .graphemeExtend:
            return 21
        case .decomposable:
            return 5
        case .controlAndFormatter:
            return 19
        case .whitespace, .whitespaceAndNewline, .newline:
            return nil
        }
    }

    enum BitmapResult {
        case bitmapFilled // kCFUniCharBitmapFilled
        case bitmapEmpty // kCFUniCharBitmapEmpty
        case bitmapAll // kCFUniCharBitmapAll
    }
    
    static let bitShiftForByte = UInt16(3)
    static let bitShiftForMask = UInt16(7)
    static let byteCount = 8 * 1024

    static let newlineScalars: InlineArray<7, UInt16> = [0x000A, 0x000B, 0x000C, 0x000D, 0x0085, 0x2028, 0x2029]
    static let whitespaceScalars: InlineArray<19, UInt16> = [0x0009, 0x0020, 0x00A0, 0x1680, 0x2000, 0x2001, 0x2002, 0x2003, 0x2004, 0x2005, 0x2006, 0x2007, 0x2008, 0x2009, 0x200A, 0x200B, 0x202F, 0x205F, 0x3000]
    
    // CFCharacterSetCreateBitmapRepresentation
    func bitmapRepresentation(isInverted: Bool) -> Data {
        let numNonBMPPlanes = isInverted ? 16 : _numberOfPlanes - 1

        // NOTE: When we only need the BMP plane, we use the fast path that uses Data(bytesNoCopy:) that avoids allocating completely.
        if numNonBMPPlanes == 0 {
            precondition(bitmapResult(forPlane: 0, isInverted: isInverted) == .bitmapFilled, "BMP plane should always have filled Data")
            return bitmap(forPlane: 0, isInverted: isInverted)
        }
        
        // We pre-calculate numbers of bytes needed, allocate, and then fill.
        let maxLength = Self.byteCount + (Self.byteCount + 1) * numNonBMPPlanes
        return Data(capacity: maxLength) { output in
            output.withOutputSpan(of: UInt8.self) { typedOutput in
                // Handle BMP Plane
                precondition(bitmapResult(forPlane: 0, isInverted: isInverted) == .bitmapFilled, "BMP plane should always have filled Data")
                appendBitmap(forPlane: 0, isInverted: isInverted, to: &typedOutput)

                // Handle other planes - Need to prefix with planeNum before actual planeData
                for i in 0..<numNonBMPPlanes {
                    if bitmapResult(forPlane: i + 1, isInverted: isInverted) == .bitmapEmpty {
                        continue
                    }
                    typedOutput.append(UInt8(i + 1))
                    appendBitmap(forPlane: i + 1, isInverted: isInverted, to: &typedOutput)
                }
            }
        }
    }
    
    // CFCharacterSetHasMemberInPlane
    func hasMember(inPlane plane: UInt8, isInverted: Bool) -> Bool {
        if charset == .control {
            if isInverted || plane == 14 {
                // There is no plane that covers all values || Plane 14 has language tags
                return true
            } else {
                return hasBitmap(forPlane: Int(plane))
            }
        } else if charset == .whitespace || charset == .whitespaceAndNewline || charset == .newline {
            return plane == 0 || isInverted
        } else if charset == .illegal {
            if isInverted {
                return plane < 3 || plane > 13
            } else {
                return true
            }
        } else {
            if isInverted {
                // There is no plane that covers all values
                return true
            } else {
                return hasBitmap(forPlane: Int(plane))
            }
        }
    }
    
    // CFUniCharIsMemberOf
    internal func contains(_ scalar: Unicode.Scalar) -> Bool {
        switch charset {
        case .whitespace:
            return isWhitespace(scalar)
        case .newline:
            return isNewline(scalar)
        case .whitespaceAndNewline:
            return isWhitespace(scalar) || isNewline(scalar)
        default:
            let planeNo = UInt8((scalar.value >> 16) & 0xFF)

            // The bitmap data for kCFUniCharIllegalCharacterSet is actually LEGAL set less Plane 14 ~ 16
            if charset == .illegal {
                if planeNo == 14 {
                    let charInPlane = scalar.value & 0xFF
                    return !(((charInPlane == 0x01) || ((charInPlane > 0x1F) && (charInPlane < 0x80))))
                } else if planeNo == 15 || planeNo == 16 {
                    let charInPlane = scalar.value & 0xFF
                    return charInPlane > 0xFFFD
                } else {
                    // fix for fetching ptr to legal
                    guard let isLegal = bitmapContains(scalar) else {
                        return true
                    }

                    if planeNo < _numberOfPlanes {
                        return !isLegal
                    }
                }
            } else if charset == .controlAndFormatter {
                if planeNo == 14 {
                    let charInPlane = scalar.value & 0xFF
                    return ((charInPlane == 0x01) || ((charInPlane > 0x1F) && (charInPlane < 0x80))) ? true : false
                } else {
                    // dataPtr will be nil for illegal case, causing the check to fail; the C implementation returns legal pointer for dataPtr
                    guard let isMember = bitmapContains(scalar) else {
                        return false
                    }

                    if planeNo < _numberOfPlanes {
                        return isMember
                    }
                }
            } else {
                // dataPtr will be nil for illegal case, causing the check to fail; the C implementation returns legal pointer for dataPtr
                guard let isMember = bitmapContains(scalar) else {
                    return false
                }
                if planeNo < _numberOfPlanes {
                    return isMember
                }
            }
            return false
        }
    }
    
    // CFUniCharIsMemberOfBitmap
    func _isMemberOfBitmap(_ scalar: Unicode.Scalar, _ span: Span<UInt8>) -> Bool {
        let theChar = UInt16(truncatingIfNeeded: scalar.value) // intentionally truncated

        let position = span[Int(theChar >> Self.bitShiftForByte)]
        let mask = theChar & Self.bitShiftForMask
        let bitMask = UInt32(1) << mask
        let result = (UInt32(position) & bitMask) != 0
        return result
    }

    // Returns nil when the set has no bitmap for the plane of `scalar`.
    func bitmapContains(_ scalar: Unicode.Scalar) -> Bool? {
        let plane = Int(scalar.value >> 16)
        if plane == 0 {
            guard let span = bitmapPtrForPlane(0) else {
                return nil
            }
            return _isMemberOfBitmap(scalar, span)
        }
        guard let pages = pagesForPlane(plane) else {
            return nil
        }
        let theChar = UInt16(truncatingIfNeeded: scalar.value) // intentionally truncated
        let byteIndex = Int(theChar >> Self.bitShiftForByte)
        return Self.page(at: pages[byteIndex / _CharacterSet.__kCFCompactBitmapPageSize])[byteIndex % _CharacterSet.__kCFCompactBitmapPageSize] & (1 << (theChar & Self.bitShiftForMask)) != 0
    }

    internal func hasBitmap(forPlane plane: Int) -> Bool {
        plane == 0 ? bitmapPtrForPlane(0) != nil : pagesForPlane(plane) != nil
    }

    // The bitmap data of the set. Returns nil for whitespace, whitespaceAndNewline, newline.
    private var bitmapData: __CFUniCharBitmapData? {
        switch charset {
        case .whitespace, .whitespaceAndNewline, .newline:
            return nil
        default:
            guard let tableIndex = _bitmapTableIndex else {
                return nil
            }

            guard tableIndex < __CFUniCharNumberOfBitmaps else {
                return nil
            }

            return Self.bitmapData(at: tableIndex)
        }
    }

    // Planes other than plane 0 are stored as the indexes of their pages, and equal pages are stored once.
    @_lifetime(immortal)
    private func pagesForPlane(_ plane: Int) -> Span<UInt16>? {
        guard plane > 0, let data = bitmapData, plane < data._numPlanes, let pages = data._planes[plane] else {
            return nil
        }
        return Self.immortalSpan(pages, count: _CharacterSet.__kCFCompactBitmapNumPages)
    }

    @_lifetime(immortal)
    private static func page(at index: UInt16) -> Span<UInt8> {
        immortalSpan(bitmapPages().advanced(by: Int(index) * _CharacterSet.__kCFCompactBitmapPageSize), count: _CharacterSet.__kCFCompactBitmapPageSize)
    }

    // The number of planes a table can have.
    private static let planeCount = 17

    // The address of each assembled plane, or 0 if the plane is not assembled yet, at `tableIndex * planeCount + plane`. The count is the 22 tables times `planeCount`. A plane is assembled once, so `bitmap(forPlane:)` can return it as `Data` without a copy.
    private static let assembledPlanes: InlineArray<374, Atomic<UInt>> = InlineArray { _ in Atomic(0) }

    @_lifetime(immortal)
    private static func assembledPlane(_ pages: Span<UInt16>, tableIndex: Int, plane: Int) -> Span<UInt8> {
        let slot = tableIndex * planeCount + plane
        var address = assembledPlanes[slot].load(ordering: .acquiring)
        if address == 0 {
            let assembled = UnsafeMutableRawBufferPointer.allocate(byteCount: Self.byteCount, alignment: MemoryLayout<UInt8>.alignment)
            for pageNumber in 0..<pages.count {
                page(at: pages[pageNumber]).withUnsafeBytes { page in
                    UnsafeMutableRawBufferPointer(rebasing: assembled[pageNumber * page.count..<(pageNumber + 1) * page.count]).copyMemory(from: page)
                }
            }
            // Another thread can assemble the same plane at the same time. Keep the plane that is stored first.
            let (exchanged, stored) = assembledPlanes[slot].compareExchange(expected: 0, desired: UInt(bitPattern: assembled.baseAddress), ordering: .acquiringAndReleasing)
            if exchanged {
                address = UInt(bitPattern: assembled.baseAddress)
            } else {
                assembled.deallocate()
                address = stored
            }
        }
        guard let start = UnsafePointer<UInt8>(bitPattern: address) else {
            preconditionFailure("An assembled plane must have a non-zero address")
        }
        return immortalSpan(start, count: Self.byteCount)
    }

    // Use only for memory that is never freed: the static bitmap data and the assembled planes.
    @_lifetime(immortal)
    private static func immortalSpan<Element>(_ start: UnsafePointer<Element>, count: Int) -> Span<Element> {
        let temp = Span(_unsafeStart: start, count: count)
        return unsafe _overrideLifetime(temp, copying: ())
    }

    // CFUniCharGetBitmapPtrForPlane
    // Returns nil for whitespace, whitespaceAndNewline, newline.
    // For callers that don't need to know whether to invert the result.
    @_lifetime(immortal)
    internal func bitmapPtrForPlane(_ plane: Int) -> Span<UInt8>? {
        _bitmapPtrForPlane(plane)?.span
    }

    // Full version used internally; the `shouldInvert` flag indicates that the stored bitmap
    // is the LEGAL set (for illegal charset) and callers must invert membership results.
    @_lifetime(immortal)
    internal func _bitmapPtrForPlane(_ plane: Int) -> (span: Span<UInt8>, shouldInvert: Bool)? {
        // For .illegal, the bitmap encodes LEGAL scalars, so membership must be inverted
        let shouldInvert = charset == .illegal
        if plane != 0 {
            guard let pages = pagesForPlane(plane), let tableIndex = _bitmapTableIndex else {
                return nil
            }
            return (Self.assembledPlane(pages, tableIndex: tableIndex, plane: plane), shouldInvert: shouldInvert)
        }

        guard let data = bitmapData, let planePtr = data._plane0 else {
            return nil
        }

        return (Self.immortalSpan(planePtr, count: Self.byteCount), shouldInvert: shouldInvert)
    }
    
    // CFUniCharGetBitmapForPlane
    internal func bitmap(forPlane plane: Int, isInverted: Bool) -> Data {
        
        if let (src, invertBitmapData) = _bitmapPtrForPlane(plane) {
            let shouldInvert = invertBitmapData ? !isInverted : isInverted
            
            // Fast path: for non-inverted, initialize Data using the pointer to avoid allocation
            if !shouldInvert {
                // Not actually unsafe because plane 0 is static data and an assembled plane is never freed
                let data = src.withUnsafeBufferPointer { buffer in
                    Data(
                        bytesNoCopy: UnsafeMutableRawPointer(mutating: buffer.baseAddress!),
                        count: Self.byteCount,
                        deallocator: .none
                    )
                }
                return data
            }
        }
        switch bitmapResult(forPlane: plane, isInverted: isInverted) {
        case .bitmapFilled:
            // Slower path: for inverted / illegal case, we need to initialize new Data and fill it
            return Data(capacity: Self.byteCount) { output in
                output.withOutputSpan(of: UInt8.self) { typedOutput in
                    appendBitmap(forPlane: plane, isInverted: isInverted, to: &typedOutput)
                }
            }
        case .bitmapEmpty:
            return _CharacterSet.allZeros()
        case .bitmapAll:
            return _CharacterSet.allOnes()
        }
    }

    internal func bitmapResult(forPlane plane: Int, isInverted: Bool) -> BitmapResult {
        if hasBitmap(forPlane: plane) {
            return .bitmapFilled
        }
        switch charset {
        case .illegal:
            return (14...16).contains(plane) ? .bitmapFilled : (isInverted ? .bitmapEmpty : .bitmapAll)
        case .control, .whitespace, .whitespaceAndNewline, .newline:
            return plane == 0 ? .bitmapFilled : (isInverted ? .bitmapAll : .bitmapEmpty)
        default:
            return isInverted ? .bitmapAll : .bitmapEmpty
        }
    }

    internal func appendBitmap(forPlane plane: Int, isInverted: Bool, to output: inout OutputSpan<UInt8>) {
        let byteCount = min(output.freeCapacity, Self.byteCount)
        precondition(byteCount > 0)

        if let (src, invertBitmapData) = _bitmapPtrForPlane(plane) {
            let shouldInvert = invertBitmapData ? !isInverted : isInverted
            if shouldInvert {
                for i in 0..<byteCount {
                    output.append(~src[i])
                }
            } else {
                output._append(copying: src.extracting(0..<byteCount))
            }
            return
        }

        switch bitmapResult(forPlane: plane, isInverted: isInverted) {
        case .bitmapEmpty:
            output.append(repeating: 0x00, count: byteCount)
        case .bitmapAll:
            output.append(repeating: 0xFF, count: byteCount)
        case .bitmapFilled:
            if charset == .illegal {
                if plane == 14 {
                    let asciiRange: UInt8 = isInverted ? 0xFF : 0x00
                    let otherRange: UInt8 = isInverted ? 0x00 : 0xFF
                    output.append(0x02)
                    for i in 1..<byteCount {
                        let isAsciiRange = (i >= (0x20 / 8)) && (i < (0x80 / 8))
                        output.append(isAsciiRange ? asciiRange : otherRange)
                    }
                } else {
                    output.append(repeating: isInverted ? 0xFF : 0x00, count: byteCount)
                    let specialIndex = Self.byteCount - 5
                    if specialIndex < byteCount {
                        var mutableSpan = output.mutableSpan
                        var appended = mutableSpan._mutatingExtracting(last: byteCount)
                        appended[specialIndex] = isInverted ? 0x3F : 0xC0
                    }
                }
            } else {
                output.append(repeating: isInverted ? 0xFF : 0x00, count: byteCount)
                var mutableSpan = output.mutableSpan
                var appended = mutableSpan._mutatingExtracting(last: byteCount)
                if charset == .whitespaceAndNewline || charset == .newline {
                    for i in Self.newlineScalars.indices {
                        _CharacterSet.modifyBitmap(isInverted ? .remove : .add, char: Self.newlineScalars[i], mutableSpan: &appended)
                    }
                }
                if charset != .newline {
                    for i in Self.whitespaceScalars.indices {
                        _CharacterSet.modifyBitmap(isInverted ? .remove : .add, char: Self.whitespaceScalars[i], mutableSpan: &appended)
                    }
                }
            }
        }
    }

    // CFUniCharGetNumberOfPlanes
    internal var _numberOfPlanes: Int {
        switch charset {
        case .control, .controlAndFormatter:
            return 15
        case .whitespace, .newline, .whitespaceAndNewline:
            return 1
        case .illegal:
            return 17
        default:
            guard let tableIndex = _bitmapTableIndex else {
                preconditionFailure("\(charset) has no bitmap table")
            }
            return Int(Self.bitmapData(at: tableIndex)._numPlanes)
        }
    }
    
    // Read the C tables only here, and do not inline these functions. The tables are `static` in a C header, so every source file that reads them, directly or through inlined code, can get its own copy in the binary.
    @inline(never)
    private static func bitmapData(at tableIndex: Int) -> __CFUniCharBitmapData {
        getCFUniCharBitmapDataArray().advanced(by: tableIndex).pointee
    }

    @inline(never)
    private static func bitmapPages() -> UnsafePointer<UInt8> {
        getCFUniCharBitmapPages()
    }

    // MARK: Helper methods
    internal func isWhitespace(_ scalar: Unicode.Scalar) -> Bool {
        return (scalar.value == 0x0020) || (scalar.value == 0x0009) || (scalar.value == 0x00A0) || (scalar.value == 0x1680) || (scalar.value >= 0x2000 && scalar.value <= 0x200B) || (scalar.value == 0x202F) || (scalar.value == 0x205F) || (scalar.value == 0x3000)
    }
    
    internal func isNewline(_ scalar: Unicode.Scalar) -> Bool {
        return ((scalar.value >= 0x000A && scalar.value <= 0x000D) || (scalar.value == 0x0085) || (scalar.value == 0x2028) || (scalar.value == 0x2029))
    }

    static let uppercaseLetters = Self.init(type: .uppercaseLetter)
    static let lowercaseLetters = Self.init(type: .lowercaseLetter)
    static let caseIgnorables = Self.init(type: .caseIgnorable)
    static let hfsPlusDecomposables = Self.init(type: .hfsPlusDecomposable)
    static let graphemeExtends = Self.init(type: .graphemeExtend)
    static let canonicalDecomposables = Self.init(type: .canonicalDecomposable)
}

extension _CharacterSet {
    private static let allOnesCached = Data(capacity: __kCFBitmapSize) { outputSpan in
        outputSpan.append(repeating: 0xFF, count: __kCFBitmapSize, as: UInt8.self)
    }
    
    private static let allZerosCached = Data(capacity: __kCFBitmapSize) { outputSpan in
        outputSpan.append(repeating: 0x00, count: __kCFBitmapSize, as: UInt8.self)
    }
    
    static func allOnes(count: Int = __kCFBitmapSize) -> Data {
        if count == __kCFBitmapSize {
            return allOnesCached
        }
        return Data(capacity: count) { outputSpan in
            outputSpan.append(repeating: 0xFF, count: count, as: UInt8.self)
        }
    }
    
    static func allZeros(count: Int = __kCFBitmapSize) -> Data {
        if count == __kCFBitmapSize {
            return allZerosCached
        }
        return Data(capacity: count) { outputSpan in
            outputSpan.append(repeating: 0x00, count: count, as: UInt8.self)
        }
    }
}
