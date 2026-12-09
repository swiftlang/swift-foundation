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
    struct DirectoryEntry : ~Copyable {
        /// The relative path (within the bundle) of this directory.
        let path: FileSystemRepresentation
        let files: UniqueArray<FileEntry>
        
        /// Subdirectory part of the path, if it exists.
        let subdirectoryRange: Range<Int>?

        /// lproj directory name, including lproj suffix.
        let lprojRange: Range<Int>?
                
        init(directory: borrowing FileSystemRepresentation, lproj: borrowing FileSystemRepresentation?, subdirectory: borrowing FileSystemRepresentation?, files: consuming UniqueArray<FileEntry>) {
            var lprojRange: Range<Int>?
            var subdirectoryRange: Range<Int>?
            path = directory.withTemporaryConcatenation(lproj, subdirectory, nullTerminated: true) { path, _, lproj, subdirectory, _ in
                lprojRange = lproj
                subdirectoryRange = subdirectory
                return FileSystemRepresentation(copying: path)
            }
            self.lprojRange = lprojRange
            self.subdirectoryRange = subdirectoryRange
            self.files = files
        }
        
        // MARK: -
        
        var localizationName: Span<UInt8>? {
            @_lifetime(borrow self)
            borrowing get {
                if let lprojRange, !lprojRange.isEmpty, lprojRange.count > 6 {
                    return path.contentsSpan.extracting(lprojRange.lowerBound..<lprojRange.upperBound - 6)
                } else {
                    return nil
                }
            }
        }
        
        /// Returns true if `subdirectory` appears in the path *and* not at the start of the string.
        func subdirectoryInPath(_ subdirectoryToCheck: borrowing FileSystemRepresentation) -> Bool {
            // This can only return true if we have both an lprojName and a subdirectory. So check lprojName for non-nil first.
            guard lprojRange != nil else {
                return false
            }
            
            guard let subdirectoryRange, !subdirectoryRange.isEmpty else {
                return false
            }
            
            return subdirectoryToCheck.contentsSpan.contentsEqual(to: path.contentsSpan.extracting(subdirectoryRange))
        }
                
        /// Returns true if `self` has the same `lproj` as another entry.
        func sameLProjComponent(as entry: borrowing DirectoryEntry) -> Bool {
            if let lprojRange, let otherLProj = entry.lprojRange {
                return path.contentsSpan.extracting(lprojRange).contentsEqual(to: entry.path.contentsSpan.extracting(otherLProj))
            }
            
            return false
        }
    }

    /// A fully-parsed entry in the search table.
    struct FileEntry : ~Copyable /*, CustomStringConvertible, CustomDebugStringConvertible*/ {
        var isDirectory: Bool
        var isLink: Bool
        var isUnknown: Bool
        
        /// Relative part of the entry's path - after the base URL of the bundle and the resources directory of the bundle version. Includes the file name, subdirectory, and lprojName.
        let fullFileName: FileSystemRepresentation
        
        /// Ranges of various parts of the file name.
        let split: SplitFileName
        
        // MARK: -
        
        // Order of arguments is the order they are used to make up the relative path that we know about here.
        init(fileName: Span<UInt8>, isDirectory: Bool, isLink: Bool, isUnknown: Bool, productAndPlatform: ProductAndPlatform) {
            
            split = SplitFileName(name: fileName, productAndPlatform: productAndPlatform)            
            self.fullFileName = FileSystemRepresentation(copying: fileName)
            self.isDirectory = isDirectory
            self.isLink = isLink
            self.isUnknown = isUnknown
        }
        
        private init(copying other: borrowing FileEntry) {
            fullFileName = other.fullFileName.copy()
            isDirectory = other.isDirectory
            isLink = other.isLink
            isUnknown = other.isUnknown
            split = other.split
        }
        
        func copy() -> FileEntry {
            Self(copying: self)
        }
        
        // MARK: -
        
        var debugDescription: String {
            return fullFileName.string + (isDirectory ? " (directory)" : "")
        }
        
        var description: String {
            debugDescription
        }
        
        // MARK: -
        
        /// File name part of the path.
        var fileName: Span<UInt8> {
            @_lifetime(borrow self)
            borrowing get {
                fullFileName.contentsSpan.extracting(split.name)
            }
        }
        
        /// The number of bytes in the file name.
        var fileNameByteCount: Int {
            fileName.count
        }
        
        /// Name of the file without the extension.
        var stem: Span<UInt8> {
            @_lifetime(borrow self)
            borrowing get {
                fullFileName.contentsSpan.extracting(split.stem)
            }
        }
        
        /// The name of the file with the product and platform removed, if they are present.
        func withNoProductOrPlatform<T: ~Copyable>(_ body: (Span<UInt8>) throws -> T) rethrows -> T {
            try split.withNoProductOrPlatform(in: fullFileName.contentsSpan, body)
        }
        
        var order: ProductPlatformOrder {
            ProductPlatformOrder(hasProduct: split.hasProduct, hasPlatform: split.hasPlatform)
        }
        
        var startType: Span<UInt8>? {
            @_lifetime(borrow self)
            borrowing get {
                guard let range = split.startType else {
                    return nil
                }
            
                return fullFileName.contentsSpan.extracting(range)
            }
        }
        
        var endType: Span<UInt8>? {
            @_lifetime(borrow self)
            borrowing get {
                guard let range = split.endType else {
                    return nil
                }
            
                return fullFileName.contentsSpan.extracting(range)
            }
        }
        
        // The following read the spans inside the entry, so that the spans do not have to outlive the borrow of the entry.
        
        var startTypeString: String? {
            guard let startType else {
                return nil
            }
            return try? String(copying: UTF8Span(validating: startType))
        }
        
        var endTypeString: String? {
            guard let endType else {
                return nil
            }
            return try? String(copying: UTF8Span(validating: endType))
        }
        
        var fileNameString: String? {
            try? String(copying: UTF8Span(validating: fileName))
        }
        
        // MARK: -
        
        static func compareByBaseName(_ lhsEntry: borrowing FileEntry, _ rhsEntry: borrowing FileEntry) -> ComparisonResult {
            lhsEntry.withNoProductOrPlatform { lhs in
                rhsEntry.withNoProductOrPlatform { rhs in
                    let baseNameOrder = FileSystemRepresentation.compare(lhs, rhs)
                    switch baseNameOrder {
                    case .orderedAscending:
                        return .orderedAscending
                    case .orderedDescending:
                        return .orderedDescending
                    case .orderedSame:
                        // Now sort by other attributes.
                        
                        // This is the order - most specific to least specific, in which we want to prefer picking our files.
                        //         WithProductWithPlatform (both kinds)
                        //         NoProductWithPlatform,
                        //         WithProductNoPlatform,
                        //         NoProductNoPlatform,

                        // e.g.
                        //   baseName-iphoneos~ipad
                        //   baseName-iphoneos
                        //   baseName~ipad
                        //   baseName

                        // We want the most specific one to be sorted *first*. When binary sorting, that will be the result of searching for the base name.
                        // In other words, the higher the order value - the earlier it should appear in the list. That is why the following comparison may appear backwards at first.
                        
                        if lhsEntry.order > rhsEntry.order {
                            return .orderedAscending
                        } else if lhsEntry.order < rhsEntry.order {
                            return .orderedDescending
                        } else {
                            return .orderedSame
                        }
                    }
                }
            }
        }
        
        // MARK: - URL and Path Helpers
        
        func relativeURL(at base: URL, relativeDirectory: borrowing FileSystemRepresentation) -> URL? {
            fullFileName.relativeURL(at: base, relativeDirectory: relativeDirectory, isDirectory: isDirectory)
        }

        func absoluteURL(at base: borrowing FileSystemRepresentation, relativeDirectory: borrowing FileSystemRepresentation) -> URL? {
            fullFileName.absoluteURL(at: base, relativeDirectory: relativeDirectory, isDirectory: isDirectory)
        }

        func parentRelativeURL(at base: borrowing FileSystemRepresentation, relativeDirectory: borrowing FileSystemRepresentation) -> URL? {
            fullFileName.parentRelativeURL(at: base, relativeDirectory: relativeDirectory, isDirectory: isDirectory)
        }
        
        func path(at base: borrowing FileSystemRepresentation, relativeDirectory: borrowing FileSystemRepresentation) -> String? {
            fullFileName.path(at: base, relativeDirectory: relativeDirectory)
        }

        /// The file system representation of `base`, then `relativeDirectory`, then the file name.
        func fileSystemRepresentation(at base: borrowing FileSystemRepresentation, relativeDirectory: borrowing FileSystemRepresentation) -> FileSystemRepresentation {
            var path = base.copy()
            path.appendPathComponent(relativeDirectory)
            path.appendPathComponent(fullFileName)
            return path
        }
    }
}
