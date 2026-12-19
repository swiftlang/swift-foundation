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

extension BundleVersion {
    // Convenience for testing - not efficient, don't put in the real implementation.
    var fileSystemRepresentation: FileSystemRepresentation {
        FileSystemRepresentation(copying: self.relativeResourcesDirectory)!
    }
}

extension Span<UInt8> {
    var string: String {
        String(copying: try! UTF8Span(validating: self))
    }
}

extension UniqueArray where Element : ~Copyable {
    internal func map<T>(_ body: (borrowing Element) throws -> T) rethrows -> [T] {
        try Array<T>(unsafeUninitializedCapacity: count) { buffer, initializedCount in
            for i in 0..<count {
                buffer.initializeElement(at: i, to: try body(self[i]))
            }
            initializedCount = count
        }
    }
}

@Suite("Bundle QueryTable")
private struct BundleQueryTableTests {
    @Test func testFindingEntries() throws {
        try BundleBuilder {
            Resources {
                PlainTextFile("hello.txt")
                PlainTextFile("hello2.txt")
                PlainTextFile("hello3.txt")
                ResourceSubdirectory("sub")
                PlainTextFile("sub/there.txt")
            }
        }.testURL { bundleURL in
            var queryTable = BundleQueryTable(url: bundleURL, forceCompatibleApp: false, isMain: false, filteredKeyPaths: nil)!

            let result = queryTable.withEntryByName(name: "hello", type: "txt", subdirectory: nil, languageSearchList: .inDirectory) { base, directory, entry in
                entry.absoluteURL(at: base, relativeDirectory: directory.path)!
            }
            let url = try #require(result)
            #expect(url.lastPathComponent == "hello.txt")
        }
    }
    
    @Test func testSortingForForceCompatibleApps() throws {
        try BundleBuilder {
            Resources {
                PlainTextFile("test_product_specific.strings")
                PlainTextFile("test_product_specific-macos.strings")
                PlainTextFile("test_product_specific~ipad.strings")
                PlainTextFile("test_product_specific-macos~ipad.strings")
            }
        }.testURL { bundleURL in
            var queryTable = BundleQueryTable(url: bundleURL, forceCompatibleApp: true, isMain: false, filteredKeyPaths: nil)!
            
            let result = queryTable.withEntryByName(name: "test_product_specific", type: ".strings", subdirectory: nil, languageSearchList: .inDirectory) { base, directory, entry in
                entry.absoluteURL(at: base, relativeDirectory: directory.path)!
            }
            let url = try #require(result)
#if os(macOS)
            #expect(url.lastPathComponent == "test_product_specific-macos~ipad.strings")
#elseif os(visionOS)
            #expect(url.lastPathComponent == "test_product_specific~ipad.strings")
#elseif os(iOS)
            let product = ProductAndPlatform.productName
            if product == "ipad" {
                // We should be loading "test_product_specific~ipad.strings".
                #expect(url.lastPathComponent == "test_product_specific~ipad.strings")
            } else if product == "iphone" {
                // We should be loading "test_product_specific.strings".
                #expect(url.lastPathComponent == "test_product_specific.strings")
            }
#else
            #expect(url.lastPathComponent == "test_product_specific.strings")
#endif
        }
    }
    
    @Test func testFindingLocalizedEntries() throws {
        try BundleBuilder {
            Resources {
                LProj("en") {
                    StringsTable("test") {
                        "stringskey" => "stringsval"
                    }
                }
            }
        }.testURL { bundleURL in
            var queryTable = BundleQueryTable(url: bundleURL, forceCompatibleApp: false, isMain: false, filteredKeyPaths: nil)!
            
            let result = queryTable.withEntryByName(name: "test", type: ".strings", subdirectory: nil, languageSearchList: .inDirectory) { base, directory, entry in
                entry.absoluteURL(at: base, relativeDirectory: directory.path)!
            }

            let url = try #require(result)
            #expect(url.lastPathComponent == "test.strings")
        }
    }
}

@Suite("Bundle InfoDictionary")
private struct BundleInfoDictionaryTests {
    @Test func testSimpleInfoDictionary() throws {
        try BundleBuilder {
            InfoPlist {
                "Test" => "Unlocalized"
            }
        }.testURL { bundleURL in
            let queryTable = BundleQueryTable(url: bundleURL, forceCompatibleApp: false, isMain: false, filteredKeyPaths: nil)!

#if FOUNDATION_FRAMEWORK
            let storage = queryTable.infoDictionary.contents.storage
#else
            let storage = queryTable.infoDictionary.contents
#endif
            let value = try #require(storage["Test"] as? String)
            #expect(value == "Unlocalized")
        }
    }
}

extension ProductAndPlatform {
    static var mockiPadAppOnMac: ProductAndPlatform {
        ProductAndPlatform(platform: "-macos", productName: nil, fallbackProductName: "~ipad")
    }
    
    static var mockMacApp: ProductAndPlatform {
        ProductAndPlatform(platform: "-macos", productName: nil, fallbackProductName: nil)
    }
}

@Suite("Bundle Entry")
private struct BundleEntryTests {
    @Test func testEntryWithProductAndPlatform() throws {
        let entry = BundleQueryTable.FileEntry(
            fileName: "hello.txt".utf8Span.span,
            isDirectory: false, isLink: false, isUnknown: false,
            productAndPlatform: .mockMacApp)
        
        #expect(entry.fileName.string == "hello.txt")
    }
    
    @Test func testEntryWithFallbackPlatform() throws {
#if os(macOS)
        // This test only makes sense on macOS, where we use the fallback platform.
        var a = UniqueArray<BundleQueryTable.FileEntry>()
        a.append(BundleQueryTable.FileEntry(fileName: "0.b".utf8Span.span, isDirectory: false, isLink: false, isUnknown: false, productAndPlatform: .mockiPadAppOnMac))
        a.append(BundleQueryTable.FileEntry(fileName: "a.b".utf8Span.span, isDirectory: false, isLink: false, isUnknown: false, productAndPlatform: .mockiPadAppOnMac))
        a.append(BundleQueryTable.FileEntry(fileName: "a-macos.b".utf8Span.span, isDirectory: false, isLink: false, isUnknown: false, productAndPlatform: .mockiPadAppOnMac))
        a.append(BundleQueryTable.FileEntry(fileName: "a~ipad.b".utf8Span.span, isDirectory: false, isLink: false, isUnknown: false, productAndPlatform: .mockiPadAppOnMac))
        a.append(BundleQueryTable.FileEntry(fileName: "a-macos~ipad.b".utf8Span.span, isDirectory: false, isLink: false, isUnknown: false, productAndPlatform: .mockiPadAppOnMac))

        a.heapsort() { lhs, rhs in
            BundleQueryTable.FileEntry.compareByBaseName(lhs, rhs)
        }

        let noProductOrPlatformNames = a.map { $0.withNoProductOrPlatform { String(copying: try! UTF8Span(validating: $0)) } }
        // All of the above have valid platforms and products, so they all have the same no-product/no-platform name.
        #expect(noProductOrPlatformNames == ["0.b", "a.b", "a.b", "a.b", "a.b"])

        let fileNames = a.map { $0.fileName.string }
        #expect(fileNames == ["0.b", "a-macos~ipad.b", "a-macos.b", "a~ipad.b", "a.b"])
        
        let fsRep = FileSystemRepresentation(copying: "a.b")!
        let found = a.binarySearchLeftmost(for: fsRep) { entry, name in
            entry.withNoProductOrPlatform { e in
                FileSystemRepresentation.compare(e, name.contentsSpan)
            }
        }
        // Ensure that the most preferred version is found (the first entry, even though we have 4 equal base names).
        #expect(found == 1)
#endif
    }
    
    @Test func testEntryWithRegularPlatform() throws {
        var a = UniqueArray<BundleQueryTable.FileEntry>()
        a.append(BundleQueryTable.FileEntry(fileName: "a.b".utf8Span.span, isDirectory: false, isLink: false, isUnknown: false, productAndPlatform: .mockMacApp))
        a.append(BundleQueryTable.FileEntry(fileName: "a-macos.b".utf8Span.span, isDirectory: false, isLink: false, isUnknown: false, productAndPlatform: .mockMacApp))
        a.append(BundleQueryTable.FileEntry(fileName: "a~ipad.b".utf8Span.span, isDirectory: false, isLink: false, isUnknown: false, productAndPlatform: .mockMacApp))
        a.append(BundleQueryTable.FileEntry(fileName: "a-macos~ipad.b".utf8Span.span, isDirectory: false, isLink: false, isUnknown: false, productAndPlatform: .mockMacApp))

        a.heapsort() { lhs, rhs in
            BundleQueryTable.FileEntry.compareByBaseName(lhs, rhs)
        }

        let noProductOrPlatformNames = a.map { $0.withNoProductOrPlatform { String(copying: try! UTF8Span(validating: $0)) } }
        // With no fallback platform, "~ipad" is considered part of the file name instead of a platform. Since ~ipad is not a valid platform, then "-macos~ipad" is also considered part of the file name instead of a prodcut/platform.
        // After that, we sort using memcmp, so "a-" winds up sorted before "a." and "a~".
        #expect(noProductOrPlatformNames == ["a-macos~ipad.b", "a.b", "a.b", "a~ipad.b"])
        
        let fileNames = a.map { $0.fileName.string }
        #expect(fileNames == ["a-macos~ipad.b", "a-macos.b", "a.b", "a~ipad.b"])
        
        let fsRep = FileSystemRepresentation(copying: "a.b")!
        let found = a.binarySearchLeftmost(for: fsRep) { entry, name in
            entry.withNoProductOrPlatform { e in
                FileSystemRepresentation.compare(e, name.contentsSpan)
            }
        }
        
        // The first match should be 1
        #expect(found == 1)
    }
}

@Suite("Bundle Search")
private struct BundleSearchTests {    
    @Test func testNormalizedNameSubdirectory() throws {
        BundleQueryTable.withNormalizedNameAndSubdirectory(
            name: "hello",
            type: "txt",
            subdirectory: nil,
            resourcesDirectoryDepth: 0)
        { name, subdir in
            #expect(name.string == "hello.txt")
            #expect(subdir.count == 0)
        }
        
        BundleQueryTable.withNormalizedNameAndSubdirectory(
            name: "hello.txt",
            type: nil,
            subdirectory: nil,
            resourcesDirectoryDepth: 0)
        { name, subdir in
            #expect(name.string == "hello.txt")
            #expect(subdir.count == 0)
        }

        BundleQueryTable.withNormalizedNameAndSubdirectory(
            name: "hello",
            type: "txt",
            subdirectory: "sub",
            resourcesDirectoryDepth: 0)
        { name, subdir in
            #expect(name.string == "hello.txt")
            #expect(subdir.string == "sub")
        }
        
        BundleQueryTable.withNormalizedNameAndSubdirectory(
            name: "subdir2/foo.txt",
            type: nil,
            subdirectory: "subdir1",
            resourcesDirectoryDepth: 0)
        { name, subdir in
            #expect(name.string == "foo.txt")
            #expect(subdir.string == "subdir1/subdir2")
        }

        BundleQueryTable.withNormalizedNameAndSubdirectory(
            name: "subdir2/foo",
            type: "txt",
            subdirectory: "subdir1",
            resourcesDirectoryDepth: 0)
        { name, subdir in
            #expect(name.string == "foo.txt")
            #expect(subdir.string == "subdir1/subdir2")
        }

        BundleQueryTable.withNormalizedNameAndSubdirectory(
            name: "subdir3/bar",
            type: "txt",
            subdirectory: "subdir1/subdir2",
            resourcesDirectoryDepth: 0)
        { name, subdir in
            #expect(name.string == "bar.txt")
            #expect(subdir.string == "subdir1/subdir2/subdir3")
        }

        BundleQueryTable.withNormalizedNameAndSubdirectory(
            name: "subdir3/bar.txt",
            type: nil,
            subdirectory: "subdir1/subdir2",
            resourcesDirectoryDepth: 0)
        { name, subdir in
            #expect(name.string == "bar.txt")
            #expect(subdir.string == "subdir1/subdir2/subdir3")
        }
    }
}

/// The names an image can have in the process. With `DYLD_IMAGE_SUFFIX` set to `_asan`, dyld loads `CoreFoundation_asan` in place of `CoreFoundation`, and `libxml2.2_asan.dylib` in place of `libxml2.2.dylib`.
private struct ImageName : Sendable, CustomTestStringConvertible {
    var plain: String
    var withSuffix: String

    var testDescription: String { plain }
}

private let imageNames = [
    ImageName(plain: "CoreFoundation", withSuffix: "CoreFoundation_asan"),
    ImageName(plain: "libxml2.2.dylib", withSuffix: "libxml2.2_asan.dylib"),
]

@Suite("Bundle Image Path Variants")
private struct BundleImagePathVariantTests {
    @Test func noSuffix() {
        for name in imageNames {
            for suffix in [nil, "", ":", ":::::"] as [String?] {
                #expect(BundleCache.loadedImagePathVariants(dyldImageSuffix: suffix, lastImagePathComponent: name.plain) == [name.plain], "\(name.plain) suffix \(suffix ?? "nil")")

                // The name of an image that is loaded with a suffix is not changed when no suffix is set
                #expect(BundleCache.loadedImagePathVariants(dyldImageSuffix: suffix, lastImagePathComponent: name.withSuffix) == [name.withSuffix], "\(name.plain) suffix \(suffix ?? "nil")")
            }
        }
    }

    @Test func asanSuffix() {
        for name in imageNames {
            // Other suffixes and separators around the suffix of the image
            for suffix in ["_asan", ":_asan", "_asan:", ":_asan:", ":::_asan:::", "_asan:_tsan", "_tsan:_asan", ":_asan::_tsan:"] {
                #expect(BundleCache.loadedImagePathVariants(dyldImageSuffix: suffix, lastImagePathComponent: name.withSuffix) == [name.plain, name.withSuffix], "\(name.plain) suffix \(suffix)")
            }
        }
    }

    @Test func suffixIsNotTheWholeName() {
        // The C implementation requires something before the suffix
        #expect(BundleCache.loadedImagePathVariants(dyldImageSuffix: "_asan", lastImagePathComponent: "_asan") == ["_asan"])
        #expect(BundleCache.loadedImagePathVariants(dyldImageSuffix: "_asan", lastImagePathComponent: "_asan.dylib") == ["_asan.dylib"])
    }

    @Test func suffixMustBeBeforeTheExtension() {
        // The suffix is in the extension, not the name
        #expect(BundleCache.loadedImagePathVariants(dyldImageSuffix: "dylib", lastImagePathComponent: "libxml2.2.dylib") == ["libxml2.2.dylib"])
        // A suffix in the middle of the name is not removed
        #expect(BundleCache.loadedImagePathVariants(dyldImageSuffix: "_asan", lastImagePathComponent: "lib_asan2.dylib") == ["lib_asan2.dylib"])
    }
}

@Suite("Bundle Sorted UniqueArray")
private struct BundleSortedArrayTests {
    @Test func testSortingAndInsertion() {
        var array = UniqueArray<Int>()
        array.append(3)
        array.append(2)
        array.append(10)
        array.append(1)
        array.heapsort()
        
        // Can't == a noncopyable array yet, so map it
        #expect(array.map { $0 } == [1, 2, 3, 10])
        
        // Insert in the middle
        array.insertSorted(5)
        #expect(array.map { $0 } == [1, 2, 3, 5, 10])
        
        // Insert at the start
        array.insertSorted(0)
        #expect(array.map { $0 } == [0, 1, 2, 3, 5, 10])
        
        // Insert at the end
        array.insertSorted(99)
        #expect(array.map { $0 } == [0, 1, 2, 3, 5, 10, 99])
    }
    
    @Test func testSortedInsertionEmpty() {
        var array = UniqueArray<Int>()
        array.insertSorted(3)
        
        // Can't == a noncopyable array yet, so map it
        #expect(array.map { $0 } == [3])
        
        array.insertSorted(1)
        #expect(array.map { $0 } == [1, 3])
        
        array = UniqueArray()
        array.insertSorted(3)
        array.insertSorted(5)
        #expect(array.map { $0 } == [3, 5])
    }

    @Test func testBinarySearchLeftmost() {
        var array = UniqueArray<Int>()
        array.append(3)
        array.append(2)
        array.append(10)
        array.append(1)
        array.heapsort()
        
        #expect(array.map { $0 } == [1, 2, 3, 10])
        #expect(array.binarySearchLeftmost(for: 3) == 2)
        
        array.insertSorted(3)
        #expect(array.binarySearchLeftmost(for: 3) == 2)

        array.insertSorted(3)
        #expect(array.binarySearchLeftmost(for: 3) == 2)

        array.insertSorted(2)
        #expect(array.binarySearchLeftmost(for: 3) == 3)
        #expect(array.binarySearchLeftmost(for: 2) == 1)
    }

}


@Suite("Bundle Property List Filtering")
private struct BundlePropertyListFilteringTests {
    static let formats: [PropertyListDecoder.PropertyListFormat] = [.xml, .binary]

    static var fixture: [String : Any] { [
        "String": "value",
        "Unicode": "h\u{E9}llo \u{2603} \u{1F600}",
        "Int": 42,
        "Negative": -7,
        "Double": 1.5,
        "Bool": true,
        "Date": Date(timeIntervalSinceReferenceDate: 1000),
        "Data": Data([1, 2, 3]),
        "Array": ["a", "b", "c"],
        "Dict": ["x": 1, "y": 2, "z": ["deep": "d"]] as [String : Any],
        "Prefix1": 1,
        "Prefix2": 2,
        "Other": 3,
    ] }

    private func data(of plist: Any = Self.fixture, format: PropertyListDecoder.PropertyListFormat) throws -> Data {
        try encodeBundleBuilderPropertyList(plist, format: format)
    }

    private func parse(_ keyPaths: [[String]], format: PropertyListDecoder.PropertyListFormat) throws -> [String : Any] {
        try InfoDictionary.parsePropertyListDictionary(try data(format: format), keyPaths: infoPlistKeyPaths(keyPaths))
    }

    @Test func valuesHaveSwiftTypes() throws {
        for format in Self.formats {
            let result = try InfoDictionary.parsePropertyListDictionary(try data(format: format), keyPaths: InfoDictionary.keyPaths(ofTopLevelKeys: ["String", "Unicode", "Int", "Negative", "Double", "Bool", "Date", "Data"]))
            #expect(result["String"] as? String == "value", "\(format)")
            #expect(result["Unicode"] as? String == "h\u{E9}llo \u{2603} \u{1F600}", "\(format)")
            #expect(result["Int"] as? Int == 42, "\(format)")
            #expect(result["Negative"] as? Int == -7, "\(format)")
            #expect(result["Double"] as? Double == 1.5, "\(format)")
            #expect(result["Bool"] as? Bool == true, "\(format)")
            #expect(result["Date"] as? Date == Date(timeIntervalSinceReferenceDate: 1000), "\(format)")
            #expect(result["Data"] as? Data == Data([1, 2, 3]), "\(format)")
            #expect(result.count == 8, "\(format)")
        }
    }

#if FOUNDATION_FRAMEWORK
    @Test func numbersAreNSNumber() throws {
        for format in Self.formats {
            let result = try InfoDictionary.parsePropertyListDictionary(try data(format: format), keyPaths: InfoDictionary.keyPaths(ofTopLevelKeys: ["Int", "Negative", "Double", "Bool"]))
            for key in ["Int", "Negative", "Double", "Bool"] {
                guard let value = result[key] else { Issue.record("\(format) \(key)"); continue }
                #expect(type(of: value) is NSNumber.Type, "\(format) \(key) is \(type(of: value))")
            }
        }
    }
#endif // FOUNDATION_FRAMEWORK

    @Test func readsEverythingWithoutKeyPaths() throws {
        for format in Self.formats {
            let plist = try data(format: format)
            let result = try InfoDictionary.parsePropertyListDictionary(plist)
            #expect(propertyListValuesEqual(result, Self.fixture), "\(format)")
        }
    }

    @Test func onlyRequestedKeys() throws {
        for format in Self.formats {
            #expect(propertyListValuesEqual(try parse([["String"], ["Int"]], format: format), ["String": "value", "Int": 42] as [String : Any]), "\(format)")
            #expect(propertyListValuesEqual(try parse([["Missing"]], format: format), [:] as [String : Any]), "\(format)")
            #expect(propertyListValuesEqual(try parse([], format: format), [:] as [String : Any]), "\(format)")
        }
    }

    @Test func nestedKeyPaths() throws {
        for format in Self.formats {
            #expect(propertyListValuesEqual(try parse([["Dict", "x"]], format: format), ["Dict": ["x": 1]] as [String : Any]), "\(format)")
            #expect(propertyListValuesEqual(try parse([["Dict", "z", "deep"], ["Dict", "y"]], format: format), ["Dict": ["y": 2, "z": ["deep": "d"]]] as [String : Any]), "\(format)")
            // Everything below the last component of a path is included.
            #expect(propertyListValuesEqual(try parse([["Dict", "z"]], format: format), ["Dict": ["z": ["deep": "d"]]] as [String : Any]), "\(format)")
        }
    }

    @Test func arrayIndexes() throws {
        for format in Self.formats {
            #expect(propertyListValuesEqual(try parse([["Array", "1"]], format: format), ["Array": ["b"]] as [String : Any]), "\(format)")
            #expect(propertyListValuesEqual(try parse([["Array", "2"], ["Array", "0"]], format: format), ["Array": ["a", "c"]] as [String : Any]), "\(format)")
            #expect(propertyListValuesEqual(try parse([["Array", "7"]], format: format), ["Array": []] as [String : Any]), "\(format)")
        }
    }

    @Test func wildcards() throws {
        for format in Self.formats {
            #expect(propertyListValuesEqual(try parse([["Dict", "*"]], format: format), ["Dict": ["x": 1, "y": 2, "z": ["deep": "d"]]] as [String : Any]), "\(format)")
            #expect(propertyListValuesEqual(try parse([["Prefix*"]], format: format), ["Prefix1": 1, "Prefix2": 2] as [String : Any]), "\(format)")
            #expect(propertyListValuesEqual(try parse([["Dict", "z*", "deep"]], format: format), ["Dict": ["z": ["deep": "d"]]] as [String : Any]), "\(format)")
        }
    }

    /// A path that goes on past a value that is not a container does not drop that value. The value is read whole, and a container at that depth that has no match in it is read as an empty one.
    @Test func keyPathsPastTheEndOfAContainer() throws {
        for format in Self.formats {
            #expect(propertyListValuesEqual(try parse([["String", "x"]], format: format), ["String": "value"] as [String : Any]), "\(format)")
            #expect(propertyListValuesEqual(try parse([["Array", "0", "x"]], format: format), ["Array": ["a"]] as [String : Any]), "\(format)")

            var expected = Self.fixture
            expected["Dict"] = ["x": 1]
            expected["Array"] = [Any]()
            #expect(propertyListValuesEqual(try parse([["*", "x"]], format: format), expected), "\(format)")
        }
    }

    @Test func topLevelKeys() throws {
        for format in Self.formats {
            let plist = try data(format: format)
            let keys = try InfoDictionary.topLevelKeysOfPropertyList(plist)
            #expect(keys == Set(Self.fixture.keys), "\(format)")

            #expect(try InfoDictionary.topLevelKeysOfPropertyList(try data(of: [String : Any](), format: format)) == [], "\(format)")
            #expect(throws: (any Error).self, "\(format)") { try InfoDictionary.topLevelKeysOfPropertyList(try data(of: ["a"], format: format)) }
        }
    }

    @Test func xmlStringTable() throws {
        let table: [String : String] = ["a": "b", "caf\u{E9}": "\u{2603}", "key:with:colon": "v", "star*": "x", "": "empty key", "tag": "<&>"]
        #expect(try parseXMLPropertyListStringTable(try data(of: table, format: .xml)) == table)
        #expect(try parseXMLPropertyListStringTable(try data(of: [String : String](), format: .xml)) == [:])
    }

    /// The parser reports an XML `<string>$null</string>` as a null. In a property list read for a bundle it is still the string.
    @Test func xmlDollarNullIsAString() throws {
        let plist: [String : Any] = ["a": "$null", "b": ["$null"]]
        let xml = try data(of: plist, format: .xml)
        let result = try InfoDictionary.parsePropertyListDictionary(xml)
        #expect(result["a"] as? String == "$null")
        #expect((result["b"] as? [Any])?.first as? String == "$null")
        #expect(propertyListValuesEqual(try InfoDictionary.parsePropertyListDictionary(xml, keyPaths: infoPlistKeyPaths([["a"]])), ["a": "$null"] as [String : Any]))
        #expect(try parseXMLPropertyListStringTable(try data(of: ["a": "$null"], format: .xml)) == ["a": "$null"])
    }

    @Test func xmlStringTableRejectsOtherValues() throws {
        // Anything that is not a string makes the whole table an error, as it did when the result was cast to `[String : String]`.
        for plist: Any in [["a": 1], ["a": ["b"]], ["a": ["b": "c"]], ["a": true], ["a": Data([1])], ["a"]] {
            #expect(throws: (any Error).self) { try parseXMLPropertyListStringTable(try data(of: plist, format: .xml)) }
        }
        #expect(throws: (any Error).self) { try parseXMLPropertyListStringTable(Data("not a property list".utf8)) }
        // A binary property list is not read by this function.
        #expect(throws: (any Error).self) { try parseXMLPropertyListStringTable(try data(of: ["a": "b"], format: .binary)) }
    }

    @Test func openStepPropertyList() throws {
        let text = "// A comment\n{ Name = value; \"quoted key\" = \"a \\\"b\\\"\\n\"; List = (one, \"two\", <0102>); Nested = { k = v; }; }"
        let result = try #require(try PropertyListDecoder.parseOpenStepPropertyList(from: Data(text.utf8)) as? [String : Any])
        #expect(result["Name"] as? String == "value")
        #expect(result["quoted key"] as? String == "a \"b\"\n")
        let list = try #require(result["List"] as? [Any])
        #expect(list[0] as? String == "one")
        #expect(list[1] as? String == "two")
        #expect(list[2] as? Data == Data([1, 2]))
        #expect((result["Nested"] as? [String : Any])?["k"] as? String == "v")

        // A strings file is a dictionary without the braces.
        let strings = try #require(try PropertyListDecoder.parseOpenStepPropertyList(from: Data("\"a\" = \"b\"; c = d;".utf8)) as? [String : String])
        #expect(strings == ["a": "b", "c": "d"])

        #expect(throws: (any Error).self) { try PropertyListDecoder.parseOpenStepPropertyList(from: try data(format: .binary)) }
        #expect(throws: (any Error).self) { try PropertyListDecoder.parseOpenStepPropertyList(from: try data(format: .xml)) }
        #expect(throws: (any Error).self) { try PropertyListDecoder.parseOpenStepPropertyList(from: Data("{ a = ".utf8)) }
    }

#if FOUNDATION_FRAMEWORK
    @Test func oldStyleStringsFileInABundle() throws {
        try BundleBuilder {
            Resources {
                LProj("en") {
                    PlainTextFile("Localizable.strings", contents: "/* comment */\n\"hello\" = \"world\";\n\"with:colon\" = \"a\\nb\";\n")
                }
            }
        }.test(unique: true) { bundle in
            #expect(bundle.localizedString(forKey: "hello", value: "FAIL", table: nil) == "world")
            #expect(bundle.localizedString(forKey: "with:colon", value: "FAIL", table: nil) == "a\nb")
            #expect(bundle.localizedString(forKey: "missing", value: "default", table: nil) == "default")
        }
    }
#endif // FOUNDATION_FRAMEWORK

    @Test func nonASCIIKeys() throws {
        let plist: [String : Any] = ["caf\u{E9}": 1, "\u{2603}": 2, "plain": 3]
        for format in Self.formats {
            let data = try data(of: plist, format: format)
            #expect(propertyListValuesEqual(try InfoDictionary.parsePropertyListDictionary(data, keyPaths: infoPlistKeyPaths([["caf\u{E9}"], ["\u{2603}"]])), ["caf\u{E9}": 1, "\u{2603}": 2] as [String : Any]))
            #expect(propertyListValuesEqual(try InfoDictionary.parsePropertyListDictionary(data, keyPaths: infoPlistKeyPaths([["caf*"]])), ["caf\u{E9}": 1] as [String : Any]))
        }
    }

    @Test func topLevelMustBeADictionary() throws {
        for format in Self.formats {
            #expect(throws: (any Error).self) {
                try InfoDictionary.parsePropertyListDictionary(try data(of: ["a", "b"], format: format), keyPaths: infoPlistKeyPaths([["0"]]))
            }
        }
    }

    @Test func malformedData() throws {
        #expect(throws: (any Error).self) { try InfoDictionary.parsePropertyListDictionary(Data(), keyPaths: infoPlistKeyPaths([["a"]])) }
        #expect(throws: (any Error).self) { try InfoDictionary.parsePropertyListDictionary(Data("not a property list".utf8), keyPaths: infoPlistKeyPaths([["a"]])) }
        // A truncated binary property list
        let binary = try data(format: .binary)
        #expect(throws: (any Error).self) { try InfoDictionary.parsePropertyListDictionary(binary.prefix(binary.count - 10), keyPaths: infoPlistKeyPaths([["String"]])) }
    }

    @Test func colonSeparatedKeyPaths() {
        let split = InfoDictionary.keyPaths(from: ["a", "b:c:d", "e:0"])
        #expect(split == infoPlistKeyPaths([["a"], ["b", "c", "d"], ["e", "0"]]))
    }

    @Test func arrayIndexParsing() {
        #expect(PropertyListKeyPathFilter.arrayIndexValue(of: "0") == 0)
        #expect(PropertyListKeyPathFilter.arrayIndexValue(of: "12") == 12)
        // Leading white space, a sign and junk after the digits are accepted
        #expect(PropertyListKeyPathFilter.arrayIndexValue(of: "3xyz") == 3)
        #expect(PropertyListKeyPathFilter.arrayIndexValue(of: " 7") == 7)
        #expect(PropertyListKeyPathFilter.arrayIndexValue(of: "+4") == 4)
        #expect(PropertyListKeyPathFilter.arrayIndexValue(of: "-1") == nil)
        #expect(PropertyListKeyPathFilter.arrayIndexValue(of: "abc") == nil)
        #expect(PropertyListKeyPathFilter.arrayIndexValue(of: "") == nil)
        #expect(PropertyListKeyPathFilter.arrayIndexValue(of: "00") == nil)
        #expect(PropertyListKeyPathFilter.arrayIndexValue(of: "99999999999") == nil)
    }
}

// These tests build their fixtures with PropertyListSerialization, which is only in Foundation.framework.
#if FOUNDATION_FRAMEWORK

@Suite("Bundle StringsDict Parsing")
private struct BundleStringsDictParsingTests {
    static let formats: [PropertyListSerialization.PropertyListFormat] = [.xml, .binary]

    static var fixture: [String : Any] { [
        "Plain": "plain value",
        "Unicode": "h\u{E9}llo \u{2603} \u{1F600}",
        "Plural": [
            "NSStringLocalizedFormatKey": "%#@count@",
            "count": [
                "NSStringFormatSpecTypeKey": "NSStringPluralRuleType",
                "NSStringFormatValueTypeKey": "d",
                "one": "%d item",
                "other": "%d items",
            ],
        ] as [String : Any],
        "Width": [
            "NSStringVariableWidthRuleType": [
                "20": "short",
                "100": "a much longer value",
            ],
        ] as [String : Any],
        "Star*": "star value",
        "StarOther": "other value",
        "*": "everything",
    ] }

    private func data(of plist: Any = Self.fixture, format: PropertyListSerialization.PropertyListFormat) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: plist, format: format, options: 0)
    }

    private func plainString(_ stringsDict: StringsDict, _ key: String) -> String? {
        stringsDict.strings[key]
    }

    @Test func readsStringsAndRules() throws {
        for format in Self.formats {
            let stringsDict = try StringsDict(propertyList: try data(format: format), keys: nil)
            #expect(stringsDict.allKeys == ["Plain", "Unicode", "Plural", "Width", "Star*", "StarOther", "*"], "\(format)")
            #expect(plainString(stringsDict, "Plain") == "plain value", "\(format)")
            #expect(plainString(stringsDict, "Unicode") == "h\u{E9}llo \u{2603} \u{1F600}", "\(format)")
            guard case .rules(let plural) = stringsDict.rules["Plural"] else {
                Issue.record("Plural is not a rule: \(format)")
                continue
            }
            #expect(plural.localizedFormatRule != nil, "\(format)")
            #expect(plural.variableWidthRule == nil, "\(format)")
            guard case .rules(let width) = stringsDict.rules["Width"] else {
                Issue.record("Width is not a rule: \(format)")
                continue
            }
            #expect(width.variableWidthRule?.rules?.count == 2, "\(format)")
            #expect(width.localizedFormatRule == nil, "\(format)")
        }
    }

    @Test func onlyRequestedKeys() throws {
        for format in Self.formats {
            let plist = try data(format: format)
            let some = try StringsDict(propertyList: plist, keys: ["Plain", "Plural"])
            #expect(some.allKeys == ["Plain", "Plural"], "\(format)")
            #expect(try StringsDict(propertyList: plist, keys: ["Missing"]).allKeys.isEmpty, "\(format)")
            #expect(try StringsDict(propertyList: plist, keys: []).allKeys.isEmpty, "\(format)")
        }
    }

    /// A key in a stringsdict is never a pattern, unlike a key path of an Info.plist.
    @Test func keysAreMatchedExactly() throws {
        for format in Self.formats {
            let plist = try data(format: format)
            #expect((try StringsDict(propertyList: plist, keys: ["Star*"])).allKeys == ["Star*"], "\(format)")
            #expect((try StringsDict(propertyList: plist, keys: ["*"])).allKeys == ["*"], "\(format)")
            #expect((try StringsDict(propertyList: plist, keys: ["Star"])).allKeys == [], "\(format)")
        }
    }

    @Test func valuesOfUnrequestedKeysAreNotRead() throws {
        for format in Self.formats {
            let plist = try data(of: ["Plain": "plain value", "Date": Date(timeIntervalSinceReferenceDate: 0), "Bool": true, "Real": 1.5, "Data": Data([1])] as [String : Any], format: format)
            #expect(plainString(try StringsDict(propertyList: plist, keys: ["Plain"]), "Plain") == "plain value", "\(format)")
            for key in ["Date", "Bool", "Real", "Data"] {
                #expect(throws: (any Error).self, "\(format) \(key)") { try StringsDict(propertyList: plist, keys: [key]) }
            }
            #expect(throws: (any Error).self, "\(format)") { try StringsDict(propertyList: plist, keys: nil) }
        }
    }

    @Test func topLevelValueThatIsNotAStringOrDictionaryIsAnError() throws {
        for format in Self.formats {
            #expect(throws: (any Error).self, "\(format)") { try StringsDict(propertyList: try data(of: ["Number": 5], format: format), keys: nil) }
            #expect(throws: (any Error).self, "\(format)") { try StringsDict(propertyList: try data(of: ["Array": ["a"]], format: format), keys: nil) }
        }
    }

    @Test func topLevelValueMustBeADictionary() throws {
        for format in Self.formats {
            #expect(throws: (any Error).self, "\(format)") { try StringsDict(propertyList: try data(of: ["a", "b"], format: format), keys: nil) }
            #expect(throws: (any Error).self, "\(format)") { try StringsDict(propertyList: try data(of: "a string", format: format), keys: nil) }
        }
    }

    @Test func dollarNullIsAString() throws {
        for format in Self.formats {
            let stringsDict = try StringsDict(propertyList: try data(of: ["Key": "$null"], format: format), keys: nil)
            #expect(plainString(stringsDict, "Key") == "$null", "\(format)")
        }
    }

    @Test func oldStyleTextFormat() throws {
        let text = """
        {
            Plain = "plain value";
            Plural = {
                NSStringLocalizedFormatKey = "%#@count@";
                count = {
                    NSStringFormatSpecTypeKey = NSStringPluralRuleType;
                    NSStringFormatValueTypeKey = d;
                    one = "%d item";
                    other = "%d items";
                };
            };
        }
        """
        let all = try StringsDict(propertyList: Data(text.utf8), keys: nil)
        #expect(all.allKeys == ["Plain", "Plural"])
        #expect(plainString(all, "Plain") == "plain value")
        guard case .rules(let plural) = all.rules["Plural"] else {
            Issue.record("Plural is not a rule")
            return
        }
        #expect(plural.localizedFormatRule != nil)
        #expect((try StringsDict(propertyList: Data(text.utf8), keys: ["Plain"])).allKeys == ["Plain"])
    }

    /// A stringsdict that was saved as UTF-16 starts with a byte order mark, and the XML parser reads UTF-8.
    @Test func utf16Encoding() throws {
        for bigEndian in [false, true] {
            let xml = "<?xml version=\"1.0\" encoding=\"UTF-16\"?><plist version=\"1.0\"><dict><key>Plain</key><string>h\u{E9}llo</string><key>Other</key><string>other</string></dict></plist>"
            // The byte order mark is the first character, written in the byte order of the file
            guard let plist = (("\u{FEFF}" + xml).data(using: bigEndian ? .utf16BigEndian : .utf16LittleEndian)) else { Issue.record("\(bigEndian)"); continue }
            #expect(plist.prefix(2) == (bigEndian ? Data([0xFE, 0xFF]) : Data([0xFF, 0xFE])), "\(bigEndian)")
            #expect(plainString(try StringsDict(propertyList: plist, keys: nil), "Plain") == "h\u{E9}llo", "\(bigEndian)")
            let some = try StringsDict(propertyList: plist, keys: ["Plain"])
            #expect(some.allKeys == ["Plain"], "\(bigEndian)")
        }
    }

    /// The sink keeps the strings of the top-level dictionary apart as it reads them, so a key that is in the file more than once has to be sorted out afterward. An XML property list keeps the last value for a key, as CoreFoundation does.
    @Test func duplicateKeysInXML() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0"><dict>
            <key>Twice</key><string>first</string>
            <key>Twice</key><string>last</string>
            <key>Once</key><string>once</string>
            <key>StringThenRules</key><string>a string</string>
            <key>StringThenRules</key><dict><key>NSStringLocalizedFormatKey</key><string>%#@x@</string></dict>
            <key>RulesThenString</key><dict><key>NSStringLocalizedFormatKey</key><string>%#@x@</string></dict>
            <key>RulesThenString</key><string>a string</string>
        </dict></plist>
        """
        let stringsDict = try StringsDict(propertyList: Data(xml.utf8), keys: nil)
        #expect(stringsDict.strings == ["Twice": "last", "Once": "once", "RulesThenString": "a string"])
        #expect(Set(stringsDict.rules.keys) == ["StringThenRules"])
        #expect(stringsDict.allKeys == ["Twice", "Once", "StringThenRules", "RulesThenString"])
    }

    @Test func malformedData() throws {
        #expect(throws: (any Error).self) { try StringsDict(propertyList: Data(), keys: nil) }
        #expect(throws: (any Error).self) { try StringsDict(propertyList: Data("<plist><dict><key>a</key></dict></plist>".utf8), keys: nil) }
        let binary = try data(format: .binary)
        #expect(throws: (any Error).self) { try StringsDict(propertyList: binary.prefix(binary.count - 10), keys: nil) }
    }
}

private extension StringsDict {
    /// Every key that the table has a value for, whether a string or a rule.
    var allKeys: Set<String> {
        Set(strings.keys).union(rules.keys)
    }
}
#endif // FOUNDATION_FRAMEWORK

private func infoPlistKeyPaths(_ components: [[String]]) -> Set<InfoPlistKeyPath> {
    Set(components.map { InfoPlistKeyPath(colonSeparatedString: $0.joined(separator: ":")) })
}

/// Whether two property list values are equal. The values are the ones a property list holds: strings, numbers, booleans, dates, data, arrays and dictionaries.
private func propertyListValuesEqual(_ a: Any?, _ b: Any?) -> Bool {
    switch (a, b) {
    case (nil, nil): return true
    case let (a as Bool, b as Bool): return a == b
    case let (a as Int, b as Int): return a == b
    case let (a as Double, b as Double): return a == b
    case let (a as String, b as String): return a == b
    case let (a as Date, b as Date): return a == b
    case let (a as Data, b as Data): return a == b
    case let (a as [Any], b as [Any]):
        return a.count == b.count && zip(a, b).allSatisfy { propertyListValuesEqual($0, $1) }
    case let (a as [String : Any], b as [String : Any]):
        return a.count == b.count && a.allSatisfy { propertyListValuesEqual($0.value, b[$0.key]) }
    default: return false
    }
}

@Suite("Bundle Platform Layout")
private struct BundlePlatformLayoutTests {
    @Test func executableFileNames() {
        #expect(BundlePlatformLayout.apple.executableFileNames(for: "foo") == ["foo"])
        for layout in [BundlePlatformLayout.linux, .android, .otherUnix] {
            #expect(layout.executableFileNames(for: "foo") == ["foo", "libfoo.so"])
        }

        #expect(BundlePlatformLayout.windows.executableFileNames(for: "foo") == ["foo", "foo.dll", "foo.exe"])

        // A name that has an extension already does not get it again
        #expect(BundlePlatformLayout.windows.executableFileNames(for: "Foo.DLL") == ["Foo.DLL", "Foo.DLL.exe"])
        #expect(BundlePlatformLayout.windows.executableFileNames(for: "foo.exe") == ["foo.exe", "foo.exe.dll"])
    }

    @Test func capabilities() {
        #expect(BundlePlatformLayout.linux.supportsFHSBundles)
        #expect(BundlePlatformLayout.otherUnix.supportsFHSBundles)
        #expect(!BundlePlatformLayout.android.supportsFHSBundles)
        #expect(!BundlePlatformLayout.windows.supportsFHSBundles)
        #expect(!BundlePlatformLayout.apple.supportsFHSBundles)

        #expect(!BundlePlatformLayout.apple.supportsFreestandingBundles)
        #expect(BundlePlatformLayout.windows.supportsFreestandingBundles)
        #expect(BundlePlatformLayout.linux.supportsFreestandingBundles)
    }

    @Test func fhsBundles() {
        let linux = BundlePlatformLayout.linux
        #expect(linux.isFHSInstalledBundle(atPath: "/usr/share/Foo.resources"))
        #expect(linux.isFHSInstalledBundle(atPath: "/share/Foo.resources"))
        #expect(!linux.isFHSInstalledBundle(atPath: "/usr/share/Foo.bundle"))
        #expect(!linux.isFHSInstalledBundle(atPath: "/usr/Foo.resources"))
        #expect(!linux.isFHSInstalledBundle(atPath: "/usr/share/other/Foo.resources"))
        #expect(!BundlePlatformLayout.windows.isFHSInstalledBundle(atPath: "/usr/share/Foo.resources"))
        #expect(!BundlePlatformLayout.android.isFHSInstalledBundle(atPath: "/usr/share/Foo.resources"))

        let archDirectory = MemoryLayout<Int>.size == 8 ? "lib64" : "lib32"
        #expect(linux.fhsExecutableDirectories(forBundleAtPath: "/usr/share/Foo.resources") == ["/usr/bin", "/usr/sbin", "/usr/" + archDirectory, "/usr/lib"])
        #expect(BundlePlatformLayout.otherUnix.fhsExecutableDirectories(forBundleAtPath: "/usr/share/Foo.resources") == ["/usr/bin", "/usr/sbin", "/usr/lib"])

        #expect(linux.fhsExecutablesDirectory(forBundleAtPath: "/usr/share/Foo.resources") == "/usr/libexec/Foo.executables")
    }

    @Test func windowsSiblingResourcesBundle() {
        let windows = BundlePlatformLayout.windows
        let existing: Set<String> = ["C:/App/foo.resources", "C:/App/bar.resources"]

        #expect(windows.siblingResourcesBundlePath(forExecutablePath: "C:/App/foo.exe", exists: existing.contains) == "C:/App/foo.resources")
        #expect(windows.siblingResourcesBundlePath(forExecutablePath: "C:/App/foo.DLL", exists: existing.contains) == "C:/App/foo.resources")
        // There is no special handling of a debug suffix
        #expect(windows.siblingResourcesBundlePath(forExecutablePath: "C:/App/foo_debug.exe", exists: existing.contains) == nil)
        // The directory has to exist
        #expect(windows.siblingResourcesBundlePath(forExecutablePath: "C:/App/baz.exe", exists: existing.contains) == nil)
        // Only executables have a sibling
        #expect(windows.siblingResourcesBundlePath(forExecutablePath: "C:/App/foo", exists: existing.contains) == nil)
        #expect(windows.siblingResourcesBundlePath(forExecutablePath: "C:/App/foo.txt", exists: existing.contains) == nil)
        // Other platforms do not look
        #expect(BundlePlatformLayout.linux.siblingResourcesBundlePath(forExecutablePath: "C:/App/foo.exe", exists: existing.contains) == nil)
    }

    @Test func windowsFrameworkCandidates() {
        #expect(BundlePlatformLayout.windows.frameworkCandidatePaths(forExecutablePath: "C:/App/Executables/foo.exe") == ["C:/App/Frameworks/foo.framework", "C:/App/PrivateFrameworks/foo.framework"])
        #expect(BundlePlatformLayout.linux.frameworkCandidatePaths(forExecutablePath: "/App/Executables/foo") == [])
    }

    @Test func userLanguagesFromEnvironment() {
        func languages(_ environment: [String : String]) -> [String] {
            BundleCache.LanguagesState.languages(environment: { environment[$0] })
        }

        #expect(languages([:]) == [])
        #expect(languages(["LANG": "en_US.UTF-8"]) == ["en-US"])
        #expect(languages(["LANG": "de_DE@euro"]) == ["de-DE"])
        #expect(languages(["LANG": "C"]) == [])
        #expect(languages(["LANG": "POSIX"]) == [])
        // LANGUAGE is a list, and comes first
        #expect(languages(["LANGUAGE": "fr_CA:fr:en", "LANG": "en_US.UTF-8"]) == ["fr-CA", "fr", "en", "en-US"])
        // The first variable that is set wins, even if it names no language
        #expect(languages(["LC_ALL": "C", "LANG": "en_US.UTF-8"]) == [])
        #expect(languages(["LC_MESSAGES": "ja_JP.UTF-8", "LANG": "en_US.UTF-8"]) == ["ja-JP"])
        // No duplicates
        #expect(languages(["LANGUAGE": "en:en", "LANG": "en"]) == ["en"])
    }
}

@Suite("Bundle Executable Architectures")
private struct BundleExecutableArchitectureTests {
    /// The start of an ELF file with `machine` in e_machine.
    private func elf(machine: UInt16, bigEndian: Bool = false) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 64)
        bytes[0...3] = [0x7F, 0x45, 0x4C, 0x46]
        bytes[4] = 2 // ELFCLASS64
        bytes[5] = bigEndian ? 2 : 1
        let (low, high) = (UInt8(machine & 0xFF), UInt8(machine >> 8))
        (bytes[18], bytes[19]) = bigEndian ? (high, low) : (low, high)
        return bytes
    }

    /// The start of a PE file with `machine` in the COFF header, which follows the signature at 0x80.
    private func pe(machine: UInt16, signature: [UInt8] = [0x50, 0x45, 0, 0]) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 256)
        bytes[0...1] = [0x4D, 0x5A]
        bytes[0x3C] = 0x80
        bytes[0x80...0x83] = signature[...]
        (bytes[0x84], bytes[0x85]) = (UInt8(machine & 0xFF), UInt8(machine >> 8))
        return bytes
    }

    private func isLoadable(_ header: [UInt8]) -> Bool {
        BundleInner.isLoadableBinaryHeader(header.span)
    }

    private func architectures(_ header: [UInt8]) -> [Int32]? {
        BundleInner.executableArchitectures(fromHeader: header.span)
    }

    @Test func elfMachines() {
        #expect(architectures(elf(machine: 62)) == [0x01000007])
        #expect(architectures(elf(machine: 183)) == [0x0100000c])
        #expect(architectures(elf(machine: 3)) == [0x00000007])
        #expect(architectures(elf(machine: 40)) == [0x0000000c])
        #expect(architectures(elf(machine: 21, bigEndian: true)) == [0x01000012])
        #expect(architectures(elf(machine: 20, bigEndian: true)) == [0x00000012])
        // RISC-V has no NSBundleExecutableArchitecture value
        #expect(architectures(elf(machine: 243)) == nil)
    }

    @Test func peMachines() {
        #expect(architectures(pe(machine: 0x8664)) == [0x01000007])
        #expect(architectures(pe(machine: 0xAA64)) == [0x0100000c])
        #expect(architectures(pe(machine: 0x014C)) == [0x00000007])
        #expect(architectures(pe(machine: 0x01C4)) == [0x0000000c])
        #expect(architectures(pe(machine: 0x8664, signature: [0x50, 0x46, 0, 0])) == nil)
    }

    @Test func loadableHeaders() {
        #expect(isLoadable(elf(machine: 62)))
        #expect(isLoadable(pe(machine: 0x8664)))
        #expect(!isLoadable([UInt8]()))
        #expect(!isLoadable(Array("#!/bin/sh".utf8)))
        #expect(!isLoadable([0x7F, 0x45, 0x4C]))
    }

    @Test func malformedHeaders() {
        #expect(architectures([UInt8]()) == nil)
        // Cut off before e_machine
        #expect(architectures(Array(elf(machine: 62).prefix(18))) == nil)
        // The PE signature offset points past the end
        var farOffset = pe(machine: 0x8664)
        farOffset[0x3C...0x3F] = [0xFF, 0xFF, 0xFF, 0xFF]
        #expect(architectures(farOffset) == nil)
        // A WebAssembly module
        #expect(architectures([0x00, 0x61, 0x73, 0x6D, 0x01, 0x00, 0x00, 0x00]) == nil)
        // A Mach-O header is not read by this function
        #expect(architectures([0xCF, 0xFA, 0xED, 0xFE, 0x0C, 0x00, 0x00, 0x01]) == nil)
    }
}
