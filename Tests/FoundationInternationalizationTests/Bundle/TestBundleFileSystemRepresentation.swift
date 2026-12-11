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

import Testing

#if canImport(TestSupport)
import TestSupport
#endif

#if FOUNDATION_FRAMEWORK
@testable import Foundation
#elseif canImport(FoundationInternationalization)
@testable import FoundationEssentials
@testable import FoundationInternationalization
#endif // FOUNDATION_FRAMEWORK

@Suite("Bundle FileSystemRepresentation")
private struct BundleFileSystemRepresentationTests {
    @Test func appendPathComponent() throws {
        // #require does not support non-copyable types
        var base = FileSystemRepresentation(copying: "hello")!
        let component = FileSystemRepresentation(copying: "there")!
        
        base.appendPathComponent(component)
        #expect(base.nullTerminatedSpan[base.nullTerminatedSpan.count - 1] == 0)
    }

    /// `path(at:relativeDirectory:)` backs `Bundle.path(forResource:ofType:)`. It must produce exactly the same path as the URL-producing equivalent, including for results short enough to fit in a small `String` (15 UTF-8 bytes or fewer), where `String(unsafeUninitializedCapacity:)` hands back a buffer larger than requested.
    @Test func resourcePathMatchesResourceURL() throws {
        func check(base: String, directory: String, name: String, sourceLocation: SourceLocation = #_sourceLocation) {
            // #require does not support non-copyable types.
            let baseRep = FileSystemRepresentation(copying: base)!
            let directoryRep = FileSystemRepresentation(copying: directory)!
            let nameRep = FileSystemRepresentation(copying: name)!

            let path = nameRep.path(at: baseRep, relativeDirectory: directoryRep)
            let url = nameRep.absoluteURL(at: baseRep, relativeDirectory: directoryRep, isDirectory: false)

            #expect(path == url?.fileSystemPath(), "path(at:relativeDirectory:) disagrees with absoluteURL(at:relativeDirectory:isDirectory:)", sourceLocation: sourceLocation)
        }

        // Short enough to land in a small String.
        check(base: "/tmp", directory: "", name: "f")
        check(base: "/tmp", directory: "r", name: "f.txt")
        check(base: "/a/b", directory: "c", name: "d.txt")
        // Exactly at, and either side of, the small String boundary of 15 UTF-8 bytes.
        check(base: "/aaaa", directory: "bbbb", name: "cccc")
        check(base: "/aaaa", directory: "bbbb", name: "ccccc")
        check(base: "/aaaa", directory: "bbbb", name: "cccccc")
        // Beyond the small String boundary.
        check(base: "/Applications/Some.app", directory: "Contents/Resources", name: "myFile.txt")
    }

    /// A `FileSystemRepresentation` is always null terminated, because its bytes get handed to C APIs.
    @Test func alwaysNullTerminated() throws {
        func checkNullTerminated(_ rep: borrowing FileSystemRepresentation, _ what: String, sourceLocation: SourceLocation = #_sourceLocation) {
            let span = rep.nullTerminatedSpan
            let count = span.count
            #expect(count > 0, "\(what) has no bytes at all", sourceLocation: sourceLocation)
            if count > 0 {
                let last = span[count - 1]
                #expect(last == 0, "\(what) is not null terminated", sourceLocation: sourceLocation)
            }
        }

        checkNullTerminated(FileSystemRepresentation(copying: "")!, "FileSystemRepresentation(copying: \"\")")
        checkNullTerminated(FileSystemRepresentation(copying: "/a/b")!, "FileSystemRepresentation(copying: \"/a/b\")")

        // Copying an empty span must still yield a null terminator.
        let empty = UniqueArray<UInt8>()
        checkNullTerminated(FileSystemRepresentation(copying: empty.span), "FileSystemRepresentation(copying: <empty span>)")

        // Copying a span that already ends in a null must not add a second one.
        let terminated = FileSystemRepresentation(copying: "/a/b")!
        let copied = terminated.copy()
        checkNullTerminated(copied, "FileSystemRepresentation.copy()")
        let copiedCount = copied.nullTerminatedSpan.count
        let terminatedCount = terminated.nullTerminatedSpan.count
        #expect(copiedCount == terminatedCount, "copy() changed the length")
    }

    /// Bundle paths are canonicalized by dropping trailing separators, so that two spellings of one directory land on one cache entry and `bundlePath` reads back the way callers wrote it.
    @Test func droppingTrailingSlashes() {
        #expect(""._droppingTrailingSlashes == "")
        #expect("/"._droppingTrailingSlashes == "/")
        #expect("//"._droppingTrailingSlashes == "/")
        #expect("/a"._droppingTrailingSlashes == "/a")
        #expect("/a/"._droppingTrailingSlashes == "/a")
        #expect("/a//"._droppingTrailingSlashes == "/a")
        #expect("/a/b.bundle"._droppingTrailingSlashes == "/a/b.bundle")
        #expect("/a/b.bundle/"._droppingTrailingSlashes == "/a/b.bundle")
    }
}
