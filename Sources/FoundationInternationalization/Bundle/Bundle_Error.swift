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
internal import CoreFoundation_Private.ForFoundationOnly
#endif

extension BundleInner {
    enum BundleErrorCode : Int {
        case notFound = 4
        case notLoadable = 3584
        case architectureMismatchError = 3585
        case runtimeMismatchError = 3586
        case loadError = 3587
        case linkError = 3588
        
        var cocoaErrorCode: CocoaError.Code {
            switch self {
            // NSFileNoSuchFileError (4), the same value as CFBundleExecutableNotFoundError
            case .notFound: CocoaError.fileNoSuchFile
            case .notLoadable: CocoaError.executableNotLoadable
            case .architectureMismatchError: CocoaError.executableArchitectureMismatch
            case .runtimeMismatchError: CocoaError.executableRuntimeMismatch
            case .loadError: CocoaError.executableLoad
            case .linkError: CocoaError.executableLink
            }
        }
    }
    
    /// Create a localized error with some critical keys set.
    func error(for code: BundleErrorCode, executableURL: URL?, debugString: String? = nil) -> CocoaError {
        // _CFBundleCreateErrorDebug
#if FOUNDATION_FRAMEWORK
        let nsBundle = Bundle(identifier: "com.apple.CoreFoundation")
#else
        // The localized strings of the error come from CoreFoundation.framework. Elsewhere there are none, so the strings use the default values.
        let nsBundle: Bundle? = nil
#endif
                
        var userInfo: [String: Any] = [:]
        
        userInfo["NSBundlePath"] = path

        if let executablePath = executableURL?.fileSystemPath() {
            userInfo["NSFilePath"] = executablePath
        }
        
        if let debugString {
            userInfo[NSDebugDescriptionErrorKey] = debugString
        }
        
        let descFormat: String
        let reason: String
        let suggestion: String
        
        switch code {
        case .notFound:
            descFormat = String(localized: "BundleErr4", defaultValue: "The bundle \\U201c%@\\U201d couldn\\U2019t be loaded because its executable couldn\\U2019t be located.", table: "Error", bundle: nsBundle, comment: "NSFileNoSuchFileError")
            reason = String(localized: "BundleErr4-C", defaultValue: "The bundle\\U2019s executable couldn\\U2019t be located.", table: "Error", bundle: nsBundle, comment: "NSFileNoSuchFileError")
            suggestion = String(localized: "BundleErr4-R", defaultValue: "Try reinstalling the bundle.", table: "Error", bundle: nsBundle, comment: "NSFileNoSuchFileError")
        case .notLoadable:
            descFormat = String(localized: "BundleErr3584", defaultValue: "The bundle \\U201c%@\\U201d couldn\\U2019t be loaded because its executable isn\\U2019t loadable.", table: "Error", bundle: nsBundle, comment: "NSExecutableNotLoadableError")
            reason = String(localized: "BundleErr3584-C", defaultValue: "The bundle\\U2019s executable isn\\U2019t loadable.", table: "Error", bundle: nsBundle, comment: "NSExecutableNotLoadableError")
            suggestion = String(localized: "BundleErr3584-R", defaultValue: "Try reinstalling the bundle.", table: "Error", bundle: nsBundle, comment: "NSExecutableNotLoadableError")

        case .architectureMismatchError:
            descFormat = String(localized: "BundleErr3585", defaultValue: "The bundle \\U201c%@\\U201d couldn\\U2019t be loaded because it doesn\\U2019t contain a version for the current architecture.", table: "Error", bundle: nsBundle, comment: "NSExecutableArchitectureMismatchError")
            reason = String(localized: "BundleErr3585-C", defaultValue: "The bundle doesn\\U2019t contain a version for the current architecture.", table: "Error", bundle: nsBundle, comment: "NSExecutableArchitectureMismatchError")
            suggestion = String(localized: "BundleErr3585-R", defaultValue: "Try installing a universal version of the bundle.", table: "Error", bundle: nsBundle, comment: "NSExecutableArchitectureMismatchError")
        case .runtimeMismatchError:
            descFormat = String(localized: "BundleErr3586", defaultValue: "The bundle \\U201c%@\\U201d couldn\\U2019t be loaded because it isn\\U2019t compatible with the current application.", table: "Error", bundle: nsBundle, comment: "NSExecutableRuntimeMismatchError")
            reason = String(localized: "BundleErr3586-C", defaultValue: "The bundle isn\\U2019t compatible with this application.", table: "Error", bundle: nsBundle, comment: "NSExecutableRuntimeMismatchError")
            suggestion = String(localized: "BundleErr3586-R", defaultValue: "Try installing a newer version of the bundle.", table: "Error", bundle: nsBundle, comment: "NSExecutableRuntimeMismatchError")
        case .loadError:
            descFormat = String(localized: "BundleErr3587", defaultValue: "The bundle \\U201c%@\\U201d couldn\\U2019t be loaded because it is damaged or missing necessary resources.", table: "Error", bundle: nsBundle, comment: "NSExecutableLoadError")
            reason = String(localized: "BundleErr3587-C", defaultValue: "The bundle is damaged or missing necessary resources.", table: "Error", bundle: nsBundle, comment: "NSExecutableLoadError")
            suggestion = String(localized: "BundleErr3587-R", defaultValue: "Try reinstalling the bundle.", table: "Error", bundle: nsBundle, comment: "NSExecutableLoadError")
        case .linkError:
            descFormat = String(localized: "BundleErr3588", defaultValue: "The bundle \\U201c%@\\U201d couldn\\U2019t be loaded.", table: "Error", bundle: nsBundle, comment: "NSExecutableLinkError")
            reason = String(localized: "BundleErr3588-C", defaultValue: "The bundle couldn\\U2019t be loaded.", table: "Error", bundle: nsBundle, comment: "NSExecutableLinkError")
            suggestion = String(localized: "BundleErr3588-R", defaultValue: "Try reinstalling the bundle.", table: "Error", bundle: nsBundle, comment: "NSExecutableLinkError")
        }
        
        // The description names the bundle: its CFBundleName, or else the last component of its path. The format comes from a localized strings table, so check that its format specifiers match %@ before using it.
        let name = object(forInfoDictionaryKey: "CFBundleName") as? String ?? url.lastPathComponent
#if FOUNDATION_FRAMEWORK
        if _CFStringValidateFormat(descFormat as CFString, "%@" as CFString, nil) {
            userInfo["NSLocalizedDescription"] = String(format: descFormat, name)
        }
#else
#if hasFeature(Embedded)
        // Until we have String formatting in embedded, we simply leave out the object substitution
        userInfo["NSLocalizedDescription"] = descFormat
#else
        userInfo["NSLocalizedDescription"] = descFormat.replacing("%@", with: name)
#endif
#endif
        userInfo["NSLocalizedFailureReason"] = reason
        userInfo["NSLocalizedRecoverySuggestion"] = suggestion
        
        return CocoaError(code.cocoaErrorCode, userInfo: userInfo)
    }
}

#if targetEnvironment(exclaveKit) || !FOUNDATION_FRAMEWORK
extension String {
    /// There are no localized strings for the bundle errors here, so they use the default value.
    fileprivate init(localized key: StaticString, defaultValue: String, table: String?, bundle: Bundle?, comment: StaticString?) {
        self = defaultValue
    }
}
#endif
