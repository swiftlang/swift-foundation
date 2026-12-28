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
#if canImport(os)
internal import os
#endif
internal import Foundation_Private
internal import Synchronization

#if canImport(System)
import System
#endif

// MARK: - NSSwiftBundle

// Performance note: An @objc func calling "across" to another ObjC @func results in bridging all of the Swift arguments to ObjC types (e.g., URL). ObjC entry points should get out of ObjC ASAP and call to non-ObjC common implementations whenever possible.

@objc(NSSwiftBundle) @implementation extension Bundle {
    // MARK: - Bundle Creation
    
    @nonobjc
    private class func bundle(with path: String, mode: _CFBundleCreationMode, options: CFBundleCreateOptions, filteredInfoKeyPaths: Set<InfoPlistKeyPath>?) -> Bundle? {
        let mode: BundleInner.Mode = switch mode {
        case .normal: .normal
        case .unique: .unique
        case .main: .normal // treat as normal here
        case .existingByImagePath: .existingByImagePath
        default:
            fatalError("unknown mode")
        }
        
        // These are mapped 1:1
        let options = BundleInner.CreateOptions(rawValue: options.rawValue)
        
        return try? BundleCache.cache.bundle(at: path, mode: mode, options: options, filteredInfoKeyPaths: filteredInfoKeyPaths)
    }
    
    @objc(_bundleWithURL:mode:options:filteredInfoKeyPaths:)
    class func _bundle(with url: URL, mode: _CFBundleCreationMode, options: CFBundleCreateOptions, filteredInfoKeyPaths: Set<String>?) -> Bundle? {
        let path = url.fileSystemPath()
        return bundle(with: path, mode: mode, options: options, filteredInfoKeyPaths: InfoDictionary.keyPaths(from: filteredInfoKeyPaths))
    }
    
    @objc(_bundleWithPath:mode:options:filteredInfoKeyPaths:)
    class func _bundle(withPath path: String, mode: _CFBundleCreationMode, options: CFBundleCreateOptions, filteredInfoKeyPaths: Set<String>?) -> Bundle? {
        return bundle(with: path, mode: mode, options: options, filteredInfoKeyPaths: InfoDictionary.keyPaths(from: filteredInfoKeyPaths))
    }
    
    @objc(_bundleIfLooksLikeBundleWithURL:)
    class func _bundleIfLooksLike(with url: URL) -> Bundle? {
        // We assume callers of this do not want the bundle cached, so we always use unique here
        guard let bundle = try? BundleCache.cache.bundle(at: url.fileSystemPath(), mode: .unique, options: [], filteredInfoKeyPaths: nil) else {
            return nil
        }
        
        let effectiveLayoutVersion = bundle.inner.effectiveLayoutVersion
        if effectiveLayoutVersion == .flat || effectiveLayoutVersion == .notABundle {
            return nil
        }
        
        return bundle
    }
    
    @objc(_bundleWithIdentifier:hint:)
    class func _bundle(withIdentifier identifier: String, hint: UnsafeMutableRawPointer?) -> Bundle? {
        BundleCache.cache.bundle(forIdentifier: identifier, hint: hint)
    }
    
    @objc(loadedBundles)
    class func loadedBundles() -> [Bundle] {
        BundleCache.cache.loadedBundles
    }
    
    /// Finish initializing this instance as the bundle at `path`. Used to create subclasses of `NSBundle`.
    ///
    /// Returns the bundle the caller should use, which is `self` unless a bundle for this path already exists. Returns `nil` if there is no bundle at that path.
    @objc(_ingestWithPath:)
    func _ingest(withPath path: String) -> Bundle? {
        do {
            return try BundleCache.cache.bundle(at: path, mode: .normal, options: [.resolvingSymlinks], filteredInfoKeyPaths: nil, instance: self)
        } catch {
#if canImport(os)
            Logger(bundleResourceLog).error("Unable to complete initialization of bundle at \(path, privacy: .private) \(String(describing: error))")
#endif
            return nil
        }
    }
    
    // MARK: -
    
    @objc(executableURLAtURL:)
    class func executableURL(at url: URL) -> URL? {
        BundleInner.executableURL(at: url)
    }
    
    @objc(bundleURLForExecutableAtURL:)
    class func bundleURLForExecutable(at url: URL) -> URL? {
        guard let bundlePath = url.fileSystemPath().bundlePathForExecutablePath else {
            return nil
        }
        return URL(fileURLWithPath: bundlePath, isDirectory: true)
    }
    
    @objc(frameworkURLForExecutablePath:)
    class func frameworkURL(forExecutablePath path: String) -> URL? {
        guard let frameworkPath = path.frameworkPathForExecutablePath(permissive: false) else {
            return nil
        }
        return URL(filePath: frameworkPath, directoryHint: .isDirectory)
    }

    @objc(mightNotBeBundleConsideringInfoDictionary:)
    func mightNotBeConsideringInfoDictionary(_ considerInfoDictionary: Bool) -> Bool {
        if inner.version == .flat || inner.version == .notABundle {
            if considerInfoDictionary {
                if infoDictionary?.isEmpty ?? true {
                    return true
                }
            } else {
                // Don't check the contents of the info dictionary. If it's flat or not a bundle, just assume the result is 'not a bundle'.
                return true
            }
        }
        
        // probably a bundle
        return false
    }

    // MARK: -

    /// Unlike `localizedString(forKey:value:table:localization:)`, this does not perform bundle localization matching
    @objc(_localizedStringForKey:value:table:bundleLocalizations:localization:preventMarkdownParsing:)
    func _localizedString(forKey key: String?, value: String?, table tableName: String?, bundleLocalizations localizations: [String]?, localization outLocalization: AutoreleasingUnsafeMutablePointer<NSString?>?, preventMarkdownParsing: Bool) -> String {
        // _CFBundleCopyLocalizedStringForLocalizations
        let (result, localization) = inner.localizedString(key: key, defaultValue: value, tableName: tableName, localizations: localizations, preventMarkdownParsing: preventMarkdownParsing)
        // Always write the out-parameter, nil if the string did not come from a localization. The CF caller reads it back and retains it, so it must never keep the caller's earlier value.
        outLocalization?.pointee = localization.map { $0 as NSString }
        return result
    }
    
    /// For use from Swift (String.LocalizationValue), not requiring bridging.
    @nonobjc
    internal func _localizedString(forKey key: String?, value: String?, table tableName: String?, bundleLocalizations localizations: [String]?, preventMarkdownParsing: Bool) -> String {
        let (result, _) = inner.localizedString(key: key, defaultValue: value, tableName: tableName, localizations: localizations, preventMarkdownParsing: preventMarkdownParsing)
        return result
    }

    // TODO: Replace with a Swift-only test; no need to expose via ObjC
    /*
    @objc(_testLocalizedStringCacheContentsForKey:table:localization:outContents:)
    func _testLocalizedStringCacheContents(forKey key: String, table tableName: String?, localization: String?, outContents: AutoreleasingUnsafeMutablePointer<NSString?>?) -> Bool {
        let (known, value) = inner.testCacheContents(forKey: key, tableName: tableName, localization: localization)
        outContents?.pointee = value.map { $0 as NSString }
        return known
    }
    */
    
    @nonobjc
    func _testLocalizedStringCacheContents(forKey key: String, table tableName: String?, localization: String?) -> (Bool, String?) {
        inner.testCacheContents(forKey: key, tableName: tableName, localization: localization)
    }

    /// The options-taking form of `_localizedStrings(forKeys:forAllLocalizationsOfTable:inBundleWith:)`, so `_CFBundleCopyFilteredLocalizedStringsForAllLocalizationsForURL` can pass its caller's options to the unique bundle it creates.
    /// This function looks up the same keys across every localization.
    @objc(_localizedStringsForKeys:forAllLocalizationsOfTable:inBundleWithURL:options:)
    class func _localizedStrings(forKeys keys: Set<String>, forAllLocalizationsOfTable tableName: String?, inBundleWith url: URL, options: CFBundleCreateOptions) -> [String : [String : String]] {
        // _CFBundleCopyFilteredLocalizedStringsForAllLocalizationsForURL
        let path = url.fileSystemPath()
        guard path.couldBeBundle else {
            return [:]
        }

        // _CFBundleCopyLocalizationInfoDictionaryKeys
        let keySet = InfoDictionary.keyPaths(ofTopLevelKeys: ["CFBundleIdentifier", "CFBundleLocalizations", "_CFBundleUseAppleLocalizations", "CFBundleDevelopmentRegion"])

        // These are mapped 1:1
        let createOptions = BundleInner.CreateOptions(rawValue: options.rawValue)

        // The CF API allows for 'treat as compatible app', but the NSBundle API does not. For now we ignore it.
        guard let unique = try? BundleCache.cache.bundle(at: path, mode: .unique, options: createOptions, filteredInfoKeyPaths: keySet) else {
            return [:]
        }

        return unique._localizedStrings(forKeys: keys, forAllLocalizationsOfTable: tableName)
    }
    
    @objc(_loadForcingLocalAndReturnError:)
    func _loadForcingLocal() throws {
        try inner.load(global: false, blocking: false, setUpClasses: false)
    }
    
    func invalidateResourceCache() {
        inner.invalidateCache()
    }

    class func invalidateResourceCachesAfterEUIDChange() {
        // When a process changes its EUID during lifetime, language-related caches may be outdated. This is not necessarily a complete flush, so this is provided for compatibility only.
        BundleCache.cache.main?.invalidateResourceCache()
        _CFLocaleResetCurrent()
        BundleCache.cache.resetBundleUserLanguages()
    }
    
    class func resetBundleUserLanguages() {
        BundleCache.cache.resetBundleUserLanguages()
    }

    @objc(_functionPointerForName:globalSearch:)
    func _functionPointer(forName name: String, globalSearch: Bool) -> UnsafeMutableRawPointer? {
        inner.functionPointer(forName: name, globalSearch: globalSearch)
    }

    @objc(_dataPointerForName:)
    func _dataPointer(forName name: String) -> UnsafeMutableRawPointer? {
        inner.dataPointer(forName: name)
    }
    
    var versionNumber: Int {
        Int(inner.versionNumber)
    }
    
    var _wrappedBundleURL: URL? {
        inner.wrappedBundleURL
    }
    
    var _wrapperContainerURL: URL? {
        inner.wrapperContainerURL
    }
    
    @objc(_infoPropertyListURL)
    var _infoPropertyListURL: URL? {
        inner.infoDictionaryURL
    }

    @objc(_supportFilesDirectoryURL)
    var _supportFilesDirectoryURL: URL? {
        inner.supportFilesDirectoryURL
    }

    @objc(_isUnique)
    var _isUnique: Bool {
        inner.unique
    }

    // Returns a subset of the bundle's property list, only including the keyPaths in the set. If the top level object is not a dictionary, you will get back an empty dictionary as the result. If the Info.plist does not exist or could not be parsed, you will get back an empty dictionary.
    @objc(_filteredInfoPropertyListWithKeyPaths:options:)
    func _filteredInfoPropertyList(withKeyPaths keyPaths: Set<String>, options: _CFBundleFilteredPlistOptions) -> [String: Any] {
        inner.filteredInfoPropertyList(withKeyPaths: InfoDictionary.keyPaths(from: keyPaths) ?? [], mapped: options.contains(.memoryMapped))
    }

    @objc(_filteredLocalizedInfoPropertyListWithKeyPaths:localizationName:options:)
    func _filteredLocalizedInfoPropertyList(withKeyPaths keyPaths: Set<String>, localizationName: String, options: _CFBundleFilteredPlistOptions) -> [String: Any] {
        inner.filteredLocalizedInfoPropertyList(withKeyPaths: InfoDictionary.keyPaths(from: keyPaths) ?? [], localizationName: localizationName, mapped: options.contains(.memoryMapped))
    }
    
    @objc(_localizationsAddingDevelopmentLocalizationBehavior:)
    func _localizationsAddingDevelopmentLocalizationBehavior(_ behavior: _CFBundleAddingDevelopmentLocalizationBehavior) -> [String] {
        // This is only called by CoreServices and has a very specific behavior.
        if behavior == .onlyIfContainsBaseProj {
            return inner.bundleLocalizationsAddingDevelopmentLocalizationOnlyIfContainsBaseLProj()
        } else {
            return inner.bundleLocalizations
        }
    }
    
    @objc(mainBundleLanguageSearchList)
    class var mainBundleLanguageSearchList: [String] {
        if let mainList = BundleCache.cache.main?.inner.languageSearchList {
            return mainList
        } else {
            return BundleCache.cache.bundleUserLanguages
        }
    }

    // MARK: - Plug-in
    
    @objc(_findFactoriesForPlugInType:)
    func _findFactoriesForPlugInType(_ typeUUID: UUID) -> [UUID]? {
        let type = PlugInTypeID(rawValue: typeUUID)
        guard let factories = inner.findFactoriesForPlugInType(type) else {
            return nil
        }
        return factories.map { $0.rawValue }
    }
        
    @objc(_registerFactoryFunction:functionName:)
    func _registerFactoryFunction(_ factoryUUID: UUID, functionName: String) -> Bool {
        let factory = PlugInFactoryID(rawValue: factoryUUID)
        BundleCache.cache.registerFactoryFunction(factoryID: factory, bundle: self, name: functionName)
        return true
    }
    
    @objc(_setLoadOnDemand:)
    func _setLoad(onDemand load: Bool) {
        inner.isLoadOnDemand = load
    }

    @objc(_isLoadOnDemand)
    func _isLoadOnDemand() -> Bool {
        inner.isLoadOnDemand
    }
    
    @objc(_isPlugIn)
    func _isPlugIn() -> Bool {
        inner.isPlugIn
    }
    
    // These are 'public' entry points that mirror the CF API

    // CF_EXPORT Boolean CFPlugInRegisterFactoryFunction(CFUUIDRef factoryUUID, CFPlugInFactoryFunction func);
    @objc(plugInRegisterFactoryUUID:function:)
    class func plugInRegisterFactoryUUID(_ factoryUUID: UUID, function: CFPlugInFactoryFunction) -> Bool {
        BundleCache.cache.registerFactoryFunction(factoryID: PlugInFactoryID(rawValue: factoryUUID), function: function)
        return true
    }

    // CF_EXPORT Boolean CFPlugInUnregisterFactory(CFUUIDRef factoryUUID);
    @objc(plugInUnregisterFactoryUUID:)
    class func plugInUnregisterFactoryUUID(_ factoryUUID: UUID) -> Bool {
        BundleCache.cache.unregisterFactory(factoryID: PlugInFactoryID(rawValue: factoryUUID))
        return true
    }

    // CF_EXPORT Boolean CFPlugInRegisterPlugInType(CFUUIDRef factoryUUID, CFUUIDRef typeUUID);
    @objc(plugInRegisterFactoryUUID:typeUUID:)
    class func plugInRegisterFactoryUUID(_ factoryUUID: UUID, typeUUID: UUID) -> Bool {
        BundleCache.cache.registerPlugInType(factoryID: PlugInFactoryID(rawValue: factoryUUID), typeID: PlugInTypeID(rawValue: typeUUID))
        return true
    }

    // CF_EXPORT Boolean CFPlugInUnregisterPlugInType(CFUUIDRef factoryUUID, CFUUIDRef typeUUID);
    @objc(plugInUnregisterFactoryUUID:typeUUID:)
    class func plugInUnregisterFactoryUUID(_ factoryUUID: UUID, typeUUID: UUID) -> Bool {
        BundleCache.cache.unregisterPlugInType(factoryID: PlugInFactoryID(rawValue: factoryUUID), typeID: PlugInTypeID(rawValue: typeUUID))
        return true
    }

    // CF_EXPORT void CFPlugInAddInstanceForFactory(CFUUIDRef factoryID);
    @objc(plugInAddInstanceForFactoryUUID:)
    class func plugInAddInstance(forFactoryUUID factoryUUID: UUID) {
        BundleCache.cache.addInstanceForFactory(factoryID: PlugInFactoryID(rawValue: factoryUUID))
    }

    // CF_EXPORT void CFPlugInRemoveInstanceForFactory(CFUUIDRef factoryID);
    @objc(plugInRemoveInstanceForFactoryUUID:)
    class func plugInRemoveInstance(forFactoryUUID factoryUUID: UUID) {
        BundleCache.cache.removeInstanceForFactories(factories: CollectionOfOne(PlugInFactoryID(rawValue: factoryUUID)))
    }

    // CF_EXPORT CFArrayRef CFPlugInFindFactoriesForPlugInType(CFUUIDRef typeID) CF_RETURNS_RETAINED
    @objc(findFactoriesForPlugInType:)
    class func findFactoriesForPlugInType(_ typeUUID: UUID) -> [UUID]? {
        guard let result = BundleCache.cache.findFactoriesForPlugInType(PlugInTypeID(rawValue: typeUUID)) else {
            return nil
        }
        return result.map { $0.rawValue }
    }

    // CF_EXPORT void *CFPlugInInstanceCreate(CFAllocatorRef allocator, CFUUIDRef factoryUUID, CFUUIDRef typeUUID);
    @objc(plugInInstanceCreateWithAllocator:factoryUUID:typeUUID:)
    class func plugInInstanceCreate(with allocator: CFAllocator?, factoryUUID: UUID, typeUUID: UUID) -> UnsafeMutableRawPointer? {
        BundleCache.cache.createPlugInInstance(allocator: allocator, factoryID: PlugInFactoryID(rawValue: factoryUUID), typeUUID: PlugInTypeID(rawValue: typeUUID))
    }
    
    // MARK: - On Demand Resources
    
    @objc(_addResourceURL:)
    func _addResourceURL(_ url: URL) -> Bool {
        guard let resourceBundle = Bundle._bundle(url: url) else {
            return false
        }
        
        if resourceBundle.inner.url == inner.url {
            fatalError("Resource bundles should not be the same bundle as the bundle they are being added to")
        }
        
        inner.addAdditionalResourceBundle(resourceBundle.inner, at: url)
        return true
    }

    @objc(_removeResourceURL:)
    func _removeResourceURL(_ url: URL) -> Bool {
        return inner.removeAdditionalResourceBundle(at: url)
    }
    
    // MARK: - CF API Helpers
    
    @objc(_allBundlesCF)
    class func _allBundlesCF() -> [Bundle] {
        BundleCache.cache.allBundlesForCF
    }
        
    @objc(bundleUserLanguages)
    class func bundleUserLanguages() -> [String] {
        BundleCache.cache.bundleUserLanguages
    }
    
#if os(macOS) && !targetEnvironment(exclaveKit)
    @objc(_setMainBundle:)
    class func _setMainBundle(_ bundle: Bundle) {
        BundleCache.cache.setMain(bundle)
    }
#endif
    
    /// The identifier of the bundle that is main right now, for CFPreferences to decide what "the current application" is.
    @objc(_mainBundleIdentifier)
    class func _mainBundleIdentifier() -> String? {
        // CFPreferences calls this to find the current application. It creates the main bundle if it does not exist yet.
        BundleCache.cache.mainBundleIdentifierCreatingMainBundle()
    }

    /// The resources directory of the bundle that is main right now, for CFPreferences to find the defaults configuration file of the current application.
    @objc(_mainBundleResourcesDirectoryURL)
    class func _mainBundleResourcesDirectoryURL() -> URL? {
        // Do not calculate this by calling back through the bundle API to fetch the main bundle - CFPreferences is called while the main bundle is created, and it can deadlock.
        BundleCache.cache.mainBundleResourcesDirectoryURL()
    }

    @objc(_cfTypeID)
    func _cfTypeID() -> CFTypeID {
        CFBundleGetTypeID()
    }
    
    // MARK: - Info Dictionary
    
    @objc(_infoDictionary2)
    var _infoDictionary2: NSMutableDictionary? {
        inner.mutableInfoDictionaryContents
    }

    /// The location of the App Store receipt inside this bundle. `-[NSBundle appStoreReceiptURL]` uses this for Mac apps, and `_CFBundleCopyAppStoreReceiptURL` returns it. `-appStoreReceiptURL` is implemented in ObjC, because it also asks LaunchServices for the receipt of iOS apps and arranges for receipt renewal on macOS.
    @objc(_appStoreReceiptURLInBundle)
    var _appStoreReceiptURLInBundle: URL? {
        inner.appStoreReceiptURL
    }

    /// Backs `-[NSBundle localizedInfoDictionary]`, which is implemented in ObjC so that it can return this object unchanged.
    @objc(_localizedInfoDictionary2)
    var _localizedInfoDictionary2: Any? {
        inner.bridgedLocalizedInfoDictionary
    }
    
    @objc(infoDictionaryFromData:)
    class func infoDictionary(from data: Data) -> NSMutableDictionary? {
        let infoDict = InfoDictionary(data: data, filteredKeyPaths: nil, forceCompatibleApp: false)
        return infoDict._borrowingMap { $0.contents }
    }
    
    @objc(infoDictionaryAtURL:fallbackToBinary:)
    class func infoDictionary(at url: URL, fallbackToBinary: Bool) -> [String : Any]? {
        // CFBundleCopyInfoDictionaryForURL
        if fallbackToBinary {
            var isDirectory = false
            if url.isBundleResource(isDirectory: &isDirectory) {
                if isDirectory {
                    guard let queryTable = BundleQueryTable(url: url, forceCompatibleApp: false, isMain: false) else {
                        return nil
                    }
                    
                    if queryTable.foundInfoDictionary {
                        return queryTable.infoDictionary.contents.info
                    } else {
                        return nil
                    }
                } else if let infoDictionary = InfoDictionary(atExecutableWithEmbeddedInfoPlistURL: url) {
                    return infoDictionary.contents.info
                } else {
                    return nil
                }
            } else {
                return nil
            }
        } else {
            guard let queryTable = BundleQueryTable(url: url, forceCompatibleApp: false, isMain: false) else {
                return nil
            }
            if queryTable.foundInfoDictionary {
                return queryTable.infoDictionary.contents.info
            } else {
                return nil
            }
        }
    }

    // MARK: - Localizations
    
    @objc(localizationsForURL:)
    class func localizations(for url: URL) -> [String]? {
        // CFBundleCopyLocalizationsForURL
        if let bundle = try? BundleCache.cache.bundle(at: url.fileSystemPath(), mode: .normal, options: [], filteredInfoKeyPaths: nil) {
            return bundle.localizations
        } else if let infoDictionary = InfoDictionary(atExecutableWithEmbeddedInfoPlistURL: url) {
            if let predefinedLocalizations = infoDictionary.predefinedLocalizations {
                return predefinedLocalizations
            }
            
            if let appleLocalizations = infoDictionary.appleLocalizations {
                return appleLocalizations
            }
            
            if let devLang = infoDictionary.developmentRegion {
                return [devLang]
            }
        }
        
        return nil
    }
    
    // MARK: - Localized Strings
    
    @objc(_localizedStringForKey:value:table:localizations:)
    func _localizedString(forKey key: String, value: String?, table: String?, localizations: [String]?) -> String {
        inner.localizedString(forKey: key, defaultValue: value, tableName: table, localizations: localizations)
    }
}

// MARK: - NSPrivateIdentifierAndLibraryName

@objc(NSPrivateIdentifierAndLibraryName) @implementation
extension Bundle {
    // This is a quicker search for a bundle with an identifier. It does not create bundle instances for everything that we have linked. It only searches for bundles that have already been created.
    class func _bundle(withIdentifier identifier: String?, andLibraryName libraryName: String?) -> Bundle? {
        guard let identifier else {
            return nil
        }
        
        // Check the mainBundle first, since it's a common case, and the identifier lookup won't return a match for it.
        if let main = BundleCache.cache.main, let mainID = main.bundleIdentifier, mainID == identifier {
            return main
        }
        
        return BundleCache.cache.bundle(forIdentifier: identifier, libraryName: libraryName)
    }
}

// MARK: - NSBundle - Main Category

@objc(NSBundle) @implementation extension Bundle {
    @objc(mainBundle)
    class var main: Bundle {
        guard let main = BundleCache.cache.main else {
            // We cannot tolerate a nil main bundle. This happens only if even the fallback main bundle at / cannot be created; the log has the reason.
            fatalError("Unable to create main bundle or the fallback main bundle at /")
        }
        return main
    }
        
    @objc(allBundles)
    class var allBundles: [Bundle] {
        // Not the same as CF's allBundles - this one is the main bundle and the bundles that are not frameworks
        BundleCache.cache.allBundles
    }
    
    @objc(allFrameworks)
    class var allFrameworks: [Bundle] {
        BundleCache.cache.allFrameworks
    }
        
    // MARK: - Loading
    
    @objc(load)
    func load() -> Bool {
        do {
            try loadAndReturnError()
            return true
        } catch {
            return false
        }
    }

    @objc(loaded)
    var isLoaded: Bool {
        @objc(isLoaded)
        get {
            return inner.executableIsLoaded
        }
    }
    
    @objc(unload)
    func unload() -> Bool {
        // Returns false when this bundle did not load the code, which stays loaded
        inner.unload(currentlyUnloadingPlugins: false)
    }
    
    @objc(preflightAndReturnError:)
    func preflight() throws {
        try inner.preflight()
    }

    @objc(loadAndReturnError:)
    func loadAndReturnError() throws {
        // This NSBundle replacement forces global loading. CFBundleLoad was always not-global and uses a different entry point, loadForcingLocal.
        try inner.load(global: true, blocking: true, setUpClasses: true)
    }
    
    // MARK: - Interior URLs
    
    @objc(bundleURL)
    var bundleURL: URL {
        inner.url
    }
    
    @objc(resourceURL)
    var resourceURL: URL? {
        inner.resourcesDirectoryURL
    }
    
    @objc(executableURL)
    var executableURL: URL? {
        inner.executableURL
    }
    
    @objc(URLForAuxiliaryExecutable:)
    func url(forAuxiliaryExecutable executableName: String) -> URL? {
        inner.url(forAuxiliaryExecutable: executableName)
    }
    
    @objc(privateFrameworksURL)
    var privateFrameworksURL: URL? {
        inner.privateFrameworksURL
    }
    
    @objc(sharedFrameworksURL)
    var sharedFrameworksURL: URL? {
        inner.sharedFrameworksURL
    }
    
    @objc(sharedSupportURL)
    var sharedSupportURL: URL? {
        inner.sharedSupportURL
    }
    
    @objc(builtInPlugInsURL)
    var builtInPlugInsURL: URL? {
        inner.builtInPlugInsURL
    }
    
    @objc(bundlePath)
    var bundlePath: String {
        inner.path
    }
    
    @objc(resourcePath)
    var resourcePath: String? {
        inner.resourcesDirectoryURL?.fileSystemPath()
    }
    
    @objc(executablePath)
    var executablePath: String? {
        inner.executableURL?.fileSystemPath()
    }
    
    @objc(pathForAuxiliaryExecutable:)
    func path(forAuxiliaryExecutable executableName: String) -> String? {
        inner.url(forAuxiliaryExecutable: executableName)?.fileSystemPath()
    }
    
    @objc(privateFrameworksPath)
    var privateFrameworksPath: String? {
        inner.privateFrameworksURL?.fileSystemPath()
    }

    @objc(sharedFrameworksPath)
    var sharedFrameworksPath: String? {
        inner.sharedFrameworksURL?.fileSystemPath()
    }

    @objc(sharedSupportPath)
    var sharedSupportPath: String? {
        inner.sharedSupportURL?.fileSystemPath()
    }

    @objc(builtInPlugInsPath)
    var builtInPlugInsPath: String? {
        inner.builtInPlugInsURL?.fileSystemPath()
    }
    
    // MARK: - Resources
    
    // MARK: URL based resources
    
    /// Non-objc entry point to avoid bridging arguments multiple times (class lookup).
    @nonobjc
    class func _url(forResource name: String?, withExtension type: String?, subdirectory: String?, in bundleURL: URL) -> URL? {
        // The Foundation NSBundle API will return nil for an empty/nil name and an empty/nil type. The CF API will just return the first in the list of all files, if possible.
        // This implementation follows the NSBundle implementation of returning nil in that case. The CF API will take a fallback path to remain compatible, by using the `paths(forResourcesOfType:)` API and taking the first result.

        if name?.isEmpty ?? true && type?.isEmpty ?? true {
            return nil
        }
        
        if let name, !name.isEmpty {
            return BundleInner.url(forResource: name, withExtension: type, subdirectory: subdirectory, at: bundleURL)
        } else if let type {
            // The historical behavior of this API is that a nil or empty name means return the first value from the 'all types' of that resource type, or nil if that result is empty (nothing of that type).
            return BundleInner.urls(forResourcesOfType: type, subdirectory: subdirectory, at: bundleURL)?.first
        } else {
            // nil name, nil type -> nil result
            return nil
        }
    }
    
    @objc(URLForResource:withExtension:subdirectory:inBundleWithURL:)
    class func url(forResource name: String?, withExtension type: String?, subdirectory: String?, in bundleURL: URL) -> URL? {
        _url(forResource: name, withExtension: type, subdirectory: subdirectory, in: bundleURL)
    }
    
    @objc(URLsForResourcesWithExtension:subdirectory:inBundleWithURL:)
    class func urls(forResourcesWithExtension type: String?, subdirectory: String?, in bundleURL: URL) -> [URL]? {
        BundleInner.urls(forResourcesOfType: type, subdirectory: subdirectory, at: bundleURL)
    }
    
    @objc(URLForResource:withExtension:)
    func url(forResource name: String?, withExtension type: String?) -> URL? {
        if isSubclassInstance {
            // A subclass can override the method with a subdirectory
            return url(forResource: name, withExtension: type, subdirectory: nil)
        }
        // n.b. do not call the localized API here - see below
        return _url(forResource: name, withExtension: type, subdirectory: nil)
    }
    
    @objc(URLForResource:withExtension:subdirectory:)
    func url(forResource name: String?, withExtension type: String?, subdirectory: String?) -> URL? {
        _url(forResource: name, withExtension: type, subdirectory: subdirectory)
    }
    
    /// Non-ObjC funnel point to avoid multiple bridges between ObjC and Swift.
    @nonobjc
    func _url(forResource name: String?, withExtension type: String?, subdirectory: String?) -> URL? {
        // It would be tempting to merge this with `url(forResource:withExtension:subdirectory:localization)`, but they actually have different behaviors. This version specifically asks for "no localization", which is (unfortunately) different than "empty localization list", or nil.
        if name?.isEmpty ?? true && type?.isEmpty ?? true {
            return nil
        }

        if let name, !name.isEmpty {
            return inner.url(forResource: name, withExtension: type, subdirectory: subdirectory, languageSearchList: .inBundle)
        } else if let type {
            // The historical behavior of this API is that a nil or empty name means return the first value from the 'all types' of that resource type, or nil if that result is empty (nothing of that type).
            return inner.urls(forResourcesOfType: type, subdirectory: subdirectory, languageSearchList: .inBundle).first
        } else {
            // nil name, nil type -> nil result
            return nil
        }
    }
    
    @objc(URLForResource:withExtension:subdirectory:localization:)
    func url(forResource name: String?, withExtension type: String?, subdirectory: String?, localization localizationName: String?) -> URL? {
        // Traditionally, the Foundation NSBundle API will return nil for an empty/nil name and an empty/nil type. The CF API would just return the first in the list of all files, if possible.
        // This implementation will follow the NSBundle implementation of returning nil in that case. The CF API will take a fallback path to remain compatible, by using the `paths(forResourcesOfType:)` API and taking the first result.
        if name?.isEmpty ?? true && type?.isEmpty ?? true {
            return nil
        }

        if let name, !name.isEmpty {
            if let localizationName, !localizationName.isEmpty {
                return inner.url(forResource: name, withExtension: type, subdirectory: subdirectory, languageSearchList: .localized(localizationName))
            } else {
                return inner.url(forResource: name, withExtension: type, subdirectory: subdirectory, languageSearchList: .unlocalized)
            }
        } else if let type {
            // The historical behavior of this API is that a nil or empty name means return the first value from the 'all types' of that resource type, or nil if that result is empty (nothing of that type).
            if let localizationName, !localizationName.isEmpty {
                return inner.urls(forResourcesOfType: type, subdirectory: subdirectory, languageSearchList: .localized(localizationName)).first
            } else {
                return inner.urls(forResourcesOfType: type, subdirectory: subdirectory, languageSearchList: .unlocalized).first
            }
        } else {
            // nil name, nil type -> nil result
            return nil
        }
    }
    
    @objc(URLsForResourcesWithExtension:subdirectory:)
    func urls(forResourcesWithExtension type: String?, subdirectory: String?) -> [URL]? {
        // It would be tempting to merge this with `url(forResource:withExtension:subdirectory:localization)`, but they actually have different behaviors. This version uses the localization of the bundle, whereas the other one uses the localization argument.
        inner.urls(forResourcesOfType: type, subdirectory: subdirectory, languageSearchList: .inBundle)
    }
    
    @objc(URLsForResourcesWithExtension:subdirectory:localization:)
    func urls(forResourcesWithExtension type: String?, subdirectory: String?, localization: String?) -> [URL]? {
        if let localization, !localization.isEmpty {
            inner.urls(forResourcesOfType: type, subdirectory: subdirectory, languageSearchList: .localized(localization))
        } else {
            inner.urls(forResourcesOfType: type, subdirectory: subdirectory, languageSearchList: .unlocalized)
        }
    }
    
    // MARK: Path-based resources
    
    @objc(pathForResource:ofType:inDirectory:)
    class func path(forResource name: String?, ofType type: String?, inDirectory bundlePath: String) -> String? {
        // We do not (yet?) have a path based version of this API on BundleInner - simply to reduce duplication.
        if name?.isEmpty ?? true && type?.isEmpty ?? true {
            return nil
        }
        
        let bundleURL = URL(fileURLWithPath: bundlePath, isDirectory: true)
        // A path has no trailing slash, even for a directory resource
        return _url(forResource: name, withExtension: type, subdirectory: nil, in: bundleURL)?.fileSystemPath()
    }
    
    @objc(pathsForResourcesOfType:inDirectory:)
    class func paths(forResourcesOfType type: String?, inDirectory bundlePath: String) -> [String] {
        // We do not (yet?) have a path based version of this API on BundleInner - simply to reduce duplication.
        let bundleURL = URL(fileURLWithPath: bundlePath, isDirectory: true)
        // Call the inner API directly to avoid bridging the URL
        guard let urls = BundleInner.urls(forResourcesOfType: type, subdirectory: nil, at: bundleURL) else {
            return []
        }
        return urls.map {
            // A path has no trailing slash, even for a directory resource
            $0.fileSystemPath()
        }
    }
    
    @objc(pathForResource:ofType:)
    func path(forResource name: String?, ofType type: String?) -> String? {
        if isSubclassInstance {
            // A subclass can override the URL method
            return url(forResource: name, withExtension: type)?.path
        }
        // n.b. do not call the localized API here - see below
        return _path(forResource: name, ofType: type, inDirectory: nil)
    }
    
    @objc(pathForResource:ofType:inDirectory:)
    func path(forResource name: String?, ofType ext: String?, inDirectory subpath: String?) -> String? {
        if isSubclassInstance {
            // A subclass can override the URL method
            return url(forResource: name, withExtension: ext, subdirectory: subpath)?.path
        }
        return _path(forResource: name, ofType: ext, inDirectory: subpath)
    }
    
    /// Non-ObjC funnel point to avoid multiple bridges between ObjC and Swift.
    @nonobjc
    func _path(forResource name: String?, ofType ext: String?, inDirectory subpath: String?) -> String? {
        // Use a path-specialized lookup function, avoiding cost of converting to a URL and back. We only do this for the most common path lookup API, just to avoid duplicating more code.
        
        // It would be tempting to merge this with `path(forResource:withExtension:subdirectory:localization)`, but they actually have different behaviors. This version specifically asks for "no localization", which is (unfortunately) different than "empty localization list", or nil.
        if name?.isEmpty ?? true && ext?.isEmpty ?? true {
            return nil
        }

        if let name, !name.isEmpty {
            return inner.path(forResource: name, withExtension: ext, subdirectory: subpath, languageSearchList: .inBundle)
        } else if let ext {
            // The historical behavior of this API is that a nil or empty name means return the first value from the 'all types' of that resource type, or nil if that result is empty (nothing of that type).
            return inner.paths(forResourcesOfType: ext, subdirectory: subpath, languageSearchList: .inBundle).first
        } else {
            // nil name, nil type -> nil result
            return nil
        }
    }
    
    @objc(pathForResource:ofType:inDirectory:forLocalization:)
    func path(forResource name: String?, ofType ext: String?, inDirectory subpath: String?, forLocalization localizationName: String?) -> String? {
        if isSubclassInstance {
            // A subclass can override the URL method
            return url(forResource: name, withExtension: ext, subdirectory: subpath, localization: localizationName)?.path
        }

        // Use a path-specialized lookup function, avoiding cost of converting to a URL and back. We only do this for the most common path lookup API, just to avoid duplicating more code.

        // Traditionally, the Foundation NSBundle API will return nil for an empty/nil name and an empty/nil type. The CF API would just return the first in the list of all files, if possible.
        // This implementation will follow the NSBundle implementation of returning nil in that case. The CF API will take a fallback path to remain compatible, by using the `paths(forResourcesOfType:)` API and taking the first result.
        if name?.isEmpty ?? true && ext?.isEmpty ?? true {
            return nil
        }

        if let name, !name.isEmpty {
            if let localizationName, !localizationName.isEmpty {
                return inner.path(forResource: name, withExtension: ext, subdirectory: subpath, languageSearchList: .localized(localizationName))
            } else {
                return inner.path(forResource: name, withExtension: ext, subdirectory: subpath, languageSearchList: .unlocalized)
            }
        } else if let ext {
            // The historical behavior of this API is that a nil or empty name means return the first value from the 'all types' of that resource type, or nil if that result is empty (nothing of that type).
            if let localizationName, !localizationName.isEmpty {
                return inner.paths(forResourcesOfType: ext, subdirectory: subpath, languageSearchList: .localized(localizationName)).first
            } else {
                return inner.paths(forResourcesOfType: ext, subdirectory: subpath, languageSearchList: .unlocalized).first
            }
        } else {
            // nil name, nil type -> nil result
            return nil
        }
    }
    
    @objc(pathsForResourcesOfType:inDirectory:)
    func paths(forResourcesOfType ext: String?, inDirectory subpath: String?) -> [String] {
        // It would be tempting to merge this with `url(forResource:withExtension:subdirectory:localization)`, but they actually have different behaviors. This version uses the localization of the bundle, whereas the other one uses the localization argument.
        inner.paths(forResourcesOfType: ext, subdirectory: subpath, languageSearchList: .inBundle)
    }
    
    @objc(pathsForResourcesOfType:inDirectory:forLocalization:)
    func paths(forResourcesOfType type: String?, inDirectory subdirectory: String?, forLocalization localization: String?) -> [String] {
        if let localization, !localization.isEmpty {
            inner.paths(forResourcesOfType: type, subdirectory: subdirectory, languageSearchList: .localized(localization))
        } else {
            inner.paths(forResourcesOfType: type, subdirectory: subdirectory, languageSearchList: .unlocalized)
        }
    }
    
    // MARK: - Localized Strings
    
    @objc(localizedStringForKey:value:table:)
    func localizedString(forKey key: String, value: String?, table: String?) -> String {
        // This calls the single-localization version, which means it does not perform bundle matching on the argument.
        inner.localizedString(forKey: key, defaultValue: value, tableName: table, localization: nil)
    }
    
#if !targetEnvironment(exclaveKit)
    // ExclaveKit has no attributed strings
    @objc(localizedAttributedStringForKey:value:table:)
    func __localizedAttributedString(forKey key: String, value: String?, table: String?) -> NSAttributedString {
        if isSubclassInstance {
            // A subclass can override the method with a localization
            return __localizedAttributedString(forKey: key, value: value, table: table, localization: nil)
        }
        return inner.localizedAttributedString(forKey: key, defaultValue: value, tableName: table, localization: nil)
    }
#endif
    
    @objc(localizedStringForKey:value:table:localizations:)
    func __localizedString(forKey key: String, value: String?, table: String?, localizations: [String]) -> String {
        inner.localizedString(forKey: key, defaultValue: value, tableName: table, localizations: localizations)
    }
    
    @objc(bundleIdentifier)
    var bundleIdentifier: String? {
        if isSubclassInstance {
            // A subclass can override the Info.plist contents
            return infoDictionary?[kCFBundleIdentifierKey as String] as? String
        }
        return inner.bundleIdentifier
    }
    
    // MARK: - Info Dict
    
    
    @objc(objectForInfoDictionaryKey:)
    func object(forInfoDictionaryKey key: String) -> Any? {
        if isSubclassInstance {
            // A subclass can override the Info.plist contents, localized or not
            return localizedInfoDictionary?[key] ?? infoDictionary?[key]
        }
        return inner.object(forInfoDictionaryKey: key)
    }
    
    // MARK: -
    
    @objc(classNamed:)
    func classNamed(_ className: String) -> AnyClass? {
        let _ = load()
        let result: AnyClass? = NSClassFromString(className)
        guard let result else {
            return nil
        }
        
        if Self.bundleForClass(result) == self {
            return result
        } else {
            return nil
        }
    }
    
    @objc(principalClass)
    var principalClass: AnyClass? {
        let _ = load()
        return inner.principalClass
    }
    
    // MARK: - Preferred Localizations
    
    @objc(preferredLocalizations)
    var preferredLocalizations: [String] {
        // a subset of this bundle's localizations, re-ordered into the preferred order for this process's current execution environment; the main bundle's preferred localizations indicate the language (of text) the user is most likely seeing in the UI
        // A subclass can override the list of localizations
        Self.preferredLocalizations(from: isSubclassInstance ? localizations : inner.bundleLocalizations)
    }
    
    @objc(localizations)
    var localizations: [String] {
        inner.bundleLocalizations
    }
    
    @objc(developmentLocalization)
    var developmentLocalization: String? {
        inner.developmentRegion
    }
    
    @objc(preferredLocalizationsFromArray:)
    class func preferredLocalizations(from localizationsArray: [String]) -> [String] {
        BundleLocale.preferredLocalizations(from: localizationsArray)
    }
    
    @objc(preferredLocalizationsFromArray:forPreferences:)
    class func preferredLocalizations(from localizationsArray: [String], forPreferences prefs: [String]?) -> [String] {
        BundleLocale.localizationsForPreferences(localizationsArray, preferredLocalizations: prefs)
    }
        
    // MARK: -
    
    @objc(executableArchitectures)
    var executableArchitectures: [NSNumber]? {
        guard let archs = inner.executableArchitectures else {
            return nil
        }
        
        return archs.map { NSNumber(value: $0) }
    }
    
}

// MARK: - NSLocalizedStringExtension

@objc(NSLocalizedStringExtension) @implementation
extension Bundle {
    @objc(localizedStringForKey:value:table:localization:)
    func localizedString(forKey key: String, value: String?, table: String?, localization: String?) -> String {
        inner.localizedString(forKey: key, defaultValue: value, tableName: table, localization: localization)
    }
    
    @objc(localizedStringsForTable:localization:)
    func localizedStrings(forTable table: String?, localization: String?) -> [String : String] {
        inner.localizedStrings(forTable: table, localization: localization)
    }
    
#if !targetEnvironment(exclaveKit)
    // ExclaveKit has no attributed strings
    @objc(localizedAttributedStringForKey:value:table:localization:)
    func __localizedAttributedString(forKey key: String, value: String?, table: String?, localization: String?) -> NSAttributedString {
        inner.localizedAttributedString(forKey: key, defaultValue: value, tableName: table, localization: localization)
    }
#endif
    
    @objc(_localizedStringsForKeys:forAllLocalizationsOfTable:)
    func _localizedStrings(forKeys keys: Set<String>, forAllLocalizationsOfTable table: String?) -> [String : [String : String]] {
        inner.localizedStrings(forKeys: keys, forAllLocalizationsOfTable: table)
    }
    
    @objc(_localizedStringsForKeys:forAllLocalizationsOfTable:inBundleWithURL:)
    class func _localizedStrings(forKeys keys: Set<String>, forAllLocalizationsOfTable tableName: String?, inBundleWith url: URL) -> [String : [String : String]] {
        _localizedStrings(forKeys: keys, forAllLocalizationsOfTable: tableName, inBundleWith: url, options: [])
    }
}

#if !targetEnvironment(exclaveKit)
// ExclaveKit does not have Locale.Language.minimalIdentifier
extension Bundle {
    /// Look up a localized string given a list of available languages.
    /// - Parameters:
    ///   - key: The key for the localized string to retrieve.
    ///   - value: A default value to return if a localized string for ``key`` cannot be found.
    ///   - tableName: The name of the strings file to search. If `nil`, the method uses tables in `Localizable.strings`.
    ///   - localizations: An array of `Locale.Language` corresponding to available localizations. Bundle compares the array against its available localizations, and uses the best result to retrieve the localized string. If empty, we treat it as no localization is available, and may return a fallback.
    /// - Returns: A localized version of the string designated by ``key`` in table ``tableName``.
    @available(macOS 15.4, iOS 18.4, tvOS 18.4, watchOS 11.4, visionOS 2.4, *)
    public func localizedString(forKey key: String, value: String?, table tableName: String?, localizations: [Locale.Language]) -> String {
        let localizationStrings = localizations.map {
            $0.minimalIdentifier
        }

        guard _foundation_swift_cfbundle_enabled() else {
            return __localizedString(forKey: key, value: value, table: tableName, localizations: localizationStrings)
        }
        return inner.localizedString(forKey: key, defaultValue: value, tableName: tableName, localizations: localizationStrings)
    }
}
#endif

// MARK: - Swift-only helpers

@nonobjc
extension Bundle {
    /// Whether this object is an instance of a subclass of `NSBundle`. Some `NSBundle` methods call other `NSBundle` methods that a subclass can override. For a subclass, those methods call through the object, so that the overrides are used. For `NSBundle` itself, they read the inner bundle directly, which is faster.
    internal var isSubclassInstance: Bool {
        type(of: self) != Bundle.self
    }

    internal var inner: BundleInner {
        // Work around a modularization issue - _ForSwiftFoundation._NSBundleWrapper vs Foundation._NSBundleWrapper
        return unsafeBitCast(_reserved(), to: _NSBundleWrapper.self).inner
    }

    internal func _setInner(_ inner: BundleInner) {
        // Work around a modularization issue - _ForSwiftFoundation._NSBundleWrapper vs Foundation._NSBundleWrapper
        _setReserved(unsafeBitCast(_NSBundleWrapper(inner: inner), to: _ForSwiftFoundation._NSBundleWrapper.self))
#if os(macOS) && !targetEnvironment(exclaveKit)
        // See commentary around the setOuter function for why this is only used on macOS.
        inner.setOuter(self)
#endif
    }

#if os(macOS) && !targetEnvironment(exclaveKit)
    internal func handleDynamicRegistration() {
        inner.handleDynamicRegistration()
    }
#endif
    
    convenience init(inner: BundleInner) {
        self.init()
        _setInner(inner)
    }
}

// MARK: - Inits

@objc
extension Bundle {
    /// Note: returns main bundle if the class is not found for some reason.
    @objc(bundleForClass:)
    class func bundleForClass(_ aClass: AnyClass?) -> Bundle {
        let result = BundleCache.cache.bundle(for: aClass)
        guard let result else {
            return .main
        }
        
        return result
    }
    
    @nonobjc
    class func _bundle(url: URL, mode: BundleInner.Mode = .normal) -> Bundle? {
        return try? BundleCache.cache.bundle(at: url.fileSystemPath(), mode: mode, options: [], filteredInfoKeyPaths: nil)
    }

    @nonobjc
    class func _bundle(path: String, mode: BundleInner.Mode = .normal) -> Bundle? {
        return try? BundleCache.cache.bundle(at: path, mode: mode, options: [], filteredInfoKeyPaths: nil)
    }
}

// MARK: - Testing Utilities

extension Bundle {
    internal var _version: BundleVersion {
        inner.version
    }
}

@objc(_NSBundleInfoDictionary)
internal class _NSBundleInfoDictionary : NSMutableDictionary, @unchecked Sendable {
    let storage: BundleInfoDictionaryStorage
    
    // MARK: -
    
    init(infoDictionary: [String : any Sendable]) {
        storage = BundleInfoDictionaryStorage(infoDictionary: infoDictionary)
        super.init()
    }
        
    required init(dictionaryLiteral elements: (AnyHashable, Any) ...) {
        fatalError("initializer should not be called")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    required override init() {
        storage = BundleInfoDictionaryStorage()
        super.init()
    }
    
    override init(capacity numItems: Int) {
        storage = BundleInfoDictionaryStorage()
        super.init()
    }

    override var count: Int {
        storage.count
    }
    
    override func object(forKey aKey: Any) -> Any? {
        guard let k = aKey as? String else {
            return nil
        }
        return storage.bridgedValue(forKey: k)
    }
    
    // Better lookup for String keys from Swift
    subscript(key: String) -> Any? {
        storage[key]
    }

    override func keyEnumerator() -> NSEnumerator {
        _NSBundleInfoDictionaryEnumerator(info: storage.info)
    }
    
    // MARK: - Properties
    
    var info: [String : any Sendable] { storage.info }
    var bundleIdentifier: String? { storage.bundleIdentifier }
    var factories: [String : any Sendable]? { storage.factories }
    var plugInDynamicRegistration: String? { storage.plugInDynamicRegistration }
    var plugInDynamicRegisterFunction: String? { storage.plugInDynamicRegisterFunction }
    var plugInTypes: [String : any Sendable]? { storage.plugInTypes }
    var developmentRegion: String? { storage.developmentRegion }
    var localizations: [String]? { storage.localizations }
    var useAppleLocalizations: Bool? { storage.useAppleLocalizations }
    var executable: String? { storage.executable }
    var nsExecutable: String? { storage.nsExecutable }
    var numericVersion: UInt32? { storage.numericVersion }
    var shortVersionString: String? { storage.shortVersionString }
    var principalClass: String? { storage.principalClass }
    var allowMixedLocalizations: Bool? { storage.allowMixedLocalizations }
    var followParentLocalization: Bool? { storage.followParentLocalization }
    var nsExtension: (any Sendable)? { storage.nsExtension }

    // MARK: - Mutation
    
    @inline(__always)
    private func _unsafeAssumeSendable(_ obj: Any) -> any Sendable {
        @inline(__always)
        func _unsafeCast<T, U>(_ t: T) -> U {
            t as! U
        }

        return _unsafeCast(obj)
    }
    
    override func setObject(_ anObject: Any, forKey aKey: any NSCopying) {
        if let k = aKey as? String {
            // There is no choice here but to assume that the value is sendable. Mutating this dictionary was already wildly unsafe, but we have to allow it for compatibility purposes.
            storage.setValue(_unsafeAssumeSendable(anObject), forKey: k)
        }
    }
    
    override func removeObject(forKey aKey: Any) {
        if let k = aKey as? String {
            storage.removeValue(forKey: k)
        }
    }
}

private class _NSBundleInfoDictionaryEnumerator : NSEnumerator {
    var info: [String : any Sendable]
    var idx: [String : any Sendable].Index
    
    init(info: [String : any Sendable]) {
        self.info = info
        idx = info.startIndex
        super.init()
    }
    
    override func nextObject() -> Any? {
        if idx != info.endIndex {
            let result = info[idx].key
            idx = info.index(after: idx)
            return result
        }
        
        return nil
    }
}

/// Holds a Swift inner bundle inside of an NSObject subclass, so that NSBundle can access it.
@objc class _NSBundleWrapper : NSObject {
    var inner: BundleInner
    init(inner: BundleInner) {
        self.inner = inner
    }
}

#endif // FOUNDATION_FRAMEWORK
