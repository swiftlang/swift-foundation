//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2014 - 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//

import Testing

#if canImport(TestSupport)
import TestSupport
#endif

#if canImport(Darwin)
import Darwin
#elseif canImport(Android)
@preconcurrency import Android
#elseif canImport(Glibc)
@preconcurrency import Glibc
#elseif canImport(Musl)
@preconcurrency import Musl
#elseif canImport(ucrt)
@preconcurrency import ucrt
#endif

#if FOUNDATION_FRAMEWORK
@testable import Foundation
#else
@testable import FoundationEssentials
#endif // FOUNDATION_FRAMEWORK


// The large data tests are in their own file so that a test runner can run them apart from other tests: they allocate several gigabytes, which can starve other tests that run at the same time.

#if _pointerBitWidth(_64)
let largeCount = Int(Int32.max)
#elseif _pointerBitWidth(_32)
let largeCount = Int(Int16.max)
#else
#error("This test needs updating")
#endif

private var availableMemory: UInt64 {
    #if canImport(Darwin) && !os(macOS)
    // If the system has imposed memory limits on this process, provide the remaining memory within that limit
    let remainingWithinLimits = UInt64(os_proc_available_memory())
    if remainingWithinLimits != 0 {
        return remainingWithinLimits
    }
    #endif
    // Otherwise, provide the total memory available to the system
    return ProcessInfo.processInfo.physicalMemory
}

// These tests require allocating an extremely large amount of data and are serialized to prevent the test runner from using all available memory at once
@Suite("Large Data Tests",
   .serialized, // Tests are serialized to avoid allocating large amounts of data concurrently
   .enabled(if: // Tests can create up to two large datas, require space for at least 3 to ensure we have sufficient room
        availableMemory > (largeCount * 3),
        "This device does not have sufficient memory to run large data tests (\(availableMemory) bytes available, \(largeCount * 3) bytes required)"
    )
)
struct LargeDataTests {

    @Test
    func largeSliceDataSpan() throws {
        let source = Data(repeating: 0, count: largeCount).dropFirst()
        #expect(source.startIndex != 0)
        let span = source.span
        let isEmpty = span.isEmpty
        #expect(!isEmpty)
    }
    
    @Test
    func largeSliceDataMutableSpan() throws {
#if !canImport(Darwin) || FOUNDATION_FRAMEWORK
        var source = Data(repeating: 0, count: largeCount).dropFirst()
        #expect(source.startIndex != 0)
        var span = source.mutableSpan
        #expect(span.count == largeCount - 1)
        let i = try #require(span.indices.dropFirst().randomElement())
        span[i] = .max
        #expect(source[i] == 0)
        #expect(source[i+1] == .max)
#endif
    }
    
    @Test
    func largeSliceDataMutableRawSpan() throws {
        var source = Data(repeating: 0, count: largeCount).dropFirst()
        #expect(source.startIndex != 0)
        var span = source.mutableBytes
        let byteCount = span.byteCount
        #expect(byteCount == largeCount - 1)
        let i = try #require(span.byteOffsets.dropFirst().randomElement())
        span.storeBytes(of: -1, toByteOffset: i, as: Int8.self)
        #expect(source[i] == 0)
        #expect(source[i+1] == .max)
    }
    
    @Test func validateMutation_cow_largeMutableBytes() {
        // Avoid copying a large data on platforms with constrained memory limits
        #if !canImport(Darwin) || os(macOS)
        var data = Data(count: largeCount)
        let heldData = data
        var bytes = data.mutableBytes
        bytes.storeBytes(of: 1, toByteOffset: 0, as: UInt8.self)
        
        #expect(data[0] == 1)
        #expect(heldData[0] == 0)
        #endif
        
        var data2 = Data(count: largeCount)
        // Escape the pointer to compare after a mutation without dereferencing the pointer
        let originalPointer = data2.allocationForComparison
        
        var bytes2 = data2.mutableBytes
        bytes2.storeBytes(of: 1, toByteOffset: 0, as: UInt8.self)
        #expect(data2[0] == 1)
        #expect(data2.allocationForComparison == originalPointer)
    }
    
    @Test func validateMutation_cow_largeMutableSpan() {
        // Avoid copying a large data on platforms with constrained memory limits
        #if !canImport(Darwin) || os(macOS)
        var data = Data(count: largeCount)
        let heldData = data
        var bytes = data.mutableSpan
        bytes[0] = 1
        
        #expect(data[0] == 1)
        #expect(heldData[0] == 0)
        #endif
        
        var data2 = Data(count: largeCount)
        // Escape the pointer to compare after a mutation without dereferencing the pointer
        let originalPointer = data2.allocationForComparison
        
        var bytes2 = data2.mutableSpan
        bytes2[0] = 1
        #expect(data2[0] == 1)
        #expect(data2.allocationForComparison == originalPointer)
    }

    @Test func largeRepresentationOutputRawSpanInitAndAppend() throws {
        struct LocalError: Error, Equatable {}

        var data = Data(capacity: largeCount) {
            #expect($0.freeCapacity == largeCount)
            $0.append(repeating: .max, count: $0.freeCapacity, as: UInt8.self)
        }
        expectLargeIfLegacyABI(data)
        #expect(data.count == largeCount)

        // exercise `LargeSlice.append()`
        data.append(addingCount: 20) {
            #expect($0.freeCapacity == 20)
            $0.append(51)
        }
        #expect(data.count == largeCount+1)
        #expect(data.last == 51)
        try? data.append(addingCount: 10) {
            #expect($0.freeCapacity == 10)
            $0.append(52)
            throw LocalError()
        }
        #expect(data.count == largeCount+2)
        #expect(data.last == 52)

        // transform from the `InlineData` form to the `LargeSlice` form
        data = Data([1, 2, 3])
        data.append(addingCount: largeCount) {
            #expect($0.freeCapacity == largeCount)
            $0.append(repeating: .max, count: $0.freeCapacity, as: UInt8.self)
        }
        expectLargeIfLegacyABI(data)
        #expect(data.count == largeCount + 3)

        // transform from the `InlineSlice` form to the `LargeSlice` form
        data = Data(0..<24)
        data.append(addingCount: largeCount) {
            #expect($0.freeCapacity == largeCount)
            $0.append(repeating: .max, count: $0.freeCapacity, as: UInt8.self)
        }
        expectLargeIfLegacyABI(data)
        #expect(data.count == largeCount + 24)
    }

    @Test
    func appendToSlicedLargeSlicesWithOutputRawSpan() {
        let appendedValue: UInt8 = (7..<252).randomElement()!

        let data = Data(count: largeCount + 1000)
        #expect(data.count <= capacity(data))
        var slice = data.dropFirst(100).dropLast(100)
        #expect(slice.count <= capacity(slice))
        slice.append(addingCount: 2) {
            $0.append(appendedValue)
        }
        #expect(slice.last == appendedValue)

        slice = data.dropFirst(100).dropLast(100)
        _ = consume data
        slice.append(addingCount: 2) {
            $0.append(appendedValue)
        }
        #expect(slice.last == appendedValue)
    }

    @Test
    func appendToLargeSlice() {
        // Test behavior when the contents should get copied (non-unique)
        do {
            let original = Data(count: largeCount)
            var slice = original.suffix(1)
            #expect(slice.count == 1)
            let startCapacity = capacity(slice)
            slice.append(Data(repeating: 1, count: 25))
            #expect(capacity(slice) != startCapacity, "Appending did not trigger a reallocation")
            #expect(slice.count == 26)
            _fixLifetime(original) // Ensure original lives beyond the mutations above
        }

        // Test behavior when a copy is not required since contents are unique
        do {
            var slice: Data
            do {
                let original = Data(count: largeCount)
                slice = original.suffix(1)
            }
            #expect(slice.count == 1)
            let startCapacity = capacity(slice)
            slice.append(Data(repeating: 1, count: 25))
            #expect(capacity(slice) != startCapacity, "Appending did not trigger a reallocation")
            #expect(slice.count == 26)
        }
    }

    @Test
    func reserveCapacityLargeSlices() {
        // Test behavior when the contents should get copied (non-unique)
        do {
            let original = Data(count: largeCount)
            var slice = original.suffix(1)
            #expect(slice.count == 1)
            let startCapacity = capacity(slice)
            // 25 is smaller than the original capacity, but requires re-allocation to provide
            // space for 25 bytes after the existing byte at index 79
            slice.reserveCapacity(25)
            #expect(capacity(slice) != startCapacity, "Reserving capacity did not reallocate")
            let reservedPointer = slice.allocationForComparison
            slice.append(Data(repeating: 1, count: 25))
            #expect(slice.allocationForComparison == reservedPointer, "Appending within reserved capacity triggered a reallocation")
            _fixLifetime(original) // Ensure original lives beyond the mutations above
        }

        // Test behavior when a copy is not required since contents are unique
        do {
            var slice: Data
            do {
                let original = Data(count: largeCount)
                slice = original.suffix(1)
            }
            #expect(slice.count == 1)
            let startCapacity = capacity(slice)
            // 25 is smaller than the original capacity, but requires re-allocation to provide
            // space for 25 bytes after the existing byte at index 79
            slice.reserveCapacity(25)
            #expect(capacity(slice) != startCapacity, "Reserving capacity did not reallocate")
            let reservedPointer = slice.allocationForComparison
            slice.append(Data(repeating: 1, count: 25))
            #expect(slice.allocationForComparison == reservedPointer, "Appending within reserved capacity triggered a reallocation")
        }
    }

    @Test
    func appendWithOutputRawSpanExtendLargeSlice() {
        // Test behavior when the contents should get copied (non-unique)
        do {
            let original = Data(count: largeCount)
            var slice = original.suffix(1)
            #expect(slice.count == 1)
            let startCapacity = capacity(slice)
            slice.append(addingCount: 25) {
                #expect($0.freeCapacity == 25)
                $0.append(repeating: 1, count: 25, as: UInt8.self)
                #expect($0.isFull == true)
            }
            #expect(capacity(slice) != startCapacity, "Appending did not trigger a reallocation")
            #expect(slice.count == 26)
            _fixLifetime(original) // Ensure original lives beyond the mutations above
        }

        // Test behavior when a copy is not required since contents are unique
        do {
            var slice: Data
            do {
                let original = Data(count: largeCount)
                slice = original.suffix(1)
            }
            #expect(slice.count == 1)
            let startCapacity = capacity(slice)
            slice.append(addingCount: 25) {
                #expect($0.freeCapacity == 25)
                $0.append(repeating: 1, count: 25, as: UInt8.self)
                #expect($0.isFull == true)
            }
            #expect(capacity(slice) != startCapacity, "Appending did not trigger a reallocation")
            #expect(slice.count == 26)
        }
    }

    @Test func downgradeLargeToInline() {
        var large = Data(capacity: largeCount)
        large.append(0xAA)
        #expect(large.count == 1)
        #expect(large[0] == 0xAA)

        large = Data(count: largeCount)
        large[large.count - 1] = 0xCC
        large[0] = 0xAA
        large.replaceSubrange(1 ..< large.count - 1, with: CollectionOfOne(0xBB))
        #expect(large.count == 3)
        #expect(large[0] == 0xAA)
        #expect(large[1] == 0xBB)
        #expect(large[2] == 0xCC)
    }

    #if FOUNDATION_EXIT_TESTS
    @Test func resetBytesBounds() async {
        await #expect(processExitsWith: .failure) {
            var data = Data(count: largeCount)
            data.resetBytes(in: -1..<2)
        }

        await #expect(processExitsWith: .failure) {
            var data = Data(count: largeCount)
            data.resetBytes(in: (data.endIndex + 1) ..< (data.endIndex + 2))
        }
    }
    #endif
}

private func expectLargeIfLegacyABI(_ data: Data, sourceLocation: SourceLocation = #_sourceLocation) {
    #if DATA_LEGACY_ABI
    switch data._representation {
    case .empty:
        Issue.record("Expected data to be large but was empty", sourceLocation: sourceLocation)
    case .inline:
        Issue.record("Expected data to be large but was inline of count \(data.count)", sourceLocation: sourceLocation)
    case .slice:
        Issue.record("Expected data to be large but was slice of count \(data.count)", sourceLocation: sourceLocation)
    case .large:
        return
    }
    #endif
}

// Allocates `count` bytes without touching most of them, and sets a few bytes so the data is not all zeros.
private func generateLargeTestData(count: Int) -> Data {
    let buf = UnsafeMutableBufferPointer<UInt8>.allocate(capacity: count)
    for i in 0..<15 {
        for j in 0..<128 {
            buf[j * 1024 + i] = UInt8.random(in: 1..<42)
        }
    }
    return Data(bytesNoCopy: buf.baseAddress!, count: count, deallocator: .custom({ ptr, _ in
        ptr.deallocate()
    }))
}

extension LargeDataTests {
    // This test is placed in the LargeDataTests suite since it allocates an extremely large amount of memory for some devices
    @Test func readLargeFile() throws {
        let url = URL.temporaryDirectory.appendingPathComponent("testfile-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: url) }
        // More than 2 GB, if not 32-bit
        #if _pointerBitWidth(_32)
        let size = 0x7FFFFFFF
        #else
        let size = 0x80010000
        #endif
        
        let data = generateLargeTestData(count: size)
        
        try data.write(to: url)
        let read = try Data(contentsOf: url, options: .mappedIfSafe)
        
        // No need to compare the contents, but do compare the size
        #expect(data.count == read.count)
        
#if FOUNDATION_FRAMEWORK
        // Try the NSData path
        let readNS = try NSData(contentsOf: url, options: .mappedIfSafe) as Data
        #expect(data.count == readNS.count)
#endif
    }
}

#if FOUNDATION_FRAMEWORK
extension LargeDataTests {
    @Test func validateLargeSliceLegacyABI() throws {
        let data = Data(repeating: 0, count: largeCount)
        guard case var .large(slice) = data._representation else {
            Issue.record("Unexpected representation of `Data`")
            return
        }

        #expect(slice.count == largeCount)
        let countA = try slice.__testable_withUnsafeBytes { $0.count }
        #expect(countA == largeCount)

        #expect(slice[largeCount/2] == 0)
        let countB = try slice.__testable_withUnsafeMutableBytes {
            $0[largeCount/2] = 10
            return ($0.count, $0.count)
        }
        #expect(slice[largeCount/2] == 10)
        #expect(countB.0 == largeCount)

        #expect(slice.capacity >= largeCount)
        // don't force a reallocation, but do call the ABI function
        slice.__testable_reserveCapacity(200)
    }

}
#endif // FOUNDATION_FRAMEWORK
