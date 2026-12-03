// Copyright (c) 2020 Apple Inc. and the Swift project authors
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

struct SplitTestInput : Hashable {
    var name: String
    var product: String?
    var platform: String
    var fallbackProduct: String?
    
    // Standard macOS path
    static func macOS(name: String) -> Self {
        .init(name: name, product: nil, platform: "-macos", fallbackProduct: nil)
    }
    
    // Standard iOS, watchOS, tvOS etc. path
    static func iPhoneiOS(name: String) -> Self {
        .init(name: name, product: "~iphone", platform: "-iphoneos", fallbackProduct: nil)
    }

    // Compatibility path for iPad apps on macOS
    static func iPadOnMacOS(name: String) -> Self {
        // CLASSIC_SUFFIX == iPad
        .init(name: name, product: "~ipad", platform: "-macos", fallbackProduct: "~ipad")
    }
                
    // Compatibility path for iPad apps on visionOS
    static func iPadOnVisionOS(name: String) -> Self {
        .init(name: name, product: "~applevision", platform: "-visionos", fallbackProduct: "~ipad")
    }
}

extension BundleQueryTable.SplitFileName {
    init(_ testInput: SplitTestInput) {
        let productAndPlatform = ProductAndPlatform(platform: testInput.platform, productName: testInput.product, fallbackProductName: testInput.fallbackProduct)
        self.init(name: testInput.name.utf8Span.span, productAndPlatform: productAndPlatform)
    }
}

@Suite("Bundle SplitFileName")
struct BundleSplitFileNameTests {
    @Test func test_splitFileName() {
        
        var testData : [SplitTestInput : [String : String]] = [
            .macOS(name: "foo.bar") :
                [
                    "noProductOrPlatform" : "foo.bar",
                    "endType" : "bar"
                ],
            .iPhoneiOS(name: "foo-iphoneos~iphone.bar") :
                [
                    "noProductOrPlatform" : "foo.bar",
                    "endType" : "bar",
                    "platform" : "-iphoneos",
                    "product" : "~iphone"
                ],
            .macOS(name: "thingwith.two.ext") :
                [
                    "noProductOrPlatform" : "thingwith.two.ext",
                    "endType" : "ext",
                    "startType" : "two.ext"
                ],
            .iPhoneiOS(name: "ends-with.tilde~") :
                [
                    "noProductOrPlatform" : "ends-with.tilde~",
                    "endType" : "tilde~"
                ],
            .iPhoneiOS(name: ".startsWithDot") :
                [
                    "noProductOrPlatform" : ".startsWithDot",
                    "endType" : "startsWithDot" // odd, but legacy behavior
                ],
            .macOS(name: "") : [
                    "noProductOrPlatform" : ""
                ],
            .macOS(name: ".") : [
                    "noProductOrPlatform" : "."
                ],
            .macOS(name: "~") : [
                    "noProductOrPlatform" : "~"
                ],
            .iPhoneiOS(name: ""): [
                    "noProductOrPlatform" : ""
                ],
            .iPhoneiOS(name: ".") :
                [
                    "noProductOrPlatform" : "."
                ],
            .iPhoneiOS(name: "~") :
                [
                    "noProductOrPlatform" : "~"
                ],
            .iPadOnMacOS(name: "test~ipad") :
                [
                    "noProductOrPlatform" : "test",
                    "product" : "~ipad"
                ],
            // The platform and the product end at the next dot, and the type can have more dots after it
            .macOS(name: "z.png-macos.txt.jjeg") :
                [
                    "noProductOrPlatform" : "z.png.txt.jjeg",
                    "endType" : "jjeg",
                    "startType" : "png-macos.txt.jjeg",
                    "platform" : "-macos"
                ],
            .macOS(name: "archive-macos.tar.gz") :
                [
                    "noProductOrPlatform" : "archive.tar.gz",
                    "endType" : "gz",
                    "startType" : "tar.gz",
                    "platform" : "-macos"
                ],
            .iPhoneiOS(name: "foo-iphoneos~iphone.bar.baz") :
                [
                    "noProductOrPlatform" : "foo.bar.baz",
                    "endType" : "baz",
                    "startType" : "bar.baz",
                    "platform" : "-iphoneos",
                    "product" : "~iphone"
                ],
            .iPhoneiOS(name: "foo~iphone.tar.gz") :
                [
                    "noProductOrPlatform" : "foo.tar.gz",
                    "endType" : "gz",
                    "startType" : "tar.gz",
                    "product" : "~iphone"
                ],
            // The platform and the product can be at the end of the name, after the last dot
            .macOS(name: "foo.bar-macos") :
                [
                    "noProductOrPlatform" : "foo.bar",
                    "endType" : "bar-macos",
                    "platform" : "-macos"
                ],
            .iPhoneiOS(name: "foo.bar~iphone") :
                [
                    "noProductOrPlatform" : "foo.bar",
                    "endType" : "bar~iphone",
                    "product" : "~iphone"
                ],
            .iPhoneiOS(name: "foo.bar-iphoneos~iphone") :
                [
                    "noProductOrPlatform" : "foo.bar",
                    "endType" : "bar-iphoneos~iphone",
                    "platform" : "-iphoneos",
                    "product" : "~iphone"
                ],
            // A dash or a tilde at the start of the name is not a platform or a product
            .macOS(name: "-macos.txt") :
                [
                    "noProductOrPlatform" : "-macos.txt",
                    "endType" : "txt"
                ],
            .iPhoneiOS(name: "~iphone.txt") :
                [
                    "noProductOrPlatform" : "~iphone.txt",
                    "endType" : "txt"
                ],
            .macOS(name: "-macos") :
                [
                    "noProductOrPlatform" : "-macos"
                ],
            // The search for the platform stops at the last dash, so a platform in front of it is not found
            .macOS(name: "foo-macos-x.txt") :
                [
                    "noProductOrPlatform" : "foo-macos-x.txt",
                    "endType" : "txt"
                ],
            // Not the platform of this test, so it is part of the name
            .macOS(name: "z.png-linux.txt.jjeg") :
                [
                    "noProductOrPlatform" : "z.png-linux.txt.jjeg",
                    "endType" : "jjeg",
                    "startType" : "png-linux.txt.jjeg"
                ],
            // The platform has to be all of the name between the dash and the next dot
            .macOS(name: "z.png-macosx.txt.jjeg") :
                [
                    "noProductOrPlatform" : "z.png-macosx.txt.jjeg",
                    "endType" : "jjeg",
                    "startType" : "png-macosx.txt.jjeg"
                ]
        ]
        
        // Fallbacks are only compiled in on some platforms
#if os(macOS)
        testData[.iPadOnMacOS(name: "iPadOnMacOS~ipad.bar")] = [
            "noProductOrPlatform" : "iPadOnMacOS.bar",
            "endType" : "bar",
            "product" : "~ipad"
        ]
#endif
        
#if os(visionOS)
        testData[.iPadOnVisionOS(name: "iPadOnVisionOS~ipad.bar")] = [
            "noProductOrPlatform" : "iPadOnVisionOS.bar",
            "endType" : "bar",
            "product" : "~ipad"
        ]
#endif
        
        for (oneTest, expected) in testData {
            let result = BundleQueryTable.SplitFileName(oneTest)
            
            if let expectedNoProductOrPlatform = expected["noProductOrPlatform"] {
                result.withNoProductOrPlatform(in: oneTest.name.utf8Span.span) { noProductOrPlatform in
                    let result = noProductOrPlatform.contentsEqual(to: expectedNoProductOrPlatform.utf8Span.span)
                    #expect(result)
                }
            } else {
                result.withNoProductOrPlatform(in: oneTest.name.utf8Span.span) { noProductOrPlatform in
                    let result = noProductOrPlatform.isEmpty
                    #expect(result)
                }
            }
            
            if let expectedEndType = expected["endType"] {
                #expect(result.endType != nil, "test case \(oneTest.name)")
                if let end = result.endType {
                    let end = try! String(copying: UTF8Span(validating: oneTest.name.utf8Span.span.extracting(end)))
                    #expect(expectedEndType == end, "test case \(oneTest.name)")
                }
            } else {
                #expect(result.endType == nil, "test case \(oneTest.name)")
            }
            
            if let expectedStartType = expected["startType"] {
                #expect(result.startType != nil, "test case \(oneTest.name)")
                if let start = result.startType {
                    let start = try! String(copying: UTF8Span(validating: oneTest.name.utf8Span.span.extracting(start)))
                    #expect(expectedStartType == start, "test case \(oneTest.name)")
                }
            } else {
                #expect(result.startType == nil, "test case \(oneTest.name)")
            }
            
            if let expectedPlatform = expected["platform"] {
                #expect(result.platformRange != nil, "test case \(oneTest.name)")
                if let platform = result.platformRange {
                    let platform = try! String(copying: UTF8Span(validating: oneTest.name.utf8Span.span.extracting(platform)))
                    #expect(expectedPlatform == platform, "test case \(oneTest.name)")
                }
            } else {
                #expect(result.platformRange == nil, "test case \(oneTest.name)")
            }
            
            if let expectedProduct = expected["product"] {
                #expect(result.productRange != nil)
                if let product = result.productRange {
                    let product = try! String(copying: UTF8Span(validating: oneTest.name.utf8Span.span.extracting(product)))
                    #expect(expectedProduct == product, "test case \(oneTest.name)")
                }
            } else {
                #expect(result.productRange == nil, "test case \(oneTest.name)")
            }
        }
    }
    
    @Test func test_splitFileName_iPadOnMacOS() {
        var split: BundleQueryTable.SplitFileName
        
        // Pretend we are on macOS regardless of platform the test is running on. But for iPad apps on Mac, the product name is ~ipad.
        let splitIt: (String, Bool) -> BundleQueryTable.SplitFileName = { (name, isiPadOnMacOS) in
            let productForMac = "~"
            let productForiPad = "~ipad"
            let platform = "-macos"
            let fallbackForMac: String? = nil
            let fallbackForiPad = "~ipad"
            
            if isiPadOnMacOS {
                let productAndPlatform = ProductAndPlatform(platform: platform, productName: productForiPad, fallbackProductName: fallbackForiPad)
                return BundleQueryTable.SplitFileName(name: name.utf8Span.span, productAndPlatform: productAndPlatform)
            } else {
                let productAndPlatform = ProductAndPlatform(platform: platform, productName: productForMac, fallbackProductName: fallbackForMac)
                return BundleQueryTable.SplitFileName(name: name.utf8Span.span, productAndPlatform: productAndPlatform)
            }
        }
        
        // "-macos" is supported for both iPad on Mac and native mac apps.
        split = splitIt("foo-macos.bar", true)
        #expect(!split.hasProduct)
        #expect(split.hasPlatform)
        split.withNoProductOrPlatform(in: "foo-macos.bar".utf8Span.span) { noProductOrPlatform in
            let result = noProductOrPlatform.contentsEqual(to: "foo.bar".utf8Span.span)
            #expect(result)
        }

        split = splitIt("foo-macos.bar", false)
        #expect(!split.hasProduct)
        #expect(split.hasPlatform)
        split.withNoProductOrPlatform(in: "foo-macos.bar".utf8Span.span) { noProductOrPlatform in
            let result = noProductOrPlatform.contentsEqual(to: "foo.bar".utf8Span.span)
            #expect(result)
        }
        
        // "-macos~ipad" and "~ipad" are both valid device names for iPad on Mac...
        split = splitIt("foo-macos~ipad.bar", true)
        #expect(split.hasProduct)
        #expect(split.hasPlatform)
        split.withNoProductOrPlatform(in: "foo-macos~ipad.bar".utf8Span.span) { noProductOrPlatform in
            let result = noProductOrPlatform.contentsEqual(to: "foo.bar".utf8Span.span)
            #expect(result)
        }

        split = splitIt("foo~ipad.bar", true)
        #expect(split.hasProduct)
        #expect(!split.hasPlatform)
        split.withNoProductOrPlatform(in: "foo~ipad.bar".utf8Span.span) { noProductOrPlatform in
            let result = noProductOrPlatform.contentsEqual(to: "foo.bar".utf8Span.span)
            #expect(result)
        }

        // ... but not for native mac app.
        split = splitIt("foo-macos~ipad.bar", false)
        // since a native Mac app is not an iPad, the whole string is used
        #expect(!split.hasProduct)
        #expect(!split.hasPlatform)
        split.withNoProductOrPlatform(in: "foo-macos~ipad.bar".utf8Span.span) { noProductOrPlatform in
            let result = noProductOrPlatform.contentsEqual(to: "foo-macos~ipad.bar".utf8Span.span)
            #expect(result)
        }

        split = splitIt("foo~ipad.bar", false)
        // since a native Mac app is not an iPad, the whole string is used
        #expect(!split.hasProduct)
        #expect(!split.hasPlatform)
        split.withNoProductOrPlatform(in: "foo~ipad.bar".utf8Span.span) { noProductOrPlatform in
            let result = noProductOrPlatform.contentsEqual(to: "foo~ipad.bar".utf8Span.span)
            #expect(result)
        }

        // "~" is not a valid device name even if we are using it to represent a mac device.
        // It should not be matched on any platform.
        for t in ["foo-macos~.bar", "foo~.bar", "foo-macos~iphone.bar"] {
            split = splitIt(t, true)
            // since a native Mac app is not an iPad, the whole string is used
            #expect(!split.hasProduct)
            #expect(!split.hasPlatform)
            split.withNoProductOrPlatform(in: t.utf8Span.span) { noProductOrPlatform in
                let result = noProductOrPlatform.contentsEqual(to: t.utf8Span.span)
                #expect(result)
            }
        }
        
        // We should not think the "~" in backup files is a device name.
        split = splitIt("foo-macos.bar~", true)
        #expect(!split.hasProduct)
        #expect(split.hasPlatform)
        split.withNoProductOrPlatform(in: "foo-macos.bar~".utf8Span.span) { noProductOrPlatform in
            let result = noProductOrPlatform.contentsEqual(to: "foo.bar~".utf8Span.span)
            #expect(result)
        }

        split = splitIt("foo-macos.bar~", false)
        #expect(!split.hasProduct)
        #expect(split.hasPlatform)
        split.withNoProductOrPlatform(in: "foo-macos.bar~".utf8Span.span) { noProductOrPlatform in
            let result = noProductOrPlatform.contentsEqual(to: "foo.bar~".utf8Span.span)
            #expect(result)
        }

        // unless specifically an iphone-only app for macOS, iphone resources should be nil
        split = splitIt("foo~iphone.bar", false)
        #expect(!split.hasProduct)
        #expect(!split.hasPlatform)
        split.withNoProductOrPlatform(in: "foo~iphone.bar".utf8Span.span) { noProductOrPlatform in
            let result = noProductOrPlatform.contentsEqual(to: "foo~iphone.bar".utf8Span.span)
            #expect(result)
        }

        split = splitIt("foo~iphone.bar", true)
        #expect(!split.hasProduct)
        #expect(!split.hasPlatform)
        split.withNoProductOrPlatform(in: "foo~iphone.bar".utf8Span.span) { noProductOrPlatform in
            let result = noProductOrPlatform.contentsEqual(to: "foo~iphone.bar".utf8Span.span)
            #expect(result)
        }
    }
    
    @Test func test_productAndPlatformKey() {
        var result: PlatformAndProductKey?
        result = PlatformAndProductKey(fullKey: "hello", forceCompatibleApp: false)
        #expect(result == nil)
        
        // iphone is a valid product on all versions of iOS
        result = PlatformAndProductKey(fullKey: "hello~iphone", forceCompatibleApp: false)
#if os(iOS)
        #expect(result != nil)
        if let result {
            #expect(result.fullKey[result.baseKeyRange] == "hello")
        }
#else
        #expect(result == nil)
#endif
        
        result = PlatformAndProductKey(fullKey: "", forceCompatibleApp: false)
        #expect(result == nil)
    }
}
