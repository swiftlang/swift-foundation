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
#if FOUNDATION_FRAMEWORK
// For dyld_get_active_platform
internal import MachO_Private.dyld
#endif

internal let _platformExecutablesSubdirectoryName: String = {
#if os(macOS) || os(iOS) || os(watchOS) || os(tvOS) || os(visionOS)
    // Odd but true, for iOS et. al.
    // Historical note: This used to search the directories "Mac OS X", "MacOSClassic", then "MacOS8". As of 10.13 we only look in "MacOS".
    "MacOS"
#elseif os(Windows)
    "Windows"
#elseif os(Linux) || os(Android)
    "Linux"
#elseif os(FreeBSD) || os(OpenBSD)
    "FreeBSD"
#elseif os(WASI)
    "WASI"
#else
    "Other"
#endif
}()

/// Used for ordering strings, file names, or whatever else may contain a product and platform pair.
struct ProductPlatformOrder : Comparable {
    /// e.g. "iphone", "ipad"
    var hasProduct: Bool
    
    /// e.g. "iphoneos", "watchos"
    var hasPlatform: Bool
    
    init(hasProduct: Bool, hasPlatform: Bool) {
        self.hasProduct = hasProduct
        self.hasPlatform = hasPlatform
    }
    
    public static func == (left: Self, right: Self) -> Bool {
        left.order == right.order
    }

    public static func < (left: Self, right: Self) -> Bool {
        left.order < right.order
    }
    
    private var order: Int {
        // This is the order - least to most specific
        //         NoProductNoPlatform,
        //         WithProductNoPlatform,
        //         NoProductWithPlatform,
        //         WithProductWithPlatform,

        switch (hasProduct, hasPlatform) {
        case (false, false): 1
        case (true, false): 2
        case (false, true): 3
        case (true, true): 4
        }
    }
}

// A compatible app is an iPhone or iPad app that the system runs on another platform (macOS or visionOS). It also reads the iPad variants of resources, Info.plist keys and strings. Only Foundation.framework can ask the system, so `isCompatibleApp` and `compatibleAppFollowsiOSBehavior` are implemented there; everywhere else there are no compatible apps.
extension Bundle {
    /// Whether the compatible-app variants apply: the system runs this process as a compatible app, or the caller asks to act as one. Only macOS and visionOS have compatible apps.
    internal static func usesCompatibleAppVariants(forcing force: Bool) -> Bool {
#if (os(macOS) && !targetEnvironment(exclaveKit)) || os(visionOS)
        force || isCompatibleApp
#else
        false
#endif
    }
}

#if !FOUNDATION_FRAMEWORK
extension Bundle {
    /// Whether the system runs this process as an iPad app on another platform.
    internal static var isCompatibleApp: Bool { false }

    /// Whether this process follows the iOS behavior, for example for product and device names.
    internal static var compatibleAppFollowsiOSBehavior: Bool { false }
}
#endif

struct ProductAndPlatform {
    let platform: String
    let productName: String?
    let fallbackProductName: String?
    
    static func current(forceCompatibleApp: Bool = false) -> Self {
        let productName: String?
#if os(iOS) || os(watchOS) || os(tvOS) || os(visionOS)
        productName = productNameWithPrefix
#elseif os(macOS)
        // for iPad apps on macOS, support product names so they can use macOS-specific resources
        if Bundle.compatibleAppFollowsiOSBehavior {
            productName = productNameWithPrefix
        } else {
            productName = nil
        }
#else
        productName = nil
#endif
        
        // iPad apps on macOS and visionOS also use the iPad variants
        let fallbackProductName: String? = Bundle.usesCompatibleAppVariants(forcing: forceCompatibleApp) ? "~ipad" : nil
        
        return ProductAndPlatform(platform: platformNameWithPrefix, productName: productName, fallbackProductName: fallbackProductName)
    }
    
    static func supportedPlatformName(_ platformName: Substring, forceCompatibleApp: Bool) -> Bool {
#if targetEnvironment(exclaveKit)
        // ExclaveKit supports no platform prefixes
        return false
#elseif os(visionOS)
        if platformName.starts(with: "visionos") {
            return true
        } else if forceCompatibleApp && platformName.starts(with: "iphoneos") {
            return true
        } else {
            return false
        }
#elseif os(iOS)
        return platformName.starts(with: "iphoneos")
#elseif os(watchOS)
        return platformName.starts(with: "watchos")
#elseif os(tvOS)
        return platformName.starts(with: "tvos")
#elseif os(macOS)
        if platformName.starts(with: "macos") {
            return true
        } else if forceCompatibleApp && platformName.starts(with: "iphoneos") {
            return true
        } else {
            return false
        }
#else
        // This OS supports no platform prefixes
        return false
#endif
    }

    // _CFBundleSupportedProductName
    static func supportedProductName(_ productName: Substring, forceCompatibleApp: Bool) -> Bool {
#if targetEnvironment(exclaveKit)
        // ExclaveKit supports no product suffixes
        return false
#elseif os(visionOS)
        if productName.starts(with: "applevision") {
            return true
        } else if forceCompatibleApp && productName.starts(with: "ipad") {
            return true
        } else {
            return false
        }
#elseif os(iOS)
        if productName.starts(with: "iphone") {
            return true
        } else if productName.starts(with: "ipad") {
            return true
        } else if productName.starts(with: "ipod") {
            return true
        } else {
            return false
        }
#elseif os(watchOS)
        return productName.starts(with: "applewatch")
#elseif os(tvOS)
        if productName.starts(with: "appletv") {
            return true
        } else {
#if !RC_HIDE_J490
            if productName.starts(with: "home") {
                return true
            }
#endif
            return false
        }
#elseif os(macOS)
        if forceCompatibleApp && productName.starts(with: "ipad") {
            return true
        } else {
            // MacOS uses an empty string for a product name. We do not distinguish at this time between kinds of Mac products
            return false
        }
#else
        // This OS supports no product suffixes
        return false
#endif
    }

    // MARK: - Platform and Product Constants
    
    static let platformName: String = {
        // aka _CFGetPlatformName
        // See also: https://github.com/swiftlang/swift/blob/main/include/swift/AST/PlatformKinds.def
#if targetEnvironment(exclaveKit)
        // Check this first, because os(macOS) and the other Apple platforms are also true on ExclaveKit
        ""
#elseif os(macOS)
        "macos"
#elseif os(visionOS)
        "visionos"
#elseif os(iOS)
        "iphoneos"
#elseif os(watchOS)
        "watchos"
#elseif os(tvOS)
        "tvos"
#elseif os(Linux) || os(Android)
        "linux"
#elseif os(Windows)
        "windows"
#elseif os(FreeBSD) || os(OpenBSD)
        "freebsd"
#elseif os(WASI)
        "wasi"
#else
        ""
#endif
    }()
    
    static let platformNameWithPrefix: String = {
#if targetEnvironment(exclaveKit)
        // ExclaveKit has no platform suffix
        ""
#else
        "-\(platformName)"
#endif
    }()
    
    // _CFGetProductName / _getProductName
    static let productName: String = {
        // This used to fall back to "iphone" on all unknown TARGET_OS_IPHONE platforms, but since that macro covers a wide swath of platforms, it now falls back to an empty string.
        let platform = getProductName() ?? ""
#if canImport(os)
        Logger(bundleResourceLog).debug("Using ~\(platform, privacy: .public) resources")
#endif
        return platform
    }()

    static let productNameWithPrefix: String = {
        "~\(productName)"
    }()

    // MARK: - Calculation of Product Name
    
    private static func getProductName() -> String? {
#if targetEnvironment(exclaveKit) || !canImport(Darwin)
        // Only Apple platforms have product names
        return nil
#else
        // iOS apps on Mac use this environment variable. It is also set on iPad when launching an iPhone app.
        // We only honor the classic suffix if it is one of two preset values. Otherwise we fall back to the result of sysctlbyname.
        if let classicSuffix = Platform.getEnvSecure("CLASSIC_SUFFIX") {
            if classicSuffix == "iphone" {
#if canImport(os)
                Logger(bundleResourceLog).debug("Using ~iphone resources (classic)")
#endif
                return "iphone"
            }
            
            if classicSuffix == "ipad" {
#if canImport(os)
                Logger(bundleResourceLog).debug("Using ~ipad resources (classic)")
#endif
                return "ipad"
            }
        }
        
#if os(macOS)
        // For mac, return here.
        return nil
#else
        
        let deviceName: String
#if targetEnvironment(simulator)
        if let legacyAssetSuffix = Platform.getEnvSecure("SIMULATOR_LEGACY_ASSET_SUFFIX") {
            // If the simulator sets this value, use it first
            if legacyAssetSuffix == "iphone" {
                return "iphone"
            } else if legacyAssetSuffix == "ipad" {
                return "ipad"
            }
        }
        
        guard let simModelIdentifier = Platform.getEnvSecure("SIMULATOR_MODEL_IDENTIFIER") else {
            // We're not going to match anything below, either
            return nil
        }
        
        // Otherwise, the sim sets this model identifier envvar
        deviceName = simModelIdentifier
#else
        // On hardware, check the result of hw.machine
        var nameBuffer: [CChar] = .init(repeating: 0, count: 256)
        let machineName = nameBuffer.withUnsafeMutableBufferPointer { buffer -> String? in
            let raw = UnsafeMutableRawBufferPointer(buffer)
            var count = raw.count - 1 // leave room to null-terminate
            let ret = sysctlbyname("hw.machine", raw.baseAddress!, &count, nil, 0)
            guard ret == 0 || (ret == -1 && errno == ENOMEM) else {
                return nil
            }
            return raw.withMemoryRebound(to: CChar.self) { resultBuffer in
                resultBuffer[count] = 0
                return String(validatingCString: resultBuffer.baseAddress!)
            }
        }
        
        guard let machineName else {
            return nil
        }
        
        deviceName = machineName
#endif
        if deviceName.hasPrefix("iPhone") {
            return "iphone"
        } else if deviceName.hasPrefix("iPod") {
            return "ipod"
        } else if deviceName.hasPrefix("iPad") {
            return "ipad"
        } else if deviceName.hasPrefix("Watch") {
            return "applewatch"
        } else if deviceName.hasPrefix("AppleTV") {
            return "appletv"
        } else if deviceName.hasPrefix("RealityDevice") {
            return "applevision"
        } else {
#if !RC_HIDE_J490
            if deviceName.hasPrefix("HomeAccessory") {
                return "home"
            }
#endif
            return nil
        }
#endif // os(macOS)
#endif // targetEnvironment(exclaveKit) || !canImport(Darwin)
    }
}
