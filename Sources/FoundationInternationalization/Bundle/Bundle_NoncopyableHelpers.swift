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

#if canImport(FoundationEssentials)
import FoundationEssentials
#endif

// For memcmp
#if canImport(Darwin)
import Darwin
#elseif canImport(Android)
@preconcurrency import Android
#elseif canImport(Glibc)
@preconcurrency import Glibc
#elseif canImport(Musl)
@preconcurrency import Musl
#elseif os(Windows)
import CRT
#elseif os(WASI)
@preconcurrency import WASILibc
#endif

extension UniqueArray where Element: ~Copyable {
    /// Sort the `UniqueArray` in-place using heapsort and a custom comparison operation.
    mutating func heapsort<E: Error>(by compare: (borrowing Element, borrowing Element) throws(E) -> ComparisonResult) throws(E) {
        guard count > 1 else {
            return
        }
        
        // Based on implementation of Heapsort at Wikipedia https://en.wikipedia.org/wiki/Heapsort
        try edit { span throws(E) in
            func leftChild(_ i: Int) -> Int {
                2 * i + 1
            }
            
            func parent(_ i: Int) -> Int {
                (i - 1) / 2 // truncated towards zero, which is floor
            }
            
            func heapify(_ span: inout OutputSpan<Element>, count: Int) throws(E) {
                // Start at first leaf node
                var start = parent(count - 1) + 1
                
                while start > 0 {
                    // Go to last non-heap node
                    start -= 1
                    
                    // Sift down the node at start the place where all nodes below that index are in heap order
                    try siftDown(&span, root: start, end: count)
                }
            }
            
            func siftDown(_ span: inout OutputSpan<Element>, root: Int, end: Int) throws(E) {
                var root = root
                // While the root has at least one child
                while leftChild(root) < end {
                    var child = leftChild(root)
                    // If there is a right child and that child is greater
                    if child + 1 < end {
                        if try compare(span[child], span[child + 1]) == .orderedAscending {
                            child += 1
                        }
                    }
                    
                    if try compare(span[root], span[child]) == .orderedAscending {
                        span.swapAt(root, child)
                        // Continue sifting
                        root = child
                    } else {
                        // The root holds the largest element. Or, the elements at `root` and `child` are equal. Finish.
                        return
                    }
                }
            }
            
            // Build the heap in the span so that the largest value is at the root
            try heapify(&span, count: span.count)
            
            var end = span.count
            while end > 1 {
                // Reduce the heap size
                end -= 1
                
                // span[0] is the root and largest value. Swapping it moves it to the front of the sorted elements.
                span.swapAt(end, 0)
                
                // Fix up the heap property
                try siftDown(&span, root: 0, end: end)
            }
        }
    }
    
    /// Search for a matching element.
    /// Precondition: Sorted, no duplicate elements (or indeterminate answer will be returned).
    /// Why pass the search `T` in then pass it to the closure? It's easier to use with non-escapable and non-copyable elements, so the compiler doesn't think you are consuming it.
    /// Pass `true` for `firstDuplicate` if duplicate entries are allowed to exist (perhaps they have some other data which is not compared, but not equal for non-search purposes). This is a more expensive search as we will always have to at least check the entry at the result-1 to see if it is a duplicate.
    func binarySearch<T: ~Copyable & ~Escapable>(for search: borrowing T, by compare: (borrowing Element, borrowing T) throws -> ComparisonResult) rethrows -> Int? {
        guard count > 0 else {
            return nil
        }
        
        guard count > 1 else {
            return try compare(span[0], search) == .orderedSame ? 0 : nil
        }
        
        var left = 0
        var right = count - 1
        while left <= right {
            let middle = left + ((right - left) / 2) // swift naturally floors this
            let result = try compare(span[middle], search)
            switch result {
            case .orderedAscending:
                left = middle + 1
            case .orderedDescending:
                right = middle - 1
            case .orderedSame:
                // found it!
                return middle
            }
        }
        return nil
    }
    
    /// Search for the leftmost element in the list. If there exist duplicates then the leftmost is the one we will return.
    /// Precondition: Sorted
    /// Why pass the search `T` in then pass it to the closure? It's easier to use with non-escapable and non-copyable elements, so the compiler doesn't think you are consuming it.
    func binarySearchLeftmost<T: ~Copyable & ~Escapable>(for search: borrowing T, by compare: (borrowing Element, borrowing T) throws -> ComparisonResult) rethrows -> Int? {
        guard count > 0 else {
            return nil
        }
        
        guard count > 1 else {
            return try compare(span[0], search) == .orderedSame ? 0 : nil
        }
        
        var left = 0
        var right = count
        var found = false
        while left < right {
            let middle = left + ((right - left) / 2) // swift naturally floors this
            let result = try compare(span[middle], search)
            switch result {
            case .orderedAscending:
                left = middle + 1
            case .orderedDescending:
                right = middle
            case .orderedSame:
                right = middle
                found = true
            }
        }
        
        if found {
            return left
        } else {
            return nil
        }
    }

    
    /// Precondition: Sorted
    @discardableResult
    mutating func insertSorted(_ element: consuming Element, by compare: (borrowing Element, borrowing Element) throws -> ComparisonResult) rethrows -> Int {
        guard count > 0 else {
            append(element)
            return count - 1
        }
        
        var left = 0
        var right = count - 1
        while left <= right {
            let middle = left + ((right - left) / 2) // swift naturally floors this
            let result = try compare(span[middle], element)
            switch result {
            case .orderedAscending:
                left = middle + 1
            case .orderedDescending:
                right = middle - 1
            case .orderedSame:
                // the two elements are equal - we can just put it here
                insert(element, at: middle)
                return middle
            }
        }
        
        // left is the insertion point
        insert(element, at: left)
        return left
    }
}

extension UniqueArray where Element: Comparable {
    /// Sort the `UniqueArray` in-place using heapsort and standard `Comparable` conformance.
    mutating func heapsort() {
        heapsort {
            if $0 < $1 { return .orderedAscending }
            else if $0 > $1 { return .orderedDescending }
            else { return .orderedSame }
        }
    }
    
    func binarySearch(for element: borrowing Element) -> Int? {
        binarySearch(for: element) {
            if $0 < $1 { return .orderedAscending }
            else if $0 > $1 { return .orderedDescending }
            else { return .orderedSame }
        }
    }

    func binarySearchLeftmost(for element: borrowing Element) -> Int? {
        binarySearchLeftmost(for: element) {
            if $0 < $1 { return .orderedAscending }
            else if $0 > $1 { return .orderedDescending }
            else { return .orderedSame }
        }
    }

    mutating func insertSorted(_ element: consuming Element) {
        insertSorted(element) {
            if $0 < $1 { return .orderedAscending }
            else if $0 > $1 { return .orderedDescending }
            else { return .orderedSame }
        }
    }
}

extension UniqueArray where Element : ~Copyable {
    internal func compactMap<T>(_ body: (borrowing Element) throws -> T?) rethrows -> [T] {
        try Array<T>(unsafeUninitializedCapacity: count) { buffer, initializedCount in
            var actual = 0
            for i in 0..<count {
                if let r = try body(self[i]) {
                    buffer.initializeElement(at: actual, to: r)
                    actual += 1
                }
            }
            initializedCount = actual
        }
    }
}

#if !FOUNDATION_FRAMEWORK
// Foundation.framework declares `first` and `last` for `UniqueArray` in BPlistKeyedUnarchiverDecoder_ObjC.swift.
extension UniqueArray where Element: Copyable /* Avoid ownership problems */ {
    var last: Element? {
        if isEmpty { nil }
        else { self[count - 1] }
    }
    
    var first: Element? {
        if isEmpty { nil }
        else { self[0] }
    }
}
#endif

extension OutputSpan {
    /// Append the contents of the given span to this output span.
    mutating func append(contentsOf bytes: Span<Element>) where Element : ConvertibleToBytes & ConvertibleFromBytes {
        _append(copying: bytes)
    }
}

extension Span<UInt8> {
    func contentsEqual(to otherSpan: Span<UInt8>, in range: Range<Int>? = nil) -> Bool {
        let selfSpan = if let range {
            // extract a part of self to compare
            extracting(range)
        } else {
            // compare all of self
            self
        }
        
        guard selfSpan.count == otherSpan.count else {
            return false
        }
        
        guard selfSpan.count != 0 else {
            // Empty spans have equal contents
            return true
        }
        
        return otherSpan.withUnsafeBufferPointer { otherBuffer in
            return selfSpan.withUnsafeBufferPointer { selfBuffer in
                memcmp(otherBuffer.baseAddress!, selfBuffer.baseAddress!, otherBuffer.count) == 0
            }
        }
    }
    
    func starts(with byte: UInt8) -> Bool {
        // Check this first, because we may be "empty" in the sense that we have only a NULL.
        guard !isEmpty else {
            return false
        }
        return self[0] == byte
    }

    func starts(with other: Span<UInt8>) -> Bool {
        guard count >= other.count else {
            return false
        }
        
        guard other.count > 0 else {
            // we always start with nothing, I guess?
            return true
        }
        
        return contentsEqual(to: other, in: 0..<other.count)
    }
    
    func ends(with other: Span<UInt8>) -> Bool {
        guard count >= other.count else {
            return false
        }
        
        guard other.count > 0 else {
            // we always end with nothing, I guess?
            return true
        }
        
        return contentsEqual(to: other, in: count - other.count..<count)
    }
    
    func ends(with value: UInt8) -> Bool {
        guard count > 0 else { return false }
        return extracting(last: 1)[0] == value
    }
}

extension Span where Element : Equatable {
    func withSplits(
        separator: Element,
        omittingEmptySubsequences: Bool = true,
        body: (Span<Element>) throws -> Bool) rethrows
    {
        var subSequenceStart: Index = 0
        
        func appendSubsequence(end: Index) throws -> Bool {
            if subSequenceStart == end && omittingEmptySubsequences {
                return true
            }
            return try body(extracting(subSequenceStart..<end))
        }
        
        if isEmpty {
            _ = try appendSubsequence(end: count)
            return
        }
        
        var subSequenceEnd = subSequenceStart
        let cachedEndIndex = count
        while subSequenceEnd != cachedEndIndex {
            if self[subSequenceEnd] == separator {
                let doContinue = try appendSubsequence(end: subSequenceEnd)
                subSequenceEnd += 1
                subSequenceStart = subSequenceEnd
                
                if !doContinue {
                    return // TODO
                }
                continue
            }
            subSequenceEnd += 1
        }
        
        if subSequenceStart != cachedEndIndex || !omittingEmptySubsequences {
            let _ = try body(extracting(subSequenceStart..<cachedEndIndex))
        }
    }
}
