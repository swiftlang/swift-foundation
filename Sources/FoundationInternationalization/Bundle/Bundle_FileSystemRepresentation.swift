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

// For memcmp and memcpy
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

extension String {
    /// The most bytes that the file system representation of this string can need, including the null terminator.
    var bundleMaxFileSystemRepresentationSize: Int {
#if canImport(Darwin) || FOUNDATION_FRAMEWORK
        maxFileSystemRepresentationSize
#else
        utf8.count + 1
#endif
    }
}

private enum BundleFileSystemRepresentationError: Error {
    case insufficientSpace
}

extension UTF8Span {
    /// Appends the file system representation of the string to `output`.
    func bundleFileSystemRepresentation(into output: inout OutputSpan<UInt8>, nullTerminated: Bool) throws {
#if canImport(Darwin) || FOUNDATION_FRAMEWORK
        // The file systems of Apple platforms keep names in a decomposed form
        try fileSystemRepresentation(into: &output, nullTerminated: nullTerminated)
#else
        // The file systems of other platforms keep the bytes of a name as they are
        let bytes = span
        guard output.freeCapacity >= bytes.count + (nullTerminated ? 1 : 0) else {
            throw BundleFileSystemRepresentationError.insufficientSpace
        }
        for index in 0..<bytes.count {
            output.append(bytes[index])
        }
        if nullTerminated {
            output.append(0)
        }
#endif
    }
}

/// A null-terminated "bag of bytes" type used for file names.
struct FileSystemRepresentation: ~Copyable {
    private var storage: UniqueArray<UInt8>
    
    // MARK: -
    
    init() {
        storage = UniqueArray(repeating: 0, count: 1)
    }
    
    init(capacity: Int) {
        // Leave room for the null byte
        storage = UniqueArray(minimumCapacity: capacity + 1)
        storage.append(0)
    }
    
    init(copying span: Span<UInt8>) {
        // An empty span has no terminator, so it needs one added just like any other span that does not end in null.
        let endsInNull = span.last == 0
        storage = UniqueArray(minimumCapacity: span.count + (endsInNull ? 0 : 1))
        storage.append(copying: span)
        if !endsInNull {
            storage.append(0)
        }
    }
    
    init(_ bytes: consuming UniqueArray<UInt8>) {
        storage = bytes
        if storage.last != 0 {
            storage.append(0)
        }
    }
    
    init?(copying string: String) {
        guard !string.isEmpty else {
            storage = UniqueArray(repeating: 0, count: 1)
            return
        }
        
        let fsRep = try? UniqueArray(capacity: string.bundleMaxFileSystemRepresentationSize) { outputBuffer in
            try string.utf8Span.bundleFileSystemRepresentation(into: &outputBuffer, nullTerminated: true)
        }
        
        if var fsRep {
            // Shrink to save memory
            // TODO: PERF: This doesn't use `realloc`
            fsRep.setCapacity(fsRep.count)
            storage = fsRep
        } else {
            return nil
        }
    }
    
    init?(copying url: URL) {
        // TODO: PERF: Make this more performant with less buffer filling and copying
        let path = url.fileSystemPath()
        self.init(copying: path)
    }
    
    init(capacity: Int = 1025, _ into: (inout OutputSpan<UInt8>) throws -> Void) throws {
        // Leave room for a null byte from the capacity
        storage = try UniqueArray(capacity: capacity + 1, initializingWith: { outputSpan in
            try into(&outputSpan)
        })
        if storage.last != 0 {
            storage.append(0)
        }
        // Shrink to save memory
        storage.setCapacity(storage.count)
    }
    
    // MARK: -
    
    func copy() -> FileSystemRepresentation {
        FileSystemRepresentation(copying: storage.span)
    }
    
    // MARK: -

    /// A null terminated span of the file system representation.
    ///
    /// If you need to pass this to a C API, try:
    /// ```
    /// try myPath.span.withUnsafeBufferPointer { buffer in
    ///     xyz(buffer.baseAddress!)
    /// }
    /// ```
    var nullTerminatedSpan: Span<UInt8> {
        @_lifetime(self)
        get {
            storage.span
        }
    }
    
    /// A non-null terminated span of the file system representation.
    var contentsSpan: Span<UInt8> {
        @_lifetime(self)
        get {
            nullTerminatedSpan.extracting(droppingLast: 1)
        }
    }

    /// The range which represents the contents (no null terminator).
    var contentsRange: Range<Int> {
        0..<contentsSpan.count
    }
    
    /// Count includes the null byte.
    var countIncludingNull: Int {
        storage.count
    }
    
    var countOmittingNull: Int {
        storage.count - 1
    }
    
    /// `true` if the representation is *only* a `NULL` byte.
    var isEmpty: Bool {
        // Given that we are always null-terminated, this should be the only case where count == 1.
        storage.count == 1
    }
    
    var string: String {
        guard !contentsSpan.isEmpty else {
            return ""
        }
#if targetEnvironment(exclaveKit)
        // ExclaveKit has no FileManager, and its file system encoding is UTF-8
        return contentsSpan.withUnsafeBytes { buffer in
            String(decoding: buffer, as: UTF8.self)
        }
#else
        return contentsSpan.withUnsafeBytes { uint8Buffer in
            uint8Buffer.withMemoryRebound(to: CChar.self) { buffer in
                // TODO: PERF: This is reported as a leak for some reason
                FileManager.default.string(withFileSystemRepresentation: buffer.baseAddress!, length: buffer.count)
            }
        }
#endif
    }
        
    // MARK: -
    
    func starts(with byte: UInt8) -> Bool {
        // Check this first, because we may be "empty" in the sense that we have only a NULL.
        guard !isEmpty else {
            return false
        }
        return storage.first == byte
    }
    
    func starts(with span: Span<UInt8>) -> Bool {
        guard contentsSpan.count >= span.count else {
            return false
        }
        
        return contentsEqual(to: span, in: 0..<span.count)
    }
    
    func ends(with span: Span<UInt8>) -> Bool {
        guard span.count <= contentsSpan.count else {
            return false
        }
        
        return contentsEqual(to: span, in: (contentsSpan.count - span.count)..<contentsSpan.count)
    }
    
    func lastIndex(of byte: UInt8) -> Int? {
        contentsSpan.lastIndex(of: byte)
    }
    
    func lastIndex(where predicate: (UInt8) throws -> Bool) rethrows -> Int? {
        try contentsSpan.lastIndex(where: predicate)
    }
    
    // MARK: -
    
    @discardableResult
    private mutating func append(_ component: Span<UInt8>, prefixSlash: Bool) -> Range<Int> {
        guard !component.isEmpty else {
            return 0..<0
        }
        
        let componentHasNull = component[component.count - 1] == 0

        guard !isEmpty else {
            storage = UniqueArray(capacity: componentHasNull ? component.count : component.count + 1, initializingWith: { outputSpan in
                for i in 0..<component.count {
                    outputSpan.append(component[i])
                }
                if !componentHasNull {
                    outputSpan.append(0)
                }
            })
            return 0..<storage.count - 1
        }
        
        // We need to copy the contents of the component into our storage. Start by overwriting the current null byte - the component will have one as well.
        storage.removeLast() // Remove the last NULL.
        if prefixSlash {
            if storage.isEmpty {
                storage.append(UInt8(ascii: "/"))
            } else if let storageLast = storage.last, storageLast != UInt8(ascii: "/") {
                storage.append(UInt8(ascii: "/"))
            }
        }
        
        // Start after the slash, if we added one
        let componentStart = storage.count
        
        // This will copy the component span.
        storage.append(copying: component)
        
        // Ensure null termination
        if !componentHasNull {
            storage.append(0)
        }
        
        return componentStart..<storage.count - 1 // do not include null
    }
    
    @discardableResult
    private mutating func append(_ component: borrowing FileSystemRepresentation, prefixSlash: Bool) -> Range<Int> {
        append(component.contentsSpan, prefixSlash: prefixSlash)
    }
    
    mutating func append(_ char: UInt8) {
        // Replace the NULL byte, then append it again.
        storage[storage.count - 1] = char
        storage.append(0)
    }

    @discardableResult
    mutating func appendPathComponent(_ component: borrowing FileSystemRepresentation) -> Range<Int> {
        append(component, prefixSlash: true)
    }

    @discardableResult
    mutating func append(_ component: borrowing FileSystemRepresentation) -> Range<Int> {
        append(component, prefixSlash: false)
    }

    @discardableResult
    mutating func appendPathComponent(_ component: String) -> Range<Int> {
        let componentFSRep = FileSystemRepresentation(copying: component)!
        return appendPathComponent(componentFSRep)
    }

    @discardableResult
    mutating func appendPathComponent(_ component: Span<UInt8>) -> Range<Int> {
        append(component, prefixSlash: true)
    }

    @discardableResult
    mutating func append(_ component: String) -> Range<Int> {
        let componentFSRep = FileSystemRepresentation(copying: component)!
        return append(componentFSRep, prefixSlash: false)
    }
    
    @discardableResult
    mutating func append(_ component: Span<UInt8>) -> Range<Int> {
        append(component, prefixSlash: false)
    }

    mutating func dropFirst(_ n: Int = 1) {
        // Ensure we don't remove the NULL byte.
        precondition(n < countOmittingNull - 1, "Attempt to remove more than capacity")
        storage.removeSubrange(0..<n)
    }
    
    mutating func removeSubrange(_ range: Range<Int>) {
        // Ensure we don't remove the NULL byte.
        precondition(range.upperBound < countOmittingNull - 1, "Attempt to remove more than capacity")
        storage.removeSubrange(range)
    }
    
    // MARK: -

    static func areInIncreasingOrder(_ lhs: borrowing Self, _ rhs: borrowing Self) -> Bool {
        self.areInIncreasingOrder(lhs.contentsSpan, rhs.contentsSpan)
    }

    // Until we have `Comparable` conformance.
    static func areInIncreasingOrder(_ lhs: Span<UInt8>, _ rhs: Span<UInt8>) -> Bool {
        let eq = compare(lhs, rhs)
        switch eq {
        case .orderedAscending, .orderedSame: return true
        case .orderedDescending: return false
        }
    }
    
    static func compare(_ lhs: Span<UInt8>, _ rhs: Span<UInt8>) -> ComparisonResult {
        // Check for empty buffers first, so we do not force unwrap them below.
        if lhs.isEmpty && rhs.isEmpty {
            return .orderedSame
        } else if lhs.isEmpty {
            // rhs is non-empty and lhs is empty. empty spans are less than any other span.
            return .orderedAscending
        } else if rhs.isEmpty {
            // lhs is empty and rhs is non-empty. non-empty spans are greater than any other span.
            return .orderedDescending
        }
        
        if lhs.count == rhs.count {
            let eq = lhs.withUnsafeBufferPointer { lhsBuffer in
                rhs.withUnsafeBufferPointer { rhsBuffer in
                    memcmp(lhsBuffer.baseAddress!, rhsBuffer.baseAddress!, lhsBuffer.count)
                }
            }
            
            if eq == 0 {
                return .orderedSame
            } else if eq < 0 {
                return .orderedAscending
            } else {
                return .orderedDescending
            }
        } else if lhs.count < rhs.count {
            // lhs is shorter than rhs
            let eq = lhs.withUnsafeBufferPointer { lhsBuffer in
                rhs.withUnsafeBufferPointer { rhsBuffer in
                    memcmp(lhsBuffer.baseAddress!, rhsBuffer.baseAddress!, lhsBuffer.count)
                }
            }
            if eq == 0 || eq < 0 {
                // shorter spans are less than, so if we are equal up to the count of lhs (shorter), we are less than
                return .orderedAscending
            } else {
                return .orderedDescending
            }
        } else {
            // lhs is longer than rhs
            let eq = lhs.withUnsafeBufferPointer { lhsBuffer in
                rhs.withUnsafeBufferPointer { rhsBuffer in
                    memcmp(lhsBuffer.baseAddress!, rhsBuffer.baseAddress!, rhsBuffer.count)
                }
            }
            if eq == 0 || eq > 0 {
                // longer spans are greater than, so if we are equal up to the count of rhs (which is longer), we are greater than
                return .orderedDescending
            } else {
                return .orderedAscending
            }
        }
    }
    
    func equal(to other: borrowing FileSystemRepresentation) -> Bool {
        contentsEqual(to: other.contentsSpan)
    }
    
    func contentsEqual(to other: Span<UInt8>, in range: Range<Int>? = nil) -> Bool {
        let searchSpan = if let range {
            contentsSpan.extracting(range)
        } else {
            contentsSpan
        }
        
        guard other.count == searchSpan.count else {
            return false
        }
        
        if searchSpan.count == 0 {
            // Sure, empty values are equal
            return true
        }
        
        return other.withUnsafeBufferPointer { otherBuffer in
            return searchSpan.withUnsafeBufferPointer { contentsBuffer in
                memcmp(otherBuffer.baseAddress!, contentsBuffer.baseAddress!, otherBuffer.count) == 0
            }
        }
    }
}

// MARK: - Bundle Extensions

extension FileSystemRepresentation {    
    // MARK: - URL Helpers
    
    static internal func _withTemporaryAllocation<T, R>(of type: T.Type, capacity: Int, _ body: (inout OutputSpan<T>) throws -> R) rethrows -> R where T : ~Copyable, R : ~Copyable {
        return try Swift.withUnsafeTemporaryAllocation(of: T.self, capacity: capacity) { buffer in
            var output = OutputSpan(buffer: buffer, initializedCount: 0)
            defer {
                _ = output.finalize(for: buffer)
                // Work around a compiler limitation, even though we will never use output again
                output = OutputSpan()
            }
            return try body(&output)
        }
    }
    
    /// Appends `component` to `output`, with a "/" before it if `output` is not empty and does not already end in "/". An empty component adds nothing. Returns the range of the component in `output`.
    @discardableResult
    static func appendPathComponent(_ component: Span<UInt8>, to output: inout OutputSpan<UInt8>) -> Range<Int> {
        guard !component.isEmpty else {
            return output.count..<output.count
        }
        if !output.span.isEmpty && !output.span.ends(with: UInt8(ascii: "/")) {
            output.append(UInt8(ascii: "/"))
        }
        let start = output.count
        output.append(contentsOf: component)
        return start..<output.count
    }

    func withTemporaryConcatenation<T: ~Copyable>(
        _ a: borrowing FileSystemRepresentation? = nil,
        _ b: borrowing FileSystemRepresentation? = nil,
        _ c: borrowing FileSystemRepresentation? = nil,
        nullTerminated: Bool,
        body: (Span<UInt8>, Range<Int>, Range<Int>?, Range<Int>?, Range<Int>?) throws -> T) rethrows -> T
    {
        let aCount = a._borrowingMap { $0.countOmittingNull } ?? 0
        let bCount = b._borrowingMap { $0.countOmittingNull } ?? 0
        let cCount = c._borrowingMap { $0.countOmittingNull } ?? 0

        // Add slashes in. This doesn't have to be exact, it's a max.
        // slashes for (self, a, b) + 1 null == +4
        let totalSize = self.countOmittingNull + aCount + bCount + cCount + 4
        return try Self._withTemporaryAllocation(of: UInt8.self, capacity: totalSize) { output in
            let selfRange = Self.appendPathComponent(contentsSpan, to: &output)
            let aRange = a._borrowingMap { Self.appendPathComponent($0.contentsSpan, to: &output) }
            let bRange = b._borrowingMap { Self.appendPathComponent($0.contentsSpan, to: &output) }
            let cRange = c._borrowingMap { Self.appendPathComponent($0.contentsSpan, to: &output) }
            if nullTerminated {
                output.append(0)
            }
            return try body(output.span, selfRange, aRange, bRange, cRange)
        }
    }
    
    /// This version uses a non-optional "a" so that an existing non-optional borrowed value can be passed in without a copy.
    func withTemporaryConcatenation<T: ~Copyable>(
        _ a: borrowing FileSystemRepresentation,
        _ b: borrowing FileSystemRepresentation? = nil,
        _ c: borrowing FileSystemRepresentation? = nil,
        nullTerminated: Bool,
        body: (Span<UInt8>, Range<Int>, Range<Int>, Range<Int>?, Range<Int>?) throws -> T) rethrows -> T
    {
        let bCount = b._borrowingMap { $0.countOmittingNull } ?? 0
        let cCount = c._borrowingMap { $0.countOmittingNull } ?? 0

        // Add slashes in. This doesn't have to be exact, it's a max.
        // slashes for (self, a, b) + 1 null == +4
        let totalSize = self.countOmittingNull + a.countOmittingNull + bCount + cCount + 4
        return try Self._withTemporaryAllocation(of: UInt8.self, capacity: totalSize) { output in
            let selfRange = Self.appendPathComponent(contentsSpan, to: &output)
            let aRange = Self.appendPathComponent(a.contentsSpan, to: &output)
            let bRange = b._borrowingMap { Self.appendPathComponent($0.contentsSpan, to: &output) }
            let cRange = c._borrowingMap { Self.appendPathComponent($0.contentsSpan, to: &output) }
            if nullTerminated {
                output.append(0)
            }
            return try body(output.span, selfRange, aRange, bRange, cRange)
        }
    }

    /// This version uses a non-optional "a" and "b" so that an existing non-optional borrowed value can be passed in without a copy.
    func withTemporaryConcatenation<T: ~Copyable>(
        _ a: borrowing FileSystemRepresentation,
        _ b: borrowing FileSystemRepresentation,
        _ c: borrowing FileSystemRepresentation? = nil,
        nullTerminated: Bool,
        body: (Span<UInt8>, Range<Int>, Range<Int>, Range<Int>, Range<Int>?) throws -> T) rethrows -> T
    {
        let cCount = c._borrowingMap { $0.countOmittingNull } ?? 0

        // Add slashes in. This doesn't have to be exact, it's a max.
        // slashes for (self, a, b) + 1 null == +4
        let totalSize = self.countOmittingNull + a.countOmittingNull + b.countOmittingNull + cCount + 4
        return try Self._withTemporaryAllocation(of: UInt8.self, capacity: totalSize) { output in
            let selfRange = Self.appendPathComponent(contentsSpan, to: &output)
            let aRange = Self.appendPathComponent(a.contentsSpan, to: &output)
            let bRange = Self.appendPathComponent(b.contentsSpan, to: &output)
            let cRange = c._borrowingMap { Self.appendPathComponent($0.contentsSpan, to: &output) }
            if nullTerminated {
                output.append(0)
            }
            return try body(output.span, selfRange, aRange, bRange, cRange)
        }
    }


    func relativeURL(at base: URL, relativeDirectory: borrowing FileSystemRepresentation, isDirectory: Bool) -> URL? {
        relativeDirectory.withTemporaryConcatenation(self, nullTerminated: true) { span, _, _, _, _ in
            span.withUnsafeBufferPointer {
                $0.withMemoryRebound(to: CChar.self) {
                    URL(fileURLWithFileSystemRepresentation: $0.baseAddress!, isDirectory: isDirectory, relativeTo: base)
                }
            }
        }
    }

    func absoluteURL(at base: borrowing FileSystemRepresentation, relativeDirectory: borrowing FileSystemRepresentation, isDirectory: Bool) -> URL? {
        base.withTemporaryConcatenation(relativeDirectory, self, nullTerminated: true) { span, _, _, _, _ in
            span.withUnsafeBufferPointer {
                $0.withMemoryRebound(to: CChar.self) {
                    URL(fileURLWithFileSystemRepresentation: $0.baseAddress!, isDirectory: isDirectory, relativeTo: nil)
                }
            }
        }
    }

    /// A URL with this file name as its relative part, and the absolute URL of the directory that has the file in it as its base.
    func parentRelativeURL(at base: borrowing FileSystemRepresentation, relativeDirectory: borrowing FileSystemRepresentation, isDirectory: Bool) -> URL? {
        let directoryURL = base.withTemporaryConcatenation(relativeDirectory, nullTerminated: true) { span, _, _, _, _ in
            span.withUnsafeBufferPointer {
                $0.withMemoryRebound(to: CChar.self) {
                    URL(fileURLWithFileSystemRepresentation: $0.baseAddress!, isDirectory: true, relativeTo: nil)
                }
            }
        }
        return withTemporaryConcatenation(nullTerminated: true) { span, _, _, _, _ in
            span.withUnsafeBufferPointer {
                $0.withMemoryRebound(to: CChar.self) {
                    URL(fileURLWithFileSystemRepresentation: $0.baseAddress!, isDirectory: isDirectory, relativeTo: directoryURL)
                }
            }
        }
    }
    
    func path(at base: borrowing FileSystemRepresentation, relativeDirectory: borrowing FileSystemRepresentation) -> String? {
        base.withTemporaryConcatenation(relativeDirectory, self, nullTerminated: false) { span, _, _, _, _ in
            span.withUnsafeBufferPointer { tempBuffer in
                guard let source = tempBuffer.baseAddress, tempBuffer.count > 0 else {
                    return ""
                }

                return String(unsafeUninitializedCapacity: tempBuffer.count) { buffer in
                    // The buffer handed to us may be larger than the capacity we asked for, so copy and report only the bytes we actually have.
                    let _ = memcpy(buffer.baseAddress!, source, tempBuffer.count)
                    return tempBuffer.count
                }
            }
        }
    }
}

extension Span<UInt8> {
    func withTemporaryConcatenation<T: ~Copyable>(
        _ a: Span<UInt8>,
        _ b: Span<UInt8>,
        _ c: Span<UInt8>,
        nullTerminated: Bool,
        body: (Span<UInt8>) throws -> T) rethrows -> T
    {
        // Add slashes in. This doesn't have to be exact, it's a max.
        // slashes for (self, a, b) + 1 null == +4
        let totalSize = count + a.count + b.count + c.count + 4
        return try FileSystemRepresentation._withTemporaryAllocation(of: UInt8.self, capacity: totalSize) { output in
            FileSystemRepresentation.appendPathComponent(self, to: &output)
            FileSystemRepresentation.appendPathComponent(a, to: &output)
            FileSystemRepresentation.appendPathComponent(b, to: &output)
            FileSystemRepresentation.appendPathComponent(c, to: &output)
            if nullTerminated {
                output.append(0)
            }
            
            return try body(output.span)
        }
    }
    
    var lastPathComponentRange: Range<Int> {
        guard count > 0 else {
            return 0..<0
        }

        guard let lastSlash = lastIndex(of: UInt8(ascii: "/")) else {
            // No slash, just return self
            return 0..<count
        }
        
        if lastSlash == count - 1 {
            // We have a trailing slash. Ignore it and all slashes that directly precede it
            var lastNonSlash: Int? = nil
            var i = lastSlash - 1
            while i >= 0 {
                if self[i] != UInt8(ascii: "/") {
                    lastNonSlash = i
                    break
                }
                i -= 1
            }
            
            guard let lastNonSlash else {
                // String is all slashes, return a bare slash
                return 0..<1
            }
            
            // i is currently at lastNonSlash
            i -= 1
            var previousSlash: Int? = nil
            while i >= 0 {
                if self[i] == UInt8(ascii: "/") {
                    previousSlash = i
                    break
                }
                i -= 1
            }
            
            guard let previousSlash else {
                return 0..<lastNonSlash + 1
            }
            
            return previousSlash + 1..<lastNonSlash + 1
        } else {
            // Not a trailing slash, return the component after it
            return lastSlash + 1..<count
        }
    }
    
    /// The directory depth after following this path, starting at `depth`. Each `..` takes one level off, each other component adds one, and `.` and empty components do nothing. Stops as soon as the depth is below zero, because the path has left the directory it started in.
    func pathDepth(startingAt depth: Int) -> Int {
        var depth = depth
        withSplits(separator: UInt8(ascii: "/"), omittingEmptySubsequences: true) { component in
            if component.count == 1, component[0] == UInt8(ascii: ".") {
                return true
            }

            if component.count == 2, component[0] == UInt8(ascii: "."), component[1] == UInt8(ascii: ".") {
                depth -= 1
            } else {
                depth += 1
            }
            
            if depth < 0 {
                return false // do not continue
            }
            
            return true // continue
        }
        return depth
    }
    
    /// True if this path goes up out of the directory it starts in, where that directory is `depth` levels inside the bundle.
    func containsPathEscape(startingAt depth: Int) -> Bool {
        pathDepth(startingAt: depth) < 0
    }
}

extension FileSystemRepresentation: FileSystemRepresentable {
    func withFileSystemRepresentation<R>(_ block: (UnsafePointer<CChar>?) throws -> R) rethrows -> R {
        try self.nullTerminatedSpan.withUnsafeBytes { ptr in
            try ptr.withMemoryRebound(to: CChar.self) { ccharBuf in
                try block(ccharBuf.baseAddress)
            }
        }
    }
    
    var path: String {
        self.string
    }
    
    var urlForError: URL? {
        // Use path
        nil
    }
}
