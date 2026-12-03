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

#if canImport(os)
internal import os
#endif

// MARK: Bundle Resource File Name Splitting

/// A file for Bundle's look up table, including its product and platform range if they exist.
/// For example: `foo-iphoneos~iphone.bar` has a "no product or platform" of "foo", a platform of "~iphone", a product of "-iphoneos".
extension BundleQueryTable {
    struct SplitFileName {
        
        // MARK: - Properties
                
        // Full range of the input.
        var name: Range<Int>
        
        /// Range of the product, including `-`, if present.
        var productRange: Range<Int>?
        
        /// Range of the platform, including `~`, if present.
        var platformRange: Range<Int>?
        
        /// Range of the "start type" (e.g., foo.bar.baz -> bar.baz). Only set if endType != startType
        var startType: Range<Int>?
        
        /// Range of the "end type" (e.g., foo.bar.baz -> .baz), if a type is present.
        var endType: Range<Int>?

        /// The range of the name before the product and platform. If there is no product and platform, then this is equal to `name`.
        var beforeProductPlatformRange: Range<Int>
        
        /// The range of the name after the product and platform. If there is no product and platform, then this is empty. If there is a product and platform, but there is nothing after it in the string, then this is also empty.
        var afterProductPlatformRange: Range<Int>
        
        // MARK: Init
        
        /// Calculate ranges from a file system representation or UTF8Span (`str.utf8Span.span`).
        init(name: Span<UInt8>) {
            let productAndPlatform = ProductAndPlatform.current()
            self.init(name: name, productAndPlatform: productAndPlatform)
        }

        /// Testing or internal entry point.
        /// - Parameters:
        ///     - name: The full name of the file.
        ///     - product: The product to search for, or `nil` if there is no product name (macOS is the only platform with no product name). For example `~ipad` or `~iphone`.
        ///     - platform: The platform to search for, e.g. `-macos` or `-iphoneos`.
        ///     - fallbackProduct: On some platforms (macOS, visionOS), running an iPad app is supported. In those cases, we not only search for the product name of the hardware, passed into the `product` argument, but also the product name of its original platform (currently always `~ipad`). Pass `nil` if there is no fallback search.
        init(name nameContentsSpan: Span<UInt8>, productAndPlatform: ProductAndPlatform) {
            name = 0..<nameContentsSpan.count

            guard !name.isEmpty else {
                productRange = nil
                platformRange = nil
                startType = nil
                endType = nil
                beforeProductPlatformRange = name
                afterProductPlatformRange = name
                return
            }
            
            // Iterate the string once, to find the first and last `.`.

            // Scope access to the span here
            do {
                var firstDot: Int?
                var lastDot: Int?

                let start = name.startIndex
                let end = name.endIndex
                
                for i in start..<end {
                    if nameContentsSpan[i] == UInt8(ascii: ".") {
                        let idx = i
                        if firstDot == nil {
                            firstDot = idx
                        }
                        
                        // We will continually reset this value to the last dot we find.
                        lastDot = idx
                    }
                }
                
                if let lastDot, lastDot != end - 1 {
                    // foo-iphoneos~iphone.bar
                    //                     ***
                    endType = (lastDot + 1)..<end
                    
                    // Search for the type from the beginning (type defined as everything after the first '.')
                    // e.g., a file name like foo.jpg.gz has a type of 'jpg.gz'
                    // A '.' at the start of the string does not result in the entire name being a 'type'
                    if let firstDot, firstDot != lastDot {
                        // foo-iphoneos~iphone.bar.baz
                        //                     *******
                        startType = (firstDot + 1)..<end
                    }
                }
                
                (productRange, platformRange) = productAndPlatformRange(nameContentsSpan, expectedProduct: productAndPlatform.productName, expectedPlatform: productAndPlatform.platform)
                
                // We only check for fallback product on some platforms
    #if (os(macOS) || os(visionOS)) && !targetEnvironment(exclaveKit)
                if let fallbackProduct = productAndPlatform.fallbackProductName, productRange == nil && platformRange == nil {
                    // Look for "-macos~ipad" or "-visionos~ipad". In both cases, ipad is the fallback path.
                    (productRange, platformRange) = productAndPlatformRange(nameContentsSpan, expectedProduct: fallbackProduct, expectedPlatform: productAndPlatform.platform)
                    
                    if productRange == nil && platformRange == nil {
                        // Try again, but ignore the platform i.e. look for "~ipad."
                        (productRange, platformRange) = productAndPlatformRange(nameContentsSpan, expectedProduct: fallbackProduct, expectedPlatform: nil)
                    }
                }
    #endif
            }
            
            // Figure out a string that excludes both platform and product name
            // e.g., foo-iphone~iphoneos.jpg -> foo.jpg
            switch (productRange, platformRange) {
            case (.some(let prod), .some(let plat)):
                // start at the platform, remove until end of product
                // e.g., foo-iphone~iphoneos.jpg -> foo.jpg
                beforeProductPlatformRange = name.lowerBound..<plat.lowerBound
                if prod.upperBound < name.upperBound {
                    afterProductPlatformRange = prod.upperBound..<name.upperBound
                } else {
                    afterProductPlatformRange = name.upperBound..<name.upperBound
                }
            case (.some(let prod), .none):
                // start at the product, remove until end of product
                // e.g., foo-iphone.jpg -> foo.jpg
                beforeProductPlatformRange = name.lowerBound..<prod.lowerBound
                if prod.upperBound < name.upperBound {
                    afterProductPlatformRange = prod.upperBound..<name.upperBound
                } else {
                    afterProductPlatformRange = name.upperBound..<name.upperBound
                }
            case (.none, .some(let plat)):
                // start at the platform, remove until end of platform
                // e.g., foo~iphoneos.jpg -> foo.jpg
                beforeProductPlatformRange = name.lowerBound..<plat.lowerBound
                if plat.upperBound < name.upperBound {
                    afterProductPlatformRange = plat.upperBound..<name.upperBound
                } else {
                    afterProductPlatformRange = name.upperBound..<name.upperBound
                }
            case (.none, .none):
                beforeProductPlatformRange = name
                afterProductPlatformRange = name.count..<name.count
            }
        }
        
        // MARK: - Calculated properties
        
        var stem: Range<Int> {
            if let startType, startType.lowerBound > name.lowerBound {
                name.lowerBound..<startType.lowerBound - 1
            } else if let endType, endType.lowerBound > name.lowerBound {
                name.lowerBound..<endType.lowerBound - 1
            } else {
                name
            }
        }
        
        var hasProduct: Bool {
            productRange != nil
        }
        
        var hasPlatform: Bool {
            platformRange != nil
        }
        
        var order: ProductPlatformOrder {
            ProductPlatformOrder(hasProduct: hasProduct, hasPlatform: hasPlatform)
        }
        
        // MARK: -
        
        func withNoProductOrPlatform<T: ~Copyable>(in span: Span<UInt8>, _ body: (Span<UInt8>) throws -> T) rethrows -> T {
            // We can provide this cheaply, if the name doesn't have a product or platform, or if it is a prefix only.
            if afterProductPlatformRange.isEmpty {
                return try body(span.extracting(beforeProductPlatformRange))
            } else {
                // Otherwise, we have to copy the before and after part into a temporary buffer.
                return try withUnsafeTemporaryAllocation(of: UInt8.self, capacity: beforeProductPlatformRange.count + afterProductPlatformRange.count) { temporaryBuffer in
                    let beforeProductPlatform = span.extracting(beforeProductPlatformRange)
                    let afterProductPlatform = span.extracting(afterProductPlatformRange)

                    if !beforeProductPlatform.isEmpty {
                        beforeProductPlatform.withUnsafeBufferPointer { beforeBuffer in
                            temporaryBuffer.baseAddress!.initialize(from: beforeBuffer.baseAddress!, count: beforeBuffer.count)
                            
                            if !afterProductPlatform.isEmpty {
                                afterProductPlatform.withUnsafeBufferPointer { afterBuffer in
                                    (temporaryBuffer.baseAddress! + beforeBuffer.count).initialize(from: afterBuffer.baseAddress!, count: afterBuffer.count)
                                }
                            }
                        }
                        
                        return try body(temporaryBuffer.span)
                    } else if !afterProductPlatform.isEmpty {
                        afterProductPlatform.withUnsafeBufferPointer { afterBuffer in
                            temporaryBuffer.baseAddress!.initialize(from: afterBuffer.baseAddress!, count: afterBuffer.count)
                        }

                        return try body(temporaryBuffer.span)
                    } else {
                        return try body(span)
                    }
                }
            }
        }
    }
}

/// Finds the product and the platform in the name of a file.
///
/// The search goes from the end of the name back to the start, and stops at the first `-`. A product (`~iphone`) or a platform (`-iphoneos`) ends at the next `.` after it, or at the end of the name. The type of the file comes after it, and the type can have more dots, or there can be no type: `foo-macos.tar.gz` and `foo.bar-macos` have the platform `-macos`. A `-` or `~` at the start of the name is not a platform or product, and a `~` with nothing after it is not a product. If a product is found, the platform ends where the product starts.
///
/// - Parameters:
///   - expectedProduct: The product to look for. Pass `nil` to look for no product.
///   - expectedPlatform: The platform to look for. A `nil` platform is never found, but the search still stops at the first `-`.
func productAndPlatformRange(_ name: Span<UInt8>, expectedProduct: String?, expectedPlatform: String?) -> (productRange: Range<Int>?, platformRange: Range<Int>?) {
    var productRange: Range<Int>?
    var platformRange: Range<Int>?

    // The next dot at the right of the character we look at, or the end of the name
    var nextDot = name.count

    var i = name.count - 1
    while i > 0 {
        let c = name[i]
        if c == UInt8(ascii: ".") {
            nextDot = i
        }

        if let expectedProduct, c == UInt8(ascii: "~"), productRange == nil {
            // foo-iphoneos~iphone.bar
            //             *******
            // A product has a name after the tilde, so the tilde at the end of the name of a backup file (foo.bar~) is not a product.
            if i + 1 < nextDot && name.contentsEqual(to: expectedProduct.utf8Span.span, in: i..<nextDot) {
                productRange = i..<nextDot
            }
        } else if c == UInt8(ascii: "-") {
            // foo-iphoneos~iphone.bar
            //    *********
            // or
            // foo-iphoneos.bar
            //    *********
            let end = productRange?.lowerBound ?? nextDot
            if let expectedPlatform, name.contentsEqual(to: expectedPlatform.utf8Span.span, in: i..<end) {
                platformRange = i..<end
            }
            break
        }

        i -= 1
    }

    return (productRange, platformRange)
}

// MARK: - Info Plist Key Splitting

/// A split key name for Info.plist content.
/// Unlike the SplitFileName above, the platform and product suffixes must be at the end of the key. We do not attempt to take the type (after the last `.`) and combine it with the rest of the file name.
struct PlatformAndProductKey {
    let fullKey: String
    let baseKeyRange: Range<String.Index>
    let platformSuffixRange: Range<String.Index>?
    let productSuffixRange: Range<String.Index>?
    let forceCompatibleApp: Bool
    
    init?(fullKey: String, forceCompatibleApp: Bool) {
        if fullKey.isEmpty {
            // Empty string
            return nil
        }
        
        self.fullKey = fullKey
        self.forceCompatibleApp = forceCompatibleApp
                
        var minus: String.Index?
        var tilde: String.Index?
        
        let span = fullKey.utf8Span
        let view = fullKey.utf8
        let start = view.startIndex
        
        var it = span.makeUnicodeScalarIterator()
        it.reset(roundingForwardsFrom: span.count)
        while let c = it.previous() {
            if minus == nil && c == UnicodeScalar("-") {
                minus = view.index(start, offsetBy: it.currentCodeUnitOffset)
                if tilde != nil {
                    // We found both - just quit the search
                    break
                }
            } else if tilde == nil && c == UnicodeScalar("~") {
                tilde = view.index(start, offsetBy: it.currentCodeUnitOffset)
                if minus != nil {
                    // We found both - just quit the search
                    break
                }
            }
        }
        
        if minus == nil && tilde == nil {
            return nil
        }
        
        // minus must come before tilde if both are present
        if let minus, let tilde {
            if tilde <= minus {
                return nil
            }
        }
        
        if let minus {
            baseKeyRange = fullKey.startIndex..<minus
        } else {
            // We force unwrap because we know both are not nil (from above)
            baseKeyRange = fullKey.startIndex..<tilde!
        }
        
        guard !baseKeyRange.isEmpty else {
            return nil
        }
        
        if let minus {
            let afterMinus = fullKey.utf8.index(after: minus)
            guard afterMinus != fullKey.endIndex else { return nil }
            let end = if let tilde { tilde } else { fullKey.endIndex }
            let range = afterMinus..<end
            guard !range.isEmpty else { return nil }
            platformSuffixRange = range
        } else {
            platformSuffixRange = nil
        }
        
        if let tilde {
            let afterTilde = fullKey.utf8.index(after: tilde)
            guard afterTilde != fullKey.endIndex else { return nil }
            let range = afterTilde..<fullKey.endIndex
            guard !range.isEmpty else { return nil }
            productSuffixRange = range
        } else {
            productSuffixRange = nil
        }
        
        if let platformSuffixRange, productSuffixRange == nil {
            // With no platform, only check the product
            guard ProductAndPlatform.supportedPlatformName(fullKey[platformSuffixRange], forceCompatibleApp: forceCompatibleApp) else {
                return nil
            }
        } else if let productSuffixRange, platformSuffixRange == nil {
            // With no product, check only the platform
            guard ProductAndPlatform.supportedProductName(fullKey[productSuffixRange], forceCompatibleApp: forceCompatibleApp) else {
                return nil
            }
        } else if let productSuffixRange, let platformSuffixRange {
            // Check both
            guard ProductAndPlatform.supportedProductName(fullKey[productSuffixRange], forceCompatibleApp: forceCompatibleApp) && ProductAndPlatform.supportedPlatformName(fullKey[platformSuffixRange], forceCompatibleApp: forceCompatibleApp) else {
                return nil
            }
        } else {
            return nil
        }
    }
    
    var baseKey: String {
        String(fullKey[baseKeyRange])
    }

    var isCurrentPlatformAndProduct: Bool {
        if platformSuffixRange == nil && productSuffixRange == nil {
            // This is a normal key with no platform or product suffix
            return true
        }
        
        var result = false
        // Either platform or product must be set, or both
        if let platformSuffixRange, let productSuffixRange {
            result = fullKey[productSuffixRange] == ProductAndPlatform.productName && fullKey[platformSuffixRange] == ProductAndPlatform.platformName
        } else if let productSuffixRange {
            // If no platform (e.g. "iphoneos") is specified in the key, then check only the product name.
            result = fullKey[productSuffixRange] == ProductAndPlatform.productName
        } else if let platformSuffixRange {
            // If no product name (e.g. "ipad") is specified in the key, then check only the platform name.
            result = fullKey[platformSuffixRange] == ProductAndPlatform.platformName
        }
        
        // Only two platforms have 'compatible app' concepts
    #if (os(macOS) || os(visionOS)) && !targetEnvironment(exclaveKit)
        if !result && forceCompatibleApp {
            if let platformSuffixRange, let productSuffixRange {
                // The key name has both a platform and a product. We will allow the product to be iPad, but the platform must match the actual platform (e.g. macos). This is a way for apps to cheaply supply a new value for a key by just putting one additional value in.
                #if os(macOS)
                // For compatible apps, fall back to the key with ipad variants, e.g. "key-macos~ipad".
                result = fullKey[platformSuffixRange] == "macos" && fullKey[productSuffixRange] == "ipad"
                #elseif os(visionOS)
                // For compatible apps, fall back to the key with ipad variants, e.g. "key-visionos~ipad"
                result = fullKey[platformSuffixRange] == "visionos" && fullKey[productSuffixRange] == "ipad"
                #endif
            } else if let productSuffixRange {
                // The key name has a product only. We allow the "~ipad" name.
                result = fullKey[productSuffixRange] == "ipad"
            } else if let platformSuffixRange {
                // The key name has a platform only. We allow the "-iphoneos" name.
                result = fullKey[platformSuffixRange] == "iphoneos"
            }
        }
    #endif
        
        return result
    }
    
    func sortedOverrides(inPropertyList plist: [String : any Sendable], forceCompatibleApp: Bool) -> [String] {
        var searchList: [String] = []
        
        let keyNameWithBoth = "\(fullKey[baseKeyRange])-\(ProductAndPlatform.platformName)~\(ProductAndPlatform.productName)"
        let keyNameWithProduct = "\(fullKey[baseKeyRange])~\(ProductAndPlatform.productName)"
        let keyNameWithPlatform = "\(fullKey[baseKeyRange])-\(ProductAndPlatform.platformName)"
        
#if (os(macOS) || os(visionOS)) && !targetEnvironment(exclaveKit)
        let keyNameWithProductFallback: String?
        let keyNameWithPlatformFallback: String?
        let keyNameWithMixedFallback: String?
        
        if forceCompatibleApp {
            // ~ipad
            keyNameWithProductFallback = "\(fullKey[baseKeyRange])~\("ipad")"
            
            // -iphoneos
            keyNameWithPlatformFallback = "\(fullKey[baseKeyRange])-\("iphoneos")"
            
            // -macos~ipad, -visionos~ipad
            keyNameWithMixedFallback = "\(fullKey[baseKeyRange])-\(ProductAndPlatform.platformName)~\("ipad")"
        } else {
            keyNameWithProductFallback = nil
            keyNameWithPlatformFallback = nil
            keyNameWithMixedFallback = nil
        }
        
        // Mixed goes first. It's a very specific case, and if it is present the key was designed specifically for use in this environment.
        if let keyNameWithMixedFallback {
            searchList.append(keyNameWithMixedFallback)
        }
#endif
        
        // Create an ordered list of what keys are used. Use "correct" names first, then fallbacks. Most specific to least.
        searchList.append(keyNameWithBoth)
        searchList.append(keyNameWithProduct)
        searchList.append(keyNameWithPlatform)
        
#if (os(macOS) || os(visionOS)) && !targetEnvironment(exclaveKit)
        if let keyNameWithProductFallback {
            searchList.append(keyNameWithProductFallback)
        }
        
        if let keyNameWithPlatformFallback {
            searchList.append(keyNameWithPlatformFallback)
        }
#endif
        
        let overrides = searchList.compactMap { key -> String? in
            if let _ = plist[key] {
                return key
            } else {
                return nil
            }
        }
        
        return overrides
    }
}

