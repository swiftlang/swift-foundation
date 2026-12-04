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

#if FOUNDATION_FRAMEWORK
internal import _ForSwiftFoundation
#endif

extension BundleQueryTable {
    /// - Parameter resourcesDirectoryDepth: The number of directories between the bundle and the directory the lookup starts in. The directory part of a name with ".." can go up this many levels above the resources directory and stay inside the bundle.
    static func withNormalizedNameAndSubdirectory<T>(name: String, type: String?, subdirectory: String?, resourcesDirectoryDepth: Int, body: (Span<UInt8>, Span<UInt8>) throws -> T) rethrows -> T? {
        
        let typeCount = if let type, !type.isEmpty {
            // Add 1 for a potential additional "."
            type.bundleMaxFileSystemRepresentationSize + 1
        } else {
            0
        }
        
        // Actual total may be less than this amount
        let totalCount = name.bundleMaxFileSystemRepresentationSize + typeCount
        
        // Normalize the resource name by converting it to file system representation. Otherwise when we look for the key in our tables, it will not match.
        return try FileSystemRepresentation._withTemporaryAllocation(of: UInt8.self, capacity: totalCount) { nameOutputSpan -> T? in
            do {
                try name.utf8Span.bundleFileSystemRepresentation(into: &nameOutputSpan, nullTerminated: false)
                // Append the type, if we have it
                if let type, !type.isEmpty {
                    let span = type.utf8Span
                    if span.span[0] != UInt8(ascii: ".") {
                        nameOutputSpan.append(UInt8(ascii: "."))
                    }
                    try span.bundleFileSystemRepresentation(into: &nameOutputSpan, nullTerminated: false)
                }
            } catch {
                // If we can't build a fsrep, just bail
                return nil
            }
            
            // Make sure we're not using path info in the resource name
            let searchNameRange = nameOutputSpan.span.lastPathComponentRange
            
            // A subdirectory with ".." must not leave the resources directory. The directory part of the name continues from where the subdirectory ends, and together they must not leave the bundle, so a name can go above the resources directory. The directory part of the name continues from where the subdirectory ends, so "../a" is fine in subdirectory "S" but not on its own. The last path component of the name is not part of the directory, so it is not counted.
            let nameDirectoryEnd = searchNameRange.lowerBound > 0 && searchNameRange.count > 1 ? searchNameRange.lowerBound - 1 : 0
            if nameOutputSpan.span.count == 2 && nameOutputSpan.span[0] == UInt8(ascii: ".") && nameOutputSpan.span[1] == UInt8(ascii: ".") {
                // A name that is just ".." is the parent directory, not a file in it
                return nil
            }
            guard searchNameRange.lowerBound > 0 && searchNameRange.count > 1 else {
                // There is no last path component in the name, the common path. Pass the subdirectory and name through as-is.
                if let subdirectory {
                    return try FileSystemRepresentation._withTemporaryAllocation(of: UInt8.self, capacity: subdirectory.bundleMaxFileSystemRepresentationSize) { subdirectoryOutputSpan in
                        let subdirectorySpan = subdirectory.utf8Span
                        do {
                            try subdirectorySpan.bundleFileSystemRepresentation(into: &subdirectoryOutputSpan, nullTerminated: false)
                        } catch {
                            return nil
                        }
                        
                        if subdirectoryOutputSpan.span.containsPathEscape(startingAt: 0) {
                            return nil
                        }
                        
                        // Due to a quirk of the previous implementation, if the subdirectory was absolute we just ignored the leading /.
                        if subdirectorySpan.span.starts(with: UInt8(ascii: "/")) {
                            return try body(nameOutputSpan.span, subdirectoryOutputSpan.span.extracting(1..<subdirectoryOutputSpan.span.count))
                        } else {
                            return try body(nameOutputSpan.span, subdirectoryOutputSpan.span)
                        }
                    }
                } else {
                    return try body(nameOutputSpan.span, Span())
                }
            }
            
            // We have to split the subdirectory component out of name and put it into the subdirectory part.
            if let subdirectory, !subdirectory.isEmpty {
                // Concatenate the two of these. The bytes of name before its last path component (which ends in a slash) go after the subdirectory. The maximum size of the subdirectory has room for a null that we do not write here, which is room for the slash between the two.
                let subdirectoryTotalCount = subdirectory.bundleMaxFileSystemRepresentationSize + searchNameRange.lowerBound
                return try FileSystemRepresentation._withTemporaryAllocation(of: UInt8.self, capacity: subdirectoryTotalCount) { subdirectoryOutputSpan in
                    let subdirectorySpan = subdirectory.utf8Span
                    do {
                        // First, put the subdirectory in
                        try subdirectorySpan.bundleFileSystemRepresentation(into: &subdirectoryOutputSpan, nullTerminated: false)
                        
                        if !subdirectoryOutputSpan.span.ends(with: UInt8(ascii: "/")) {
                            subdirectoryOutputSpan.append(UInt8(ascii: "/"))
                        }
                        
                        let subdirectoryDepth = subdirectoryOutputSpan.span.pathDepth(startingAt: 0)
                        if subdirectoryDepth < 0 || nameOutputSpan.span.extracting(0..<nameDirectoryEnd).pathDepth(startingAt: resourcesDirectoryDepth + subdirectoryDepth) < 0 {
                            return nil
                        }
                        
                        // Next, put the subdirectory part from name in here. Take 1 off the count to remove the trailing slash.
                        subdirectoryOutputSpan.append(contentsOf: nameOutputSpan.span.extracting(0..<searchNameRange.lowerBound - 1))
                    } catch {
                        return nil
                    }
                    
                    // Due to a quirk of the previous implementation, if the subdirectory was absolute we just ignored the leading /.
                    if subdirectorySpan.span.starts(with: UInt8(ascii: "/")) {
                        return try body(
                            nameOutputSpan.span.extracting(searchNameRange),
                            subdirectoryOutputSpan.span.extracting(1..<subdirectoryOutputSpan.span.count)
                        )
                    } else {
                        return try body(
                            nameOutputSpan.span.extracting(searchNameRange),
                            subdirectoryOutputSpan.span
                        )
                    }
                }
            } else {
                if nameOutputSpan.span.extracting(0..<nameDirectoryEnd).containsPathEscape(startingAt: resourcesDirectoryDepth) {
                    return nil
                }
                
                // Count the subdirectory part as a different buffer
                return try body(
                    // Name (last path component)
                    nameOutputSpan.span.extracting(searchNameRange.lowerBound..<searchNameRange.upperBound),
                    // Subdirectory (before last path component)
                    nameOutputSpan.span.extracting(0..<searchNameRange.lowerBound - 1)
                )
            }
        }
    }    
}
