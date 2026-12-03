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

#if canImport(Android)
@preconcurrency import Android
#elseif canImport(Glibc)
@preconcurrency import Glibc
#elseif canImport(Musl)
@preconcurrency import Musl
#endif

#if os(Windows)
internal import WinSDK
#endif

#if os(Linux) || os(FreeBSD) || os(OpenBSD) || os(Android)
internal import _FoundationCShims
#endif

#if FOUNDATION_FRAMEWORK
internal import _ForSwiftFoundation
internal import MachO_Private.dyld
import CoreFoundation
internal import CoreFoundation_Private.CFString
#endif
#if canImport(os)
internal import os
#endif
internal import Synchronization
#if targetEnvironment(exclaveKit)
// On ExclaveKit, the non-variadic open function is SPI
@_spi(ENABLE_EXCLAVE_STORAGE) import C
#endif

#if canImport(os)
internal let bundleMainLog: OSLog = {
    OSLog(subsystem: "com.apple.CFBundle", category: "main")
}()
#endif

#if FOUNDATION_FRAMEWORK
private struct _BundleClassWrapper : Hashable, Sendable {
    static func == (lhs: _BundleClassWrapper, rhs: _BundleClassWrapper) -> Bool {
        lhs.cls == rhs.cls
    }
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(unsafeBitCast(cls, to: OpaquePointer.self))
    }
    
    let cls: AnyClass
    
    init(cls: AnyClass) {
        self.cls = cls
    }
}
#endif

struct BundleCache : Sendable, ~Copyable {
    
    private let lock: Mutex<State>
    /// The main bundle after it is created, so that `main` can return it without the cache lock.
    ///
    /// We go through this extra effort since getting the main bundle is an extremely common API call.
    ///
    /// It is written only with the cache lock held, so it always agrees with `State`. It does not retain the bundle, because the cache keeps a strong reference to each bundle that was ever the main bundle: `State` holds the current one, and `State.setMain` moves the old one into `loadedBundles`.
    private let singletonMain: Atomic<Unmanaged<Bundle>?>
    private let compatibilityIdentifierLock: Mutex<CompatibilityIdentifierState>
    private let languagesLock: Mutex<LanguagesState>
    
    fileprivate init() {
        lock = Mutex(State())
        singletonMain = Atomic(nil)
        languagesLock = Mutex(LanguagesState())
        compatibilityIdentifierLock = Mutex(CompatibilityIdentifierState())
    }
    
    /// Access the global cache for `Bundle` instances.
    static let cache = BundleCache()
    
    // MARK: -
    
    struct State : Sendable {
        // MARK: - Main Bundle
        
        /// The main bundle.
        ///
        /// Outer nil is if we have calculated the value. Inner nil is if the main bundle is nil for some reason (e.g., cannot read the directory it is in).
        private var mainBundle: Bundle?? {
            didSet {
                // Lookups by path run often, and resolving symlinks reads the file system, so do it once here.
                if let mainBundle, let mainBundle {
                    let resolved = mainBundle.inner.path.resolvingSymlinksInPath.bundleNormalized(skipCryptexNormalization: false)
                    mainBundleResolvedPath = resolved == mainBundle.inner.path ? nil : resolved
                } else {
                    mainBundleResolvedPath = nil
                }
            }
        }

        /// The path of the main bundle with symlinks resolved, in the form used as a key in the tables, if it differs from the path the main bundle was created with.
        ///
        /// The process path keeps a `/private` prefix, and resolving symlinks takes it off, so the same directory has two spellings.
        private var mainBundleResolvedPath: String?

        /// Whether `normalizedPath` is the path of the main bundle. With `includingResolvedSpelling`, the main bundle's path with symlinks resolved counts too, so a lookup that resolves symlinks (NSBundle) finds the main bundle by any path to its directory. A lookup that does not resolve symlinks (CFBundle) needs the same spelling.
        ///
        /// TODO: This keeps the legacy difference, where `CFBundleCreate` returns a separate bundle for the other spelling of the main bundle's path and NSBundle returns the main bundle. Consider unifying the `CFBundleCreate` behavior with NSBundle, so that both return the main bundle.
        private func isMainBundlePath(_ normalizedPath: String, includingResolvedSpelling: Bool) -> Bool {
            guard let mainBundle, let mainBundle else {
                return false
            }
            return mainBundle.inner.path == normalizedPath || (includingResolvedSpelling && mainBundleResolvedPath == normalizedPath)
        }

        /// The main bundle, if it was created. Unlike `main()`, this does not create it.
        var existingMain: Bundle? {
            mainBundle.flatMap { $0 }
        }

        mutating func main() -> Bundle? {
            if let mainBundle {
                return mainBundle
            }
            
            // Create the main bundle
#if targetEnvironment(exclaveKit)
            // Platform.getFullExecutablePath() is not available on ExclaveKit.
            let executablePath: String? = String(cString: _CFProcessPath())
#else
            // Not standardized: the path keeps the spelling that CoreFoundation uses, including a /private prefix
            let executablePath = Platform.getFullExecutablePath(standardized: false)
#endif
            guard let givenPath = executablePath, !givenPath.isEmpty else {
                return fallbackMain(executableURL: nil, reason: "Unable to determine executable path")
            }

            // The executable path can be relative, for example when it comes from the CFProcessPath environment variable.
            let path = BundleCache.absolutePath(givenPath)

            let mainURL = URL(filePath: path, directoryHint: .notDirectory)

            guard let bundlePath = path.bundlePathForExecutablePath else {
                return fallbackMain(executableURL: mainURL, reason: "Unable to create main bundle URL from \(path)")
            }
            
            do {
                let main = try bundle(at: bundlePath, mode: .main(executableURL: mainURL), options: [])
                mainBundle = main
                return main
            } catch {
                return fallbackMain(executableURL: mainURL, reason: "Unable to create main bundle at \(bundlePath): \(error)")
            }
        }

        /// Creates a main bundle at `/` when the real one cannot be created. `Bundle.main` cannot be nil, and `/` always exists and has no Info.plist, so the fallback has no identifier, no Info.plist values and no resources.
        private mutating func fallbackMain(executableURL: URL?, reason: String) -> Bundle? {
#if canImport(os)
            Logger(bundleMainLog).error("Unable to load main bundle: \(reason, privacy: .public). Using a fallback main bundle at /")
#endif
            let fallbackURL = executableURL ?? URL(filePath: "/", directoryHint: .isDirectory)
            do {
                let main = try bundle(at: "/", mode: .main(executableURL: fallbackURL), options: [])
                if executableURL == nil {
                    // Otherwise the executable lookup would name the executable after the bundle directory, and find / itself
                    main.inner.setHasNoExecutable()
                }
                mainBundle = main
                return main
            } catch {
#if canImport(os)
                Logger(bundleMainLog).error("Unable to create the fallback main bundle: \(String(describing: error), privacy: .public)")
#endif
                mainBundle = .some(nil)
                return nil
            }
        }
        
#if FOUNDATION_FRAMEWORK
#if os(macOS) && !targetEnvironment(exclaveKit)
        mutating func setMain(_ bundle: Bundle) {
            if Logger(bundleLoadingLog).isEnabled(type: .debug) {
                let previousPath = if let mainBundle, let mainBundle {
                    mainBundle.inner.path
                } else {
                    "<no main bundle set>"
                }
                let newPath = bundle.inner.path
                
#if canImport(os)
                Logger(bundleLoadingLog).debug("Previous main bundle was \(previousPath, privacy: .public) - new main bundle is \(newPath, privacy: .public)")
#endif
            }

            // _CFBundleSetMainBundle + _NSSetMainBundle
            if !loadedBundles.contains(bundle) {
                return
            }
            
            if let mainBundle, let mainBundle {
                // what to do with the old main bundle?  a good question....
                // move it to be a loaded bundle, for now...
                loadedBundles.insert(mainBundle)
            }

            // The new main bundle is no longer a dynamically loaded bundle. `_NSSetMainBundle` removed it from the dynamic table and did not add it to any other, so it is not in `allFrameworks`. `allBundles` and `loadedBundles` still include it as the main bundle.
            loadedBundles.remove(bundle)
            mainBundle = bundle

            // Replacing the main bundle changes the localization state of the whole process.
            
            // The order of the next three steps matters, because each one feeds the one after it.

            // 1. CFPreferences asks which bundle is main to decide what "the current application" means. Without this, an XPC service that adopts its host's bundle keeps reading and writing the service's own preferences domain.
            BundleCache.cache.setMainBundleIdentifier(bundle.inner.bundleIdentifier)
            // The compatibility checks compare the identifier and the short version as a pair, so both must come from the new main bundle.
            BundleCache.cache.setMainBundleShortVersion(bundle.inner.shortVersion)
            BundleCache.cache.setMainBundleResourcesDirectoryURL(bundle.inner.resourcesDirectoryURL)

            // 2. `AppleLanguages` is one of those preferences, so the cached copy was read under the old identity and has to be dropped.
            BundleCache.cache.resetBundleUserLanguages()

            // 3. The language search list that other bundles follow comes from the new main bundle and those user languages. It is not stored anywhere: `BundleLocale.preferredLanguages` asks the main bundle for it when it is needed.

            // Deliberately not updated: `allowMixedLocalizations` and `followParentLocalization`. We do not need these for "setMain" callers, so we can keep them outside the mutable state.
        }
#endif
#endif
        
        // MARK: - List of Bundles
        /// Every bundle added to the tables, in the order they were added. This is the answer to `CFBundleGetAllBundles`, after the main bundle.
        private var allBundles: [Bundle] = []

        /// The bundles in the tables in the order they were added, for `CFBundleGetAllBundles`.
        func bundlesInCreationOrder() -> [Bundle] {
            allBundles
        }
        
        // MARK: - Bundles by Path and Identifier

        private var bundlesByPath: [String : Bundle] = [:]
        
        // Maps identifiers to a list of bundles, sorted by version number. It is possible to have more than one bundle with the same identifier.
        private var bundlesByBundleIdentifier: [String : [Bundle]] = [:]
        
#if FOUNDATION_FRAMEWORK && os(macOS) && !targetEnvironment(exclaveKit)
        // Bundles which require dynamic registration to be called at the next opportunity, outside of the lock.
        // Dynamic registration is only supported on macOS, and disabled for apps linked on macOS 15.5 or later
        private var bundlesWhichRequireDynamicRegistration = Set<Bundle>()
#endif
        
        // MARK: - Bundles for allBundles, allFrameworks
        
        enum BundleType {
            case staticBundle // the statically linked bundle, mainBundle
            case dynamicBundle // dynamically loaded bundle
            case staticFramework // statically linked framework
            case dynamicFramework // dynamically loaded framework
        }

        // It's important to understand that bundles can be in more than one of these sets. When a bundle is loaded it may start as loadedBundle, but then if we find an ObjC class in it later, it is also added to loadedFrameworks.
        
        private var staticFrameworks = Set<Bundle>()
        private var loadedBundles = Set<Bundle>()
        private var loadedFrameworks = Set<Bundle>()
        
        func mainAndLoadedBundles() -> [Bundle] {
            // This is:
            //  main bundle + all objects from loadedBundles

            // Do not call the main function and create the main bundle here
            if let main = mainBundle, let main {
                var result = Set<Bundle>()
                result.insert(main)
                result.formUnion(loadedBundles)
                return Array(result)
            } else {
                return Array(loadedBundles)
            }
        }
        
        func allFrameworks() -> [Bundle] {
            // This is:
            //  all objects from staticFrameworks + all objects from loadedFrameworks - (all objects from loadedBundles)
            
            var result = Set<Bundle>()
            result.formUnion(staticFrameworks)
            result.formUnion(loadedFrameworks)
            for bundle in loadedBundles {
                result.remove(bundle)
            }
            
            return Array(result)
        }
        
        func allLoadedBundles() -> [Bundle] {
            // This is a combination of the result of allBundles and allFrameworks
            //  main bundle + all objects from loadedBundles + all objects from staticFrameworks + all objects from loadedFrameworks
            
            var result = Set<Bundle>()
            // Do not call the main function and create the main bundle here
            if let main = mainBundle, let main {
                result.insert(main)
            }
            result.formUnion(loadedBundles)
            result.formUnion(staticFrameworks)
            result.formUnion(loadedFrameworks)
            
            return Array(result)
        }
        
        // MARK: -
        
#if FOUNDATION_FRAMEWORK && os(macOS) && !targetEnvironment(exclaveKit)
        // Dynamic registration is only supported on macOS, and disabled for apps linked on macOS 15.5 or later
        mutating func dynamicRegistrationBundles() -> Set<Bundle> {
            let result = bundlesWhichRequireDynamicRegistration
            bundlesWhichRequireDynamicRegistration = Set<Bundle>()
            return result
        }
#endif
        
        // Instead of calling this function from outside the state, use the bundle creation API, which checks the cache.
        private func bundle(for path: String) -> Bundle? {
            /*
             If you're curious why this doesn't consult the main bundle path, consider the case where you have a directory structure like this:

             /S/L/F/Foo.framework/Foo
             /S/L/F/Foo.framework/food      (a daemon for the Foo framework)

             And the main executable is 'food'.

             This flat structure can happen on iOS, with its more common version 3 bundles. In this scenario, there are theoretically two different bundles that could be returned: one for the framework, one for the daemon. They have the same path but different bundle identifiers.

             Since the main bundle is not part of the bundle tables, we can support this scenario by having this data structure hold the bundle for path "/S/L/F/Foo.framework/Foo" and hold the main bundle separately for path "/S/L/F/Foo.framework/food".
             */
            bundlesByPath[path]
        }
        
        /// The bundles in the path table. The main bundle is not in it.
        fileprivate var bundlesInPathTable: [Bundle] {
            Array(bundlesByPath.values)
        }

        // Helper to access `bundlesByBundleIdentifier`
        fileprivate func bestBundle(forIdentifier identifier: String) -> Bundle? {
            // Note that this array is maintained in descending order by version number
            guard let list = bundlesByBundleIdentifier[identifier] else {
                return nil
            }
            
            // First check for loaded bundles so we will always prefer a loaded to an unloaded bundle
            for bundle in list {
                if bundle.inner.isLoaded {
                    return bundle
                }
            }
            
            // If no loaded bundle, simply take the first item in the array, i.e. the one with the latest version number. If the array is empty for some reason, also return nil.
            return list.first
        }
        
        /// The bundle for `identifier` among the bundles that already exist, including the main bundle if it has been created. This does not create any bundles.
        fileprivate func existingBundle(forIdentifier identifier: String) -> Bundle? {
            // First check the main bundle, as this is a common path
            // Read the identifier from the inner bundle while under a lock
            if let mainBundle, let mainBundleID = mainBundle?.inner.bundleIdentifier, identifier == mainBundleID {
                return mainBundle
            }

            return bestBundle(forIdentifier: identifier)
        }

        // _CFBundleAddToTablesLocked
        private mutating func addBundle(_ bundle: Bundle, bundleType: BundleType) {
#if FOUNDATION_FRAMEWORK
            allBundles.append(bundle)
#endif
            
#if FOUNDATION_FRAMEWORK
            addPlugInFactories(of: bundle)
#endif

            // Add to the table that maps paths to bundles
            bundlesByPath[bundle.inner.path] = bundle
            
            // If identifier is nil, we simply don't add it to the lookup by identifier.
            if let identifier = bundle.inner.bundleIdentifier {
                if var list = bundlesByBundleIdentifier[identifier] {
                    list.append(bundle)
                    list = list.sorted(by: { a, b in
                        // return true if a should be before b
                        // the list is in descending order, so if a has a higher version number, it should be first
                        a.inner.versionNumber >= b.inner.versionNumber
                    })
                    bundlesByBundleIdentifier[identifier] = list
                    
                    // We've encountered a bundle with this ID already.
                    // Output some additional info here. It may not be an error (adding a newer version of a bundle is supported), so use os_log_debug.
#if canImport(os) && FOUNDATION_FRAMEWORK
                    Logger(plugInLog).debug("More than one bundle with the same identifier has been added: \(list.map({ $0.inner.bundleIdentifier ?? "<unknown id>" }), privacy: .public)")
#endif
                } else {
                    bundlesByBundleIdentifier[identifier] = [bundle]
                }
            }
            
            // Add to the type tables
            switch bundleType {
            case .dynamicBundle:
                loadedBundles.insert(bundle)
            case .dynamicFramework, .staticBundle:
                loadedFrameworks.insert(bundle)
            case .staticFramework:
                staticFrameworks.insert(bundle)
            }
        }
                
#if FOUNDATION_FRAMEWORK
        // MARK: - Plug Ins
        
        /// Makes the factory and type IDs in the Info.plist of `bundle` find `bundle`. The main bundle is not in the other tables, but its factories must still be found.
        private mutating func addPlugInFactories(of bundle: Bundle) {
            // A bundle that lost a duplicate factory check is not a plug-in, and must not take the factory IDs from the bundle that has them
            if bundle.inner.isPlugIn, let plugIns = bundle.inner.plugIns {
                for factory in plugIns.factories.keys {
                    bundlesByFactoryID[factory] = bundle
                }

                for type in plugIns.types.keys {
                    addBundle(bundle, forType: type)
                }
            }
        }

        private struct UnbundledFactoryFunction {
            var function: CFPlugInFactoryFunction
            var enabled = true
            var types: [PlugInTypeID] = []
        }
        
        private var unbundledFactories: [PlugInFactoryID : UnbundledFactoryFunction] = [:]
        private var plugInsToUnload: Set<BundleInner> = []
        private var bundlesByFactoryID: [PlugInFactoryID : Bundle] = [:]
        /// The bundles that have factories for a type, in the order they registered them. More than one bundle can provide factories for the same type, and a search by type finds the factories of all of them.
        private var bundlesByTypeID: [PlugInTypeID : [Bundle]] = [:]

        private mutating func addBundle(_ bundle: Bundle, forType type: PlugInTypeID) {
            if !(bundlesByTypeID[type]?.contains { $0 === bundle } ?? false) {
                bundlesByTypeID[type, default: []].append(bundle)
            }
        }

        // CFPlugInFindFactoriesForPlugInType
        func findFactories(forType type: PlugInTypeID, inBundle bundle: Bundle?) -> [PlugInFactoryID]? {
            var result: [PlugInFactoryID] = []

            for foundBundle in bundlesByTypeID[type] ?? [] {
                // With no bundle specified, every bundle that has factories for the type contributes
                if bundle == nil || foundBundle === bundle {
                    result.append(contentsOf: foundBundle.inner.findFactoriesForPlugInType(type) ?? [])
                }
            }
            
            // Search the unbundled factories
            for (factoryID, function) in unbundledFactories {
                if function.types.contains(type) {
                    result.append(factoryID)
                }
            }
            
            // The CF API this replaces was nullable, so we preserve that behavior here
            if result.isEmpty {
                return nil
            } else {
                return result
            }
        }
        
        // CFPlugInRegisterFactoryFunction
        mutating func registerFactoryFunction(factoryID: PlugInFactoryID, function: CFPlugInFactoryFunction) {
            if let bundle = bundlesByFactoryID[factoryID] {
                bundle.inner.registerFactoryFunction(factoryID: factoryID, function: function)
            } else {
                let unbundled = UnbundledFactoryFunction(function: function)
                
                // Existing CF code simply replaces the factory if it already existed
                // This is unassociated with a particular bundle instance.
                unbundledFactories[factoryID] = unbundled
            }
        }
                
        // CFPlugInUnregisterFactory
        mutating func unregisterFactory(factoryID: PlugInFactoryID) {
            if let bundle = bundlesByFactoryID[factoryID] {
                bundle.inner.unregisterFactory(factoryID: factoryID)
                
                // note: This does not remove the bundle from our list - it simply disables it
            } else {
                unbundledFactories[factoryID]?.enabled = false
            }
        }
        
        // _CFPlugInRegisterPlugInTypeLocked
        // CFPlugInRegisterPlugInType
        // CFPlugInRegisterFactoryFunctionByName
        mutating func registerFactoryFunction(factoryID: PlugInFactoryID, bundle: Bundle, name: String) {
            bundle.inner.registerFactoryFunction(factoryID: factoryID, name: name)
            // The factory may not be in the bundle's Info.plist, so record it here too, or it cannot be found by ID
            bundlesByFactoryID[factoryID] = bundle
        }

        mutating func registerPlugInType(factoryID: PlugInFactoryID, typeID: PlugInTypeID) {
            if let bundle = bundlesByFactoryID[factoryID] {
                bundle.inner.registerPlugInType(factoryID: factoryID, typeID: typeID)
                // The type may not be in the bundle's Info.plist, so record it here too, or searches by type cannot find it
                addBundle(bundle, forType: typeID)
            } else if let unbundled = unbundledFactories[factoryID] {
                var new = unbundled
                new.types.append(typeID)
                unbundledFactories[factoryID] = new
            } else {
#if canImport(os)
                Logger(plugInLog).error("RegisterPlugInType: No factory registered for \(factoryID, privacy: .public)")
#endif
                return
            }
                        
#if canImport(os)
            Logger(plugInLog).debug("Type \(typeID, privacy: .public) added to factory \(factoryID, privacy: .public)")
#endif
        }
        
        // CFPlugInUnregisterPlugInType
        mutating func unregisterPlugInType(factoryID: PlugInFactoryID, typeID: PlugInTypeID) {
            if let bundle = bundlesByFactoryID[factoryID] {
                bundle.inner.unregisterPlugInType(factoryID: factoryID, typeID: typeID)
                // Remove the bundle from the type's list when none of its factories can make the type any more. Other bundles keep the type.
                if bundle.inner.findFactoriesForPlugInType(typeID) == nil {
                    bundlesByTypeID[typeID]?.removeAll { $0 === bundle }
                    if bundlesByTypeID[typeID]?.isEmpty == true {
                        bundlesByTypeID.removeValue(forKey: typeID)
                    }
                }
            } else if var unbundled = unbundledFactories[factoryID] {
                // Only the type goes. The factory stays registered for its other types.
                unbundled.types.removeAll { $0 == typeID }
                unbundledFactories[factoryID] = unbundled
            }
            
#if canImport(os)
            Logger(plugInLog).debug("Type \(typeID, privacy: .public) removed from factory \(factoryID, privacy: .public)")
#endif
        }
        
        /// Uses an "inner" because it is called from BundleInner directly.
        // _CFPlugInScheduleForUnloading
        mutating func scheduleForUnloading(bundle: BundleInner) {
            plugInsToUnload.insert(bundle)
        }
        
        // _CFPlugInUnscheduleForUnloading
        mutating func unscheduleForUnloading(bundle: BundleInner) {
            plugInsToUnload.remove(bundle)
        }

        func isScheduledForUnloading(bundle: BundleInner) -> Bool {
            plugInsToUnload.contains(bundle)
        }
        
        // Returns the list of bundles to unload, outside of the lock. Once we have hit this point, there is no going back via "unschedule for unloading."
        mutating func unloadPlugIns() -> Set<BundleInner> {
            // A plug-in that is calling a factory function has a positive unload prevention count. It stays scheduled, and is unloaded the next time this is called.
            let result = plugInsToUnload.filter { !$0.isUnloadPrevented }
            plugInsToUnload.subtract(result)
            return result
        }
        
        mutating func addInstanceForFactory(factoryID: PlugInFactoryID) {
            if let bundle = bundlesByFactoryID[factoryID] {
                // Make sure we are not scheduled for unloading
                unscheduleForUnloading(bundle: bundle.inner)
                
                bundle.inner.addPlugInInstance()
            } else if let _ = unbundledFactories[factoryID] {
                // Nothing to do here, we don't bother keeping track of an instance count because there is nothing to unload
            } else {
#if canImport(os)
                Logger(plugInLog).error("AddInstanceForFactory: No factory registered for id \(factoryID)")
#endif
                return
            }
            
#if canImport(os)
            Logger(plugInLog).debug("AddInstanceForFactory: Added instance for id \(factoryID)")
#endif
        }
        
        mutating func removeInstanceForFactories<S: Sequence>(factoryIDs: S) where S.Element == PlugInFactoryID {
            for factoryID in factoryIDs {
                if let bundle = bundlesByFactoryID[factoryID] {
                    let shouldUnload = bundle.inner.removePlugInInstance()
                    
                    if shouldUnload {
                        scheduleForUnloading(bundle: bundle.inner)
                    }
                } else if let _ = unbundledFactories[factoryID] {
                    // Nothing to do here, we don't bother keeping track of an instance count because there is nothing to unload
                } else {
#if canImport(os)
                    Logger(plugInLog).error("RemoveInstanceForFactory: No factory registered for id \(factoryID)")
#endif
                    return
                }

#if canImport(os)
                Logger(plugInLog).debug("AddInstanceForFactory: Removed instance for id \(factoryID)")
#endif
            }
        }

        // CFPlugInInstanceCreate
        // Returns a closure which creates a plug in instance. Call it outside the lock.
        mutating func plugInInstanceCreator(allocator: CFAllocator?, factoryID: PlugInFactoryID, typeUUID: PlugInTypeID) -> (@Sendable () -> UnsafeMutableRawPointer?)? {
            nonisolated(unsafe) let allocator = allocator
            if let bundle = bundlesByFactoryID[factoryID] {
                // Delegate to the bundle instance, because it stores state inside of its own lock.
                return bundle.inner.plugInInstanceCreator(allocator: allocator, factoryID: factoryID, typeID: typeUUID, loadAndTryAgain: true)
            } else if let unbundled = unbundledFactories[factoryID] {
                guard unbundled.types.contains(typeUUID) else {
#if canImport(os)
                    Logger(plugInLog).error("Factory \(factoryID) does not support type \(typeUUID)")
#endif
                    return nil
                }
                
                guard unbundled.enabled else {
#if canImport(os)
                    Logger(plugInLog).error("Attempted to create instance, but factory \(factoryID) is not enabled")
#endif
                    return nil
                }
                
                // This is the call to the function, outside the lock
                let creator: @Sendable () -> UnsafeMutableRawPointer? = {
#if FOUNDATION_FRAMEWORK
                    let str = typeUUID.rawValue.uuidString
                    let cfUUID = CFUUIDCreateFromString(nil, str as CFString)
                    return unbundled.function(allocator, cfUUID)
#else
                    // There is no CFUUID to pass to the function
                    return nil
#endif
                }
                
                return creator
            } else {
#if canImport(os)
                Logger(plugInLog).error("Cannot find factory \(factoryID)")
#endif
                return nil
            }
        }
#endif // FOUNDATION_FRAMEWORK

        // MARK: - Creating Bundles
        
        /// Look for an already-created bundle for a normalized path, including the main bundle.
        private func existingBundle(forNormalizedPath normalizedPath: String, mode: BundleInner.Mode, options: BundleInner.CreateOptions, checkCache: Bool) -> Bundle? {
            // If someone creates a bundle with CFBundleCreate/Bundle() (normal mode), but it has the same path as the main bundle, return the main bundle instead.
            if mode == .normal, isMainBundlePath(normalizedPath, includingResolvedSpelling: options.contains(.resolvingSymlinks)), let mainBundle {
                // Return the existing main bundle
                return mainBundle
            }

            guard checkCache else {
                return nil
            }

            return bundle(for: normalizedPath)
        }

        /// Create a new bundle at the specified path, or return an existing one.
        ///
        /// Pass `instance` to have an already-allocated `Bundle` finished in place instead of allocating a new one. That supports subclasses of `NSBundle`. If a bundle for this path already exists, the existing one is returned and `instance` is left untouched.
        mutating func bundle(at inPath: String, mode: BundleInner.Mode, options: BundleInner.CreateOptions, filteredInfoKeyPaths: Set<InfoPlistKeyPath>? = nil, instance: Bundle? = nil) throws -> Bundle {
            let path = BundleCache.creationPath(inPath, mode: mode, instance: instance)
            let normalizedPath = try BundleCache.normalizedBundlePath(for: path, options: options)
            if let existing = try lookUpBundle(normalizedPath: normalizedPath, mode: mode, options: options, isLastLookup: !options.contains(.resolvingSymlinks)) {
                return existing
            }

            let resolvedPath = BundleCache.resolvedCreationPath(path, options: options)
            let normalizedResolvedPath = resolvedPath == path ? normalizedPath : try BundleCache.normalizedBundlePath(for: resolvedPath, options: options)
            if BundleCache.needsSecondLookup(path: path, resolvedPath: resolvedPath, options: options),
               let existing = try lookUpBundle(normalizedPath: normalizedResolvedPath, mode: mode, options: options, isLastLookup: true) {
                return existing
            }

            let prepared = try BundleCache.prepareBundle(at: resolvedPath, normalizedPath: normalizedResolvedPath, mode: mode, options: options, filteredInfoKeyPaths: filteredInfoKeyPaths)
            if prepared.unique {
                return try BundleCache.makeUniqueBundle(prepared)
            }
            return try insertBundle(prepared, instance: instance)
        }

        /// Step 1 of bundle creation, with the lock held: look in the tables for a bundle at `normalizedPath`, which comes from `BundleCache.normalizedBundlePath`. `isLastLookup` is true when no other spelling of the path will be tried, so a miss means that a new bundle has to be created.
        fileprivate func lookUpBundle(normalizedPath: String, mode: BundleInner.Mode, options: BundleInner.CreateOptions, isLastLookup: Bool) throws -> Bundle? {
            // Do we look in the cache for this path?
            let checkCache = switch mode {
            case .normal, .existingByImagePath:
                true
            case .main(_):
                // The main bundle is never taken from the tables, even if a bundle for the same path was created first. That bundle did not get the main bundle setup in `insertBundle`, such as the main executable and the identifier that CFPreferences uses for the current application.
                false
            case .unique:
                if options.contains(.uniqueIfNotCached) {
                    // If we have a cached result, then return that first.
                    true
                } else {
                    false
                }
            }

            if let existing = existingBundle(forNormalizedPath: normalizedPath, mode: mode, options: options, checkCache: checkCache) {
                return existing
            }

            guard isLastLookup else {
                return nil
            }

            // We're probably creating a new bundle after this point. The only exception is if we read the bundle identifier from disk, and it matches one we have in our tables, and that one is loaded. But, we just choose not to support that here.
            if options.contains(.failIfNotCached) {
                throw BundleInner.Error.noCachedBundle
            }

            // In the case where we are attempting to use an existing bundle if it exists (but falling back to unique), do check the main bundle. the `bundle(for:)` call above specifically avoids checking main for reasons explained in its implementation.
            if mode == .unique, options.contains(.uniqueIfNotCached), isMainBundlePath(normalizedPath, includingResolvedSpelling: options.contains(.resolvingSymlinks)), let mainBundle {
                return mainBundle
            }

            return nil
        }

        /// Step 3 of bundle creation, with the lock held: return a bundle that another thread added while the lock was released, or add the new one to the tables.
        fileprivate mutating func insertBundle(_ prepared: consuming BundleCache.PreparedBundle, instance: Bundle?) throws -> Bundle {
            // Fetch all the properties we need from prepared, then consume it.
            let normalizedPath = prepared.normalizedPath
            let mode = prepared.mode
            let options = prepared.options
            let bundleID = prepared.bundleID
            let bundleType = prepared.bundleType
            let addToTables = prepared.addToTables
            let unique = prepared.unique
            let cacheAllLocalizedStrings = prepared.cacheAllLocalizedStrings
            var state = BundleInner.State(executableURL: nil, queryTable: (consume prepared).queryTable)

            // We do not support the 'withExecutableURL' options on non-unique bundles
            precondition(!options.contains(.withExecutableURLIfMightBeBundle))
            precondition(!options.contains(.withExecutableURLIfLooksLikeBundle))
            
            // Check to see if we already have a bundle with the same identifier or URL. Someone may have raced us to this point. The main bundle is always new, see `lookUpBundle`.
            let isMain = if case .main(_) = mode { true } else { false }
            
            if !isMain, let existingBundleWithSameURL = bundle(for: normalizedPath) {
                return existingBundleWithSameURL
            }
            
            // It's unfortunate, but valid, for two different bundles to have the same identifier. However, if they also have the same URL (resolving symlinks), then we can return the original one because they are really the same bundle after all.
            if !isMain, let bundleID, let existingBundleWithSameIdentifier = bestBundle(forIdentifier: bundleID) {
                // Both paths exist and name the same file
#if targetEnvironment(exclaveKit)
                // ExclaveKit has no FileManager
                // Access the url directly, under the lock
                let urlToCompare = existingBundleWithSameIdentifier.inner.url
                let same = normalizedPath.withFileSystemRepresentation { path1 in
                    guard let path1 else { return false }
                    return urlToCompare.withUnsafeFileSystemRepresentation { path2 in
                        guard let path2 else { return false }
                        let fd1 = open(path1, O_RDONLY)
                        let fd2 = open(path2, O_RDONLY)
                        
                        defer {
                            if fd1 >= 0 { close(fd1) }
                            if fd2 >= 0 { close(fd2) }
                        }
                        
                        if fd1 >= 0 && fd2 >= 0 {
                            var stat1 = stat()
                            var stat2 = stat()
                            if fstat(fd1, &stat1) == 0 && fstat(fd2, &stat2) == 0 {
                                return stat1.st_dev == stat2.st_dev && stat1.st_ino == stat2.st_ino
                            }
                        }
                        
                        return false
                    }
                }
#else
                let same = FileManager.default._isSameFile(atPath: normalizedPath, andPath: existingBundleWithSameIdentifier.inner.path)
#endif
                
                if same {
                    return existingBundleWithSameIdentifier
                }
            }
                        
            if case let .main(mainExecutableURL) = mode {
                // Additional steps for main bundle
                
#if canImport(Darwin)
                state.binaryType = BundleInner.BinaryType(url: mainExecutableURL)
#endif
                
                // The main bundle's code is always loaded. Where dlfcn exists, use the handle for the main executable.
#if canImport(Darwin) || targetEnvironment(exclaveKit)
                let RTLD_MAIN_ONLY = -5 // RTLD_MAIN_ONLY
                state.executableState = .opened(handle: RTLD_MAIN_ONLY)
#elseif canImport(Glibc) || canImport(Musl) || canImport(Android)
                // There is no main-only handle here. A handle for the whole process finds symbols in the main executable too.
                if let mainHandle = dlopen(nil, RTLD_LAZY) {
                    state.executableState = .opened(handle: Int(bitPattern: mainHandle))
                } else {
                    state.markPresent()
                }
#else
                state.markPresent()
#endif
                if !state.queryTable.foundInfoDictionary {
                    // if type 3 bundle and no Info.plist, treat as unbundled, since this gives too many false positives
                    if state.queryTable.version == .flat {
                        state.queryTable.version = .notABundle
                    } else if state.queryTable.version == .oldStyleResources {
                        // if type 0 bundle and no Info.plist and not main executable for bundle, treat as unbundled, since this gives too many false positives
                        let executableName = state.queryTable.infoDictionary.executableName(fallbackURL: state.queryTable.url)
                        
                        if let executableName, mainExecutableURL.fileSystemPath().hasSuffix(executableName) {
                            // This is the main executable for the bundle
                        } else {
                            state.queryTable.version = .notABundle
                        }
                    }
                    
#if canImport(Darwin)
                    if state.binaryType == .DYLDExecutableBinary || state.binaryType == .unreadableBinary {
                        state.queryTable.infoDictionary = InfoDictionary(atExecutableWithEmbeddedInfoPlistURL: mainExecutableURL) ?? InfoDictionary()
                    }
#endif
                } else {
#if canImport(Darwin)
                    if state.binaryType == .DYLDExecutableBinary {
                        // if dyld and not main executable for bundle, prefer info dictionary from executable
                        let executableName = state.queryTable.infoDictionary.executableName(fallbackURL: mainExecutableURL)
                        
                        if executableName == nil || !mainExecutableURL.fileSystemPath().hasSuffix(executableName!) {
                            
                            let infoDictFromMain = InfoDictionary(atExecutableWithEmbeddedInfoPlistURL: mainExecutableURL)
                            
                            if let infoDictFromMain, infoDictFromMain.contents.count != 0 {
                                state.queryTable.infoDictionary = consume infoDictFromMain
                            }
                        }
                    }
#endif
                }
                
                
                state.executableURL = mainExecutableURL
                
                // Store the bundle identifier for the main bundle. We use this for compatibility checking, and CFPreferences uses it to decide which preferences domain is "the current application".
                BundleCache.cache.setMainBundleIdentifier(bundleID)
                BundleCache.cache.setMainBundleShortVersion(state.queryTable.infoDictionary.shortVersion)
                
                if state.queryTable.infoDictionary.followParentLocalization || state.queryTable.infoDictionary.isExtension {
                    BundleCache.cache.setMainBundleFollowParentLocalization(true)
                }
                
                if state.queryTable.infoDictionary.allowMixedLocalizations {
                    BundleCache.cache.setMainBundleAllowMixedLocalizations(true)
                }
                
                // CFPreferences reads this to find the defaults configuration file of the current application
                BundleCache.cache.setMainBundleResourcesDirectoryURL(state.queryTable.version.resourcesDirectoryURL(at: state.queryTable.url))
                // The main bundle's language search list is recorded by `BundleCache.main`, after the cache lock is released, because it reads CFPreferences
            } else {
                state.executableURL = nil
            }

#if FOUNDATION_FRAMEWORK
            // A factory ID can belong to only one bundle. Bundle.compatibility1 apps skip the check, and the later bundle takes over the factory ID.
            var registerAsPlugIn = true
            if !Bundle.compatibility1, let factoryIDs = state.queryTable.infoDictionary.plugIns?.factories.keys, let duplicateID = factoryIDs.first(where: { bundlesByFactoryID[$0] != nil }) {
                let existingPath = bundlesByFactoryID[duplicateID]?.inner.path ?? "<unknown>"
#if canImport(os)
                Logger(plugInLog).error("More than one bundle with the same factory UUID detected: \(duplicateID, privacy: .public) in \(normalizedPath, privacy: .private) and \(existingPath, privacy: .private)")
#endif

                // A bundle created by path fails. The main bundle, and a bundle found from a loaded image, must still exist, so they are created without registering as a plug-in, and the bundle that registered the factory first keeps it.
                if mode == .normal {
                    throw BundleInner.Error.plugInAlreadyExists
                }
                registerAsPlugIn = false
            }

            var dynamicRegistrationRequired = false
            let inner = BundleInner(path: normalizedPath,
                                    mode: mode,
                                    unique: unique,
                                    registerAsPlugIn: registerAsPlugIn,
                                    cacheAllLocalizedStrings: cacheAllLocalizedStrings,
                                    dynamicRegistrationRequired: &dynamicRegistrationRequired,
                                    state: state)

#else
            let inner = BundleInner(path: normalizedPath,
                                    mode: mode,
                                    unique: unique,
                                    cacheAllLocalizedStrings: cacheAllLocalizedStrings,
                                    state: state)
#endif

            // If the caller supplied an instance, which is how subclasses of `NSBundle` are created, finish initializing that one instead of allocating a new one.
            let newBundle: Bundle
#if FOUNDATION_FRAMEWORK
            if let instance {
                instance._setInner(inner)
                newBundle = instance
            } else {
                newBundle = Bundle(inner: inner)
            }
#else
            newBundle = Bundle(inner: inner)
#endif

#if FOUNDATION_FRAMEWORK && os(macOS) && !targetEnvironment(exclaveKit)
            if dynamicRegistrationRequired {
                bundlesWhichRequireDynamicRegistration.insert(newBundle)
            }
#endif
            
            if addToTables {
                addBundle(newBundle, bundleType: bundleType)
            }
#if FOUNDATION_FRAMEWORK
            if !addToTables, case .main(_) = mode {
                addPlugInFactories(of: newBundle)
            }
#endif

            // Note: This is believed to no longer be required. Left here for historical reasons / regression testing for now.
            // _CFBundleCheckWorkarounds(bundle)

            return newBundle
        }
        
#if FOUNDATION_FRAMEWORK
        // MARK: - Bundles by Class
        
        private var bundlesByClass: [_BundleClassWrapper : Bundle] = [:]

        /// The bundle that `recordBundle(_:for:)` recorded for `cls`, if any.
        fileprivate func cachedBundle(for cls: AnyClass) -> Bundle? {
            bundlesByClass[_BundleClassWrapper(cls: cls)]
        }

        /// Record `bundle` as the bundle that contains `cls`, so that the next lookup for `cls` finds it in the tables.
        fileprivate mutating func recordBundle(_ bundle: Bundle, for cls: AnyClass) {
            // If the class is in the main bundle, don't add it to the static frameworks list - it messes up the result of `allFrameworks()`, which isn't allowed to contain the main bundle.
            let resultIsMainBundle = if let mainBundle, let mainBundle {
                // A simple pointer check is all we need
                mainBundle === bundle
            } else {
                false
            }
            
            if !resultIsMainBundle {
                staticFrameworks.insert(bundle)
            }
            
            bundlesByClass[_BundleClassWrapper(cls: cls)] = bundle
        }
        
#endif

        // MARK: - Loaded Images

        /// The number of dyld images that `BundleCache.ensureAllBundlesUpToDate` last created bundles for.
        private var scannedImageCount: UInt32 = 0

        /// Whether the dyld image list has changed since the last time bundles were created for it.
        fileprivate func imagesNeedScan(count: UInt32) -> Bool {
            count != scannedImageCount
        }

        /// Record that bundles exist for the first `count` dyld images.
        fileprivate mutating func recordScannedImageCount(_ count: UInt32) {
            scannedImageCount = count
        }
    }
    
    // MARK: - Compatibility State
    // This cannot be part of the main state type because Bundle may call out to other Foundation implementations which check the identifier.
    struct CompatibilityIdentifierState: Sendable {
        // Outer nil is if we have calculated the value. Inner nil is if the main bundle identifier is nil for some reason (e.g., cannot create the main bundle).

        /// The identifier of the bundle that is main right now (normally immutable, but  the rare "set main bundle" call can change it as well - that is why it is under a lock here.
        var mainBundleIdentifier: String??
        var shortVersion: String??

        /// The resources directory of the bundle that is main right now. CFPreferences reads this instead of calling `CFBundleGetMainBundle`, because Bundle reads preferences while it creates the main bundle and holds the cache lock.
        var mainBundleResourcesDirectoryURL: URL?

        func mainBundleHasIdentifier(_ identifier: String) -> Bool {
            mainBundleIdentifier == identifier
        }

        func mainBundleHasShortVersion(_ version: String) -> Bool {
            // Only compare up to version length. e.g., input version "1.2" matches stored version "1.2.1", "1.2.2", etc.
            shortVersion??.hasPrefix(version) == true
        }
    }

    // MARK: - User Preferences
    // Stored separately from the rest of the state because CFPrefs will call back into Bundle.
    struct LanguagesState : Sendable {
        
        private var _bundleUserLanguages: [String]?

        /// Languages that tests use instead of the user's languages. See `BundleCache.withBundleUserLanguages`.
        var bundleUserLanguagesOverride: [String]?

        /// The user's languages, if they have been read
        var cachedBundleUserLanguages: [String]? {
            _bundleUserLanguages
        }

        /// Records the user's languages, and returns the recorded languages.
        mutating func recordBundleUserLanguages(_ languages: [String]) -> [String] {
            // If we already have them, use the cached version.
            if let _bundleUserLanguages {
                return _bundleUserLanguages
            }
            _bundleUserLanguages = languages
            return languages
        }

        /// Reads the user's languages from preferences. Call this with no lock held: CFPreferences can create the main bundle, and creating the main bundle reads the user's languages too.
        static func readBundleUserLanguages() -> [String] {
            // aka _CFBundleCopyUserLanguages
#if FOUNDATION_FRAMEWORK && !targetEnvironment(exclaveKit)
            // in Framework mode, use the CFPreferences values for preferred languages
            let useEnglishAsBackstop = false
            let preferencesArray =
            (CFPreferencesCopyAppValue("AppleLanguages" as CFString, kCFPreferencesCurrentApplication) as? [String]) ??
            (CFPreferencesCopyAppValue("NSLanguages" as CFString, kCFPreferencesCurrentApplication) as? [String]) ??
            []
#elseif os(Windows)
            let useEnglishAsBackstop = true
            let preferencesArray = windowsPreferredUILanguages()
#elseif targetEnvironment(exclaveKit)
            // ExclaveKit has no preferences
            let useEnglishAsBackstop = true
            let preferencesArray: [String] = []
#else
            let useEnglishAsBackstop = true
            let preferencesArray = languages(environment: { Platform.getEnvSecure($0) })
#endif
            
            return if useEnglishAsBackstop && preferencesArray.isEmpty {
                ["en"]
            } else {
                preferencesArray
            }
        }
        
#if os(Windows)
        /// The user's preferred UI languages, or an empty array if Windows does not say.
        private static func windowsPreferredUILanguages() -> [String] {
            // GetUserPreferredUILanguages writes a list of null-terminated names, ended by an extra null
            var languageCount: ULONG = 0
            var bufferLength: ULONG = 0
            guard GetUserPreferredUILanguages(DWORD(MUI_LANGUAGE_NAME), &languageCount, nil, &bufferLength), bufferLength > 0 else {
                return []
            }
            var buffer = [WCHAR](repeating: 0, count: Int(bufferLength))
            guard GetUserPreferredUILanguages(DWORD(MUI_LANGUAGE_NAME), &languageCount, &buffer, &bufferLength) else {
                return []
            }
            return buffer.split(separator: 0).map { String(decoding: $0, as: UTF16.self) }
        }
#endif

        /// The languages named by the environment variables of the gettext convention: `LANGUAGE` is a colon-separated list in order of preference, and then the first of `LC_ALL`, `LC_MESSAGES` and `LANG` that is set.
        ///
        /// Locale names like `en_US.UTF-8@euro` become language identifiers like `en-US`. The `C` and `POSIX` locales name no language.
        ///
        /// Platforms other than the Apple platforms have no `AppleLanguages` preference. The user's languages come from the environment, or on Windows from the system.
        static func languages(environment: (String) -> String?) -> [String] {
            var result: [String] = []

            func add(_ localeName: String) {
                // Remove the encoding and the modifier
                var name = localeName
                if let end = name.firstIndex(where: { $0 == "." || $0 == "@" }) {
                    name = String(name[..<end])
                }
                guard !name.isEmpty, name != "C", name != "POSIX" else {
                    return
                }
                
                let nameToCheck: String
                if name.firstIndex(where: { $0 == "_" }) != nil {
                    // This is because string.replacing("_", with: "-") is unavailable in embedded Swift
                    nameToCheck = String(name.map { $0 == "_" ? "-" : $0 })
                } else {
                    nameToCheck = name
                }
                
                if !result.contains(nameToCheck) {
                    result.append(nameToCheck)
                }
            }

            if let list = environment("LANGUAGE") {
                for name in list.split(separator: ":") {
                    add(String(name))
                }
            }

            for variable in ["LC_ALL", "LC_MESSAGES", "LANG"] {
                if let value = environment(variable), !value.isEmpty {
                    add(value)
                    break
                }
            }

            return result
        }

        mutating func resetBundleUserLanguages() {
            _bundleUserLanguages = nil
        }
        
        // Default value is false, until told otherwise (main bundle has loaded)
        var allowMixedLocalizations = false
        var followParentLocalization = false
        var appleLocalizations: [String]?
    }
    
    // MARK: - Main Bundle
    
    var main: Bundle? {
        // After the main bundle exists, the locked path below has no other work to do for this call: only the call that creates the main bundle has dynamic registration to do.
        if let existing = singletonMain.load(ordering: .acquiring) {
            return existing.takeUnretainedValue()
        }

#if FOUNDATION_FRAMEWORK && os(macOS) && !targetEnvironment(exclaveKit)
        let (dynamicRegistrationBundles, bundle) = lock.withLock {
            let bundle = $0.main()
            setSingletonMain(bundle)
            return ($0.dynamicRegistrationBundles(), bundle)
        }
        
        // Outside the lock, perform dynamic registration
        for registrationBundle in dynamicRegistrationBundles {
            // Do this outside of the lock, because it might call back into the bundle API
            registrationBundle.handleDynamicRegistration()
        }
#else
        let bundle = lock.withLock {
            let bundle = $0.main()
            setSingletonMain(bundle)
            return bundle
        }
#endif
        return bundle
    }

    /// Makes `bundle` the value that `main` returns without the cache lock. Call it with the cache lock held, after `State` changes its main bundle.
    private func setSingletonMain(_ bundle: Bundle?) {
        singletonMain.store(bundle.map { Unmanaged.passUnretained($0) }, ordering: .releasing)
    }

    /// The main bundle, if it was created. This never creates it, and does not take the cache lock. `BundleLocale.preferredLanguages` uses it to find the languages that other bundles follow. Those come from the bundle itself, so a thread that sees the main bundle also sees its languages, and creating the main bundle does not read CFPreferences.
    var existingMain: Bundle? {
        singletonMain.load(ordering: .acquiring)?.takeUnretainedValue()
    }
        
#if FOUNDATION_FRAMEWORK
#if os(macOS) && !targetEnvironment(exclaveKit)
    func setMain(_ bundle: Bundle) {
        lock.withLock {
            $0.setMain(bundle)
            // `State.setMain` can ignore the bundle, so set the main bundle that it kept. Do not use `main()`, which would create a main bundle here.
            setSingletonMain($0.existingMain)
        }
    }
#endif
#endif
    
    /// The identifier of the bundle that is main right now.
    func mainBundleIdentifier() -> String? {
        compatibilityIdentifierLock.withLock {
            $0.mainBundleIdentifier.flatMap { $0 }
        }
    }

    /// The identifier of the main bundle, for CFPreferences to decide which preferences domain is the current application. If the main bundle does not exist yet, this creates it first.
    func mainBundleIdentifierCreatingMainBundle() -> String? {
        // Creating the main bundle takes the cache lock. That is safe here, because no code calls CFPreferences while it holds the cache lock.
        
        // The outer optional is nil until the main bundle is created
        if let recorded = compatibilityIdentifierLock.withLock({ $0.mainBundleIdentifier }) {
            return recorded
        }
        _ = main
        return mainBundleIdentifier()
    }

    func mainBundleHasIdentifier(_ identifier: String) -> Bool {
        compatibilityIdentifierLock.withLock {
            $0.mainBundleHasIdentifier(identifier)
        }
    }

    func mainBundleHasShortVersion(_ version: String) -> Bool {
        compatibilityIdentifierLock.withLock {
            $0.mainBundleHasShortVersion(version)
        }
    }

    /// Called by the bundle creation code, and when the main bundle is replaced, to set the identifier of the bundle that is main right now.
    fileprivate func setMainBundleIdentifier(_ identifier: String?) {
        compatibilityIdentifierLock.withLock {
            $0.mainBundleIdentifier = identifier
        }
    }
    
    /// The resources directory of the bundle that is main right now, for CFPreferences. Returns nil until the main bundle is created. Never creates the main bundle.
    func mainBundleResourcesDirectoryURL() -> URL? {
        compatibilityIdentifierLock.withLock {
            $0.mainBundleResourcesDirectoryURL
        }
    }

    /// Called by the bundle creation code, and when the main bundle is replaced, to set the resources directory of the bundle that is main right now.
    fileprivate func setMainBundleResourcesDirectoryURL(_ url: URL?) {
        compatibilityIdentifierLock.withLock {
            $0.mainBundleResourcesDirectoryURL = url
        }
    }

    /// Called by the bundle creation code to set the main bundle compatibility short version.
    fileprivate func setMainBundleShortVersion(_ version: String?) {
        compatibilityIdentifierLock.withLock {
            $0.shortVersion = version
        }
    }
    
    /// Called by the bundle creation code to set allow mixed localizations. Do not call back out to bundle code to get the main bundle value, as it can deadlock.
    fileprivate func setMainBundleAllowMixedLocalizations(_ allow: Bool) {
        languagesLock.withLock {
            $0.allowMixedLocalizations = allow
        }
    }
    
    /// Called by the bundle creation code to set the follow parent localization flag. Do not call back out to bundle code to get the main bundle value, as it can deadlock.
    fileprivate func setMainBundleFollowParentLocalization(_ follow: Bool) {
        languagesLock.withLock {
            $0.followParentLocalization = follow
        }
    }
    
    // MARK: - Bundles by Identifier
        
    /// Find the bundle with `identifier`, creating bundles for loaded images if it does not exist yet.
    ///
    /// Each step that creates bundles runs with the lock released, and the lock is taken only to look in the tables. Dynamic registration for the bundles created along the way is done by `bundle(at:...)` and `main`.
    func bundle(forIdentifier identifier: String, hint: UnsafeRawPointer?) -> Bundle? {
        if let existing = lock.withLock({ $0.existingBundle(forIdentifier: identifier) }) {
            return existing
        }

#if canImport(Darwin)
        if let hint, let imagePath = Self.loadedImagePathForPointer(hint) {
                // As this is a fast-path check, we don't want to be aggressive about assuming that the executable URL that we may have received from DYLD via loadedImagePathForPointer should be turned into a framework path. If we do, then it is possible that an executable located inside a framework bundle which does not normally link that framework will cause us to load it unintentionally.
                // For example:
                // Foo.framework/
                //               Resources/
                //                         HelperTool
                //
                // With permissive set to 'true', this would make the 'Foo.framework' bundle exist, but there is no reason why HelperTool is required to have loaded Foo.framework.
                
                ensureBundleExists(atPath: imagePath, permissive: false)

            // Now try again
            if let existing = lock.withLock({ $0.existingBundle(forIdentifier: identifier) }) {
                return existing
            }
        }
#endif

        // Try to guess the bundle from the identifier and try again
        ensureBundlesExist(forHint: identifier)
        
        if let existing = lock.withLock({ $0.existingBundle(forIdentifier: identifier) }) {
            return existing
        }

        // Make sure all bundles have been created and try again
        ensureAllBundlesUpToDate()
        
        return lock.withLock {
            $0.existingBundle(forIdentifier: identifier)
        }
    }

    func bundle(forIdentifier identifier: String, libraryName: String?) -> Bundle? {
        // Checks existing bundles - does not create all new ones. Do not call "ensureAllBundlesUpToDate".
        if let libraryName {
            ensureBundlesExist(forHint: libraryName)
        }

        return lock.withLock {
            $0.bestBundle(forIdentifier: identifier)
        }
    }

    // MARK: - Bundles for Loaded Images

    /// Create the bundle for the loaded image at `path`, if the image is in a bundle, and find out whether its code is loaded. Do not add the main bundle to the list here.
    ///
    /// The lock is taken only inside `bundle(at:...)`, so reading the bundle's files and the `dlopen` check in `checkLoaded` run with the lock released.
    private func ensureBundleExists(atPath path: String, permissive: Bool) {
        guard let frameworkPath = path.frameworkPathForExecutablePath(permissive: permissive) else {
            return
        }

        // Ensure bundle exists by creating it if necessary. This will check the tables as a first step.
        guard let bundle = try? bundle(at: frameworkPath, mode: .existingByImagePath, options: [], filteredInfoKeyPaths: nil) else {
#if canImport(os)
            Logger(bundleLoadingLog).debug("Ensure bundle exists failed for path \(path, privacy: .private)")
#endif
            return
        }

        let _ = bundle.inner.checkLoaded()
    }

    // Given a hint (bundle ID, library name), attempt to load just those bundles instead of everything we know about.
    private func ensureBundlesExist(forHint hint: String) {
        for library in Self.loadedImagePathsForHint(hint) {
            ensureBundleExists(atPath: library, permissive: true)
        }
    }

    /// Create the bundles for all the statically linked images. This includes the main bundle as well as any frameworks that the process was linked against at launch time. It does not include frameworks or other bundles that were loaded dynamically.
    private func ensureAllBundlesUpToDate() {
        // Tickle the main bundle into existence
        let _ = main

#if canImport(Darwin)
        // Only the Apple platforms look for bundles in the list of loaded dyld images
        let imageCount = _dyld_image_count()
        guard lock.withLock({ $0.imagesNeedScan(count: imageCount) }) else {
            return
        }

        for path in Self.loadedImagePaths(count: imageCount) {
            // This is distinct from calling the above function because it always sets permissive to true.
            ensureBundleExists(atPath: path, permissive: true)
        }

        // Record the count only after the bundles exist. A thread that finds the count current skips the scan, and then has to find every bundle in the tables. Two threads can scan at the same time; they create the same bundles, so that costs time but gives the same result.
        lock.withLock {
            $0.recordScannedImageCount(imageCount)
        }
#endif
    }

#if canImport(Darwin)
    // _CFBundleDYLDCopyLoadedImagePathsIfChanged
    /// This returns an array of the paths of the first `numImages` dyld images in the process, leaving out the main executable. These paths may not be absolute, they may point at things that are not bundles, they may be staticly linked bundles or dynamically loaded bundles.
    private static func loadedImagePaths(count numImages: UInt32) -> [String] {
        // Not standardized, so that it has the same spelling as the image names
        let processPath = Platform.getFullExecutablePath(standardized: false)
        let mhp = _NSGetMachExecuteHeader()
        
        var result: [String] = []
        
        for i in 0..<numImages {
            if let imageNameC = _dyld_get_image_name(i) {
                let imageName = String(cString: imageNameC)
                // We are caching bundles here, so ensure we do not skip normalization
                let imagePath = imageName.bundleNormalized(skipCryptexNormalization: false)
                var cleanedImagePath: String? = nil
                if i == 0 {
                    // TODO: This is probably obsolete; it was supposed to protect against the main bundle having an odd path, but that's not always value 0 in this list
                    let imageURL = URL(filePath: imagePath, directoryHint: .isDirectory)
                    cleanedImagePath = imageURL.standardized.fileSystemPath()
                }

                // Logic split up to be a bit more readable. Each of these matches the corresponding clause in the C implementation, including its treatment of a missing value as 'different'.

                // If we have a process path, and this image is it - do not add. Compare the normalized path, because that is what we would create a bundle for.
                let differentName = if let processPath {
                    imagePath != processPath
                } else {
                    true
                }

                // If we have a process path, and we have a cleaned image name, and they are the same - do not add.
                let differentCleanedName = if let processPath, let cleanedImagePath {
                    cleanedImagePath != processPath
                } else {
                    true
                }

                // If we have a mach execute header, and it's the same as the image header, do not add.
                let differentMachHeaderName = if let mhp {
                    mhp != _dyld_get_image_header(i)
                } else {
                    true
                }

                if differentName && differentCleanedName && differentMachHeaderName {
                    result.append(imagePath)
                }
            }
        }
        
        return result
    }
#endif

    // _CFBundleDYLDCopyLoadedImagePathForPointer
    /// The path of the loaded image that contains `pointer`. `nil` if no image contains it, or the platform has no dynamic loader (for example WASI).
    static func loadedImagePathForPointer(_ pointer: UnsafeRawPointer) -> String? {
#if canImport(Darwin)
    #if FOUNDATION_FRAMEWORK
        if let path = dyld_image_path_containing_address(pointer) {
            return String(cString: path).bundleNormalized(skipCryptexNormalization: false)
        }
    #endif
        var info = Dl_info()
        if dladdr(pointer, &info) != 0, let fname = info.dli_fname {
            let result = String(cString: fname)
#if canImport(os)
            Logger(bundleLoadingLog).debug("dlfcn image path for pointer \(pointer.debugDescription, privacy: .public) is \(result, privacy: .private)")
#endif
            return result
        } else {
            return nil
        }
#elseif os(Windows)
        var module: HMODULE?
        let flags = DWORD(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT)
        guard GetModuleHandleExW(flags, pointer.assumingMemoryBound(to: WCHAR.self), &module), let module else {
            return nil
        }
        guard let path = Platform.moduleFileName(module) else {
            return nil
        }
        // The rest of the bundle code uses "/" as the separator
        return path.replacing("\\", with: "/")
#elseif os(Linux) || os(FreeBSD) || os(OpenBSD) || os(Android)
    #if os(Linux) || os(Android)
        // dladdr reports argv[0] for the main program, which can be relative
        if bundleAddressIsInMainProgram(pointer) {
            return Platform.getFullExecutablePath(standardized: false)
        }
    #endif
        guard let path = bundleDynamicLibraryInfo(containing: pointer)?.path else {
            return nil
        }
        return String(cString: path)
#else
        return nil
#endif
    }

    /// The bundle of the loaded image that contains `pointer`, created if needed. `nil` if no loaded image contains `pointer`, or the image is not the executable of a bundle.
    func bundle(forImageContaining pointer: UnsafeRawPointer) -> Bundle? {
        guard let imagePath = Self.loadedImagePathForPointer(pointer) else {
            return nil
        }
        return bundle(forExecutablePath: imagePath)
    }

    /// The bundle whose executable is the file at `executablePath`, created if needed. `nil` if the file is not the executable of a bundle.
    func bundle(forExecutablePath executablePath: String) -> Bundle? {
        // The main bundle knows its executable, even when the name of the executable does not follow from the bundle's layout
        let resolvedExecutablePath = executablePath.resolvingSymlinksInPath
        if let main, let mainExecutablePath = main.inner.executableURL?.fileSystemPath(), mainExecutablePath.resolvingSymlinksInPath == resolvedExecutablePath {
            return main
        }

        // A bundle that already exists knows its executable too. The layout does not always lead from the executable to the bundle, for example for a bundle in `share/<name>.resources` with its executable in `lib`. Find the executables with the lock released, because that can read the file system.
        let existingBundles = lock.withLock { $0.bundlesInPathTable }
        for bundle in existingBundles {
            if let path = bundle.inner.executableURL?.fileSystemPath(), path == executablePath || path == resolvedExecutablePath {
                return bundle
            }
        }

        // A unique bundle checks that the file is the bundle's own executable, without adding a bundle for a directory that is not one to the tables
        guard (try? bundle(at: executablePath, mode: .unique, options: [.withExecutableURLIfMightBeBundle], filteredInfoKeyPaths: nil)) != nil, let bundlePath = executablePath.bundlePathForExecutablePath else {
            return nil
        }
        return try? bundle(at: bundlePath, mode: .normal, options: [], filteredInfoKeyPaths: nil)
    }

    // _CFBundleDYLDCopyLoadedImagePathsForHint
    // hint might be a bundle identifier, or a library name
    static func loadedImagePathsForHint(_ hint: String) -> [String] {
#if !FOUNDATION_FRAMEWORK || !canImport(Darwin)
        // Only Foundation.framework on the Apple platforms looks for bundles in the list of loaded dyld images
        return []
#else
        let numImages = _dyld_image_count()            
        // Not standardized, so that it has the same spelling as the image names
        let processPath = Platform.getFullExecutablePath(standardized: false)
        let mhp = _NSGetMachExecuteHeader()

        // handle some common variations on framework bundle identifiers by creating an alternate search string that does not include the suffix
        let altHint: String? = if hint.count > 14 {
            // Compatibility note: This previously used a case insensitive check; that was removed
            if hint.hasSuffix(".framework") {
                String(hint.dropLast(".framework".count))
            } else if hint.hasSuffix("framework") {
                String(hint.dropLast("framework".count))
            } else if hint.hasSuffix("fw") {
                String(hint.dropLast("fw".count))
            } else {
                nil
            }
        } else {
            nil
        }
        
        let imageSuffix = __CFGetDYLDImageSuffix().flatMap { String(utf8String: $0) }

        var result: [String] = []
        for i in 0..<numImages {
            if let imageNameC = _dyld_get_image_name(i) {
                let imageName = String(cString: imageNameC)
                // Do not skip normalization here, since we are trying to create cached bundles
                let imagePath = imageName.bundleNormalized(skipCryptexNormalization: false)

                let imageIsNotProcessPath = if let processPath {
                    processPath != imagePath
                } else {
                    true
                }
                
                if imageIsNotProcessPath, let mhp, mhp != _dyld_get_image_header(i) {
                    let lastComponent = imagePath.lastPathComponent
                    if !lastComponent.isEmpty {
                        let imagePathVariants = loadedImagePathVariants(dyldImageSuffix: imageSuffix, lastImagePathComponent: lastComponent)
                        for imagePathVariant in imagePathVariants {
                            // TODO: PERF: We can probably get away with a cheaper check here, e.g. not using caseInsensitive
                            if let _ = hint.range(of: imagePathVariant, options: [.anchored, .backwards, .caseInsensitive], range: nil, locale: nil) {
                                result.append(imagePath)
                            }
                            
                            if let altHint, let _ = altHint.range(of: imagePathVariant, options: [.anchored, .backwards, .caseInsensitive], range: nil, locale: nil) {
                                result.append(imagePath)
                            }
                        }
                    }
                }
            }
        }
        
        return result
#endif
    }
    
    static func loadedImagePathVariants(dyldImageSuffix: String?, lastImagePathComponent: String) -> [String] {
        guard let dyldImageSuffix, !dyldImageSuffix.isEmpty else {
            return [lastImagePathComponent]
        }
        
        var result: [String] = []

        // The suffix is at the end of the name of a framework (CoreFoundation_asan), and before the extension of a library (libxml2.2_asan.dylib).
        let beforeExtension = lastImagePathComponent[..<(lastImagePathComponent.lastIndex(of: ".") ?? lastImagePathComponent.endIndex)]
        let suffixes = dyldImageSuffix.components(separatedBy: ":")
        for suffix in suffixes where !suffix.isEmpty {
            // The suffix cannot be all of the name
            if beforeExtension.hasSuffix(suffix) && beforeExtension.count > suffix.count {
                var variant = lastImagePathComponent
                variant.removeSubrange(beforeExtension.index(beforeExtension.endIndex, offsetBy: -suffix.count)..<beforeExtension.endIndex)
                result.append(variant)
            }
        }
        
        result.append(lastImagePathComponent)
        
        return result
    }
    
    // MARK: - Bundle Lists
    
    // The names of these APIs are a bit misleading. See each one for detailed descriptions.

    /// `+[NSBundle allBundles]`: the main bundle and the bundles that are not frameworks.
    var allBundles: [Bundle] {
        // Create the main bundle first, so that it is in the list
        let _ = main

        return lock.withLock { state in
            state.mainAndLoadedBundles()
        }
    }

    /// `+[NSBundle allFrameworks]`: the frameworks, including every framework that is loaded in the process.
    var allFrameworks: [Bundle] {
        // Create the bundles of the loaded images first, so that the frameworks that are linked or loaded are listed even when nothing has asked for them.
        ensureAllBundlesUpToDate()

        return lock.withLock { state in
            state.allFrameworks()
        }
    }

    /// `+[NSBundle loadedBundles]`: every bundle in `allBundles` and `allFrameworks`.
    var loadedBundles: [Bundle] {
        // Create the main bundle first, so that it is in the list
        let _ = main

        return lock.withLock { state in
            state.allLoadedBundles()
        }
    }

    /// `CFBundleGetAllBundles`: the main bundle first, then every bundle in the tables in the order they were added, including the bundles of all loaded images.
    var allBundlesForCF: [Bundle] {
        // `ensureAllBundlesUpToDate` creates the main bundle too
        ensureAllBundlesUpToDate()
        let main = main

        let bundles = lock.withLock { state in
            state.bundlesInCreationOrder()
        }

        guard let main else {
            return bundles
        }
        // A bundle can be in the tables at the main bundle's path if it was created there before the main bundle was, so leave the main bundle out of the rest of the list.
        return [main] + bundles.filter { $0 !== main }
    }
    
    // MARK: - Bundle by Path, and Bundle Creation

    /// Create a new bundle at the specified path, or return an existing one.
    ///
    /// Pass `instance` to have an already-allocated `Bundle` finished in place instead of allocating a new one. That supports subclasses of `NSBundle`. If a bundle for this path already exists, the existing one is returned and `instance` is left untouched.
    func bundle(at inPath: String, mode: BundleInner.Mode, options: BundleInner.CreateOptions, filteredInfoKeyPaths: Set<InfoPlistKeyPath>?, instance: Bundle? = nil) throws -> Bundle {
        // This takes the cache lock three times: to look for an existing bundle, (after reading the bundle's files with the lock released) to add the new bundle to the tables, and in between only if a second spelling of the path has to be looked up. Another thread can add the same bundle while the lock is released. `State.insertBundle` checks for that, and returns the bundle that was added first.
        //
        // A unique bundle does not take the lock.

        let path = Self.creationPath(inPath, mode: mode, instance: instance)
        let looksUp = Self.looksUpExistingBundle(mode: mode, options: options)

        // Resolving symlinks costs a syscall, so first look for the bundle under the path exactly as it was given. A bundle recorded by a CFBundle entry point, or by an earlier call with this same spelling, is found here without resolving anything.
        // Normalize with the lock released. The tables are keyed by the normalized path.
        let normalizedPath = try Self.normalizedBundlePath(for: path, options: options)
        
        // See if we have an existing bundle with this path
        if looksUp {
            if let existing = try lock.withLock({ try $0.lookUpBundle(normalizedPath: normalizedPath, mode: mode, options: options, isLastLookup: !options.contains(.resolvingSymlinks)) }) {
                return existing
            }
        }

        // Now check for the bundle after resolving symlinks (only NSBundle entry points do this), and with a relative path made absolute. Make sure to re-check the compatibility paths after resolving symlinks.
        let resolvedPath = Self.absolutePath(Self.resolvedCreationPath(path, options: options))
        let normalizedResolvedPath = resolvedPath == path ? normalizedPath : try Self.normalizedBundlePath(for: resolvedPath, options: options)
        
        if looksUp && Self.needsSecondLookup(path: path, resolvedPath: resolvedPath, options: options) {
            if let existing = try lock.withLock({ try $0.lookUpBundle(normalizedPath: normalizedResolvedPath, mode: mode, options: options, isLastLookup: true) }) {
                return existing
            }
        }

        let prepared = try Self.prepareBundle(at: resolvedPath, normalizedPath: normalizedResolvedPath, mode: mode, options: options, filteredInfoKeyPaths: filteredInfoKeyPaths)

        // Unique bundles are never added to the tables, so they are finished without the lock.
        if prepared.unique {
            return try Self.makeUniqueBundle(prepared)
        }

        var pending: PreparedBundle? = consume prepared
#if FOUNDATION_FRAMEWORK && os(macOS) && !targetEnvironment(exclaveKit)
        // Dynamic registration is disabled, and unavailable after Spring 2025 releases
        let (dynamicRegistrationBundles, bundle) = try lock.withLock {
            let bundle = try $0.insertBundle(pending.take()!, instance: instance)
            return ($0.dynamicRegistrationBundles(), bundle)
        }

        for bundle in dynamicRegistrationBundles {
            // Do this outside of the lock, because it might call back into the bundle API
            bundle.handleDynamicRegistration()
        }
        return bundle
#else
        return try lock.withLock {
            try $0.insertBundle(pending.take()!, instance: instance)
        }
#endif
    }

    /// The first form of a caller-supplied path that bundle creation looks up.
    fileprivate static func creationPath(_ path: String, mode: BundleInner.Mode, instance: Bundle?) -> String {
        if instance != nil {
            // Only normal bundles support subclassing
            precondition(mode == .normal, "Only normal bundles can be created from an existing instance")
        }

        // Ensure that we do not mismatch a path based purely on the absence or presence of a trailing slash. Standardize on having no trailing slash, which is also the form that `NSBundle.bundlePath` reports.
#if os(Windows)
        // Windows accepts both `\` and `/` as separators. Use `/`, which is the separator in the paths that `URL.fileSystemPath()` gives. Then all spellings of a directory give one bundle, and `bundlePath` has the same form as the other path properties.
        let standardized = path.replacing("\\", with: "/")._droppingTrailingSlashes
        // Keep the separator of a drive root, because "C:" alone is the current directory on drive C
        if standardized.utf8.count == 2 && standardized.utf8.last == UInt8(ascii: ":") {
            return standardized + "/"
        }
        return standardized
#else
        return path._droppingTrailingSlashes
#endif
    }

    /// Whether creating a bundle with this mode and these options can return an existing bundle.
    /// 
    /// A unique bundle is never in the tables, and the main bundle only matches a normal bundle, so a unique bundle needs a lookup only for the options that return a cached bundle (`uniqueIfNotCached`) or fail without one (`failIfNotCached`).
    fileprivate static func looksUpExistingBundle(mode: BundleInner.Mode, options: BundleInner.CreateOptions) -> Bool {
        guard mode == .unique else {
            return true
        }
        return options.contains(.uniqueIfNotCached) || options.contains(.failIfNotCached)
    }

    /// The path that a new bundle is read from: `path` with symlinks resolved, if the options ask for that.
    fileprivate static func resolvedCreationPath(_ path: String, options: BundleInner.CreateOptions) -> String {
        options.contains(.resolvingSymlinks) ? path.resolvingSymlinksInPath : path
    }

    /// `path` made absolute. A relative path is relative to the current directory, in the form that `getcwd` gives it, with no standardization. A bundle keeps its location if the current directory changes later.
    fileprivate static func absolutePath(_ path: String) -> String {
#if !targetEnvironment(exclaveKit)
        // ExclaveKit has no FileManager to get the current directory
        if !path.isEmpty && !path.isAbsoluteBundlePath {
            return FileManager.default.currentDirectoryPath.appendingPathComponent(path)
        }
#endif
        return path
    }

    /// Whether a second, last lookup with the resolved path is needed after the first lookup missed.
    fileprivate static func needsSecondLookup(path: String, resolvedPath: String, options: BundleInner.CreateOptions) -> Bool {
        guard options.contains(.resolvingSymlinks) else {
            // The first lookup was already the last one
            return false
        }

        if resolvedPath != path {
            return true
        }

        // Resolving changed nothing, so the first lookup was not the last one. Repeat it as the last one, so that the checks for a missing bundle run. Without these options those checks do nothing, so skip the extra lock.
        return options.contains(.failIfNotCached) || options.contains(.uniqueIfNotCached)
    }

    /// Turn a caller-supplied path into the form used as the key in the bundle tables.
    fileprivate static func normalizedBundlePath(for path: String, options: BundleInner.CreateOptions) throws -> String {
        if options.contains(.withExecutableURLIfLooksLikeBundle) || options.contains(.withExecutableURLIfMightBeBundle) {
            // The path passed in here is to an executable. We need to figure out what the bundle path is from there, then continue.
            guard let bundlePath = path.bundlePathForExecutablePath else {
                throw BundleInner.Error.executableURLDoesNotLookLikeBundle
            }

            return bundlePath.bundleNormalized(skipCryptexNormalization: options.contains(.skippingCryptexNormalization))
        } else {
            return path.bundleNormalized(skipCryptexNormalization: options.contains(.skippingCryptexNormalization))
        }
    }

    /// A bundle whose files have been read, but which is not in the tables yet. `prepareBundle` makes it with no lock held, and `insertBundle` finishes it with the cache lock held.
    fileprivate struct PreparedBundle : ~Copyable, Sendable {
        let normalizedPath: String
        let resolvedPath: String
        let mode: BundleInner.Mode
        let options: BundleInner.CreateOptions
        let bundleType: State.BundleType
        let addToTables: Bool
        let unique: Bool
        let cacheAllLocalizedStrings: Bool
        let bundleID: String?
        var queryTable: BundleQueryTable
    }

    /// Step 2 of bundle creation, with no lock held: read the bundle's files. This does not look at the tables.
    ///
    /// `normalizedPath` is `normalizedBundlePath(for: resolvedPath, options: options)`, which the caller already computed for the lookups.
    fileprivate static func prepareBundle(at resolvedPath: String, normalizedPath: String, mode: BundleInner.Mode, options: BundleInner.CreateOptions, filteredInfoKeyPaths: Set<InfoPlistKeyPath>?) throws -> PreparedBundle {

        let isFramework = normalizedPath.lastPathComponent.hasSuffix(".framework")
                    
        // Is this bundle main?
        let isMain = switch mode {
        case .main(_): true
        default: false
        }
        
        // Do we add this bundle to the tables?
        let addToTables = switch mode {
        case .normal, .existingByImagePath: true
        case .unique, .main(_): false
        }
        
        // Do we treat this bundle as a compatible app? (e.g., iPadOS on macOS)
        let treatAsCompatibleApp = options.contains(.asIfCompatibleApp)
        
        // Is this bundle unique?
        let unique = mode == .unique

        // Does this bundle cache localized strings for every localization looked up, not just the resolved one?
        let cacheAllLocalizedStrings = options.contains(.withExtendedLocalizedStringCache)

        if unique {
            precondition(!addToTables)
        } else {
            // The extended cache is unbounded, so it is only offered for unique bundles. That means that the memory can be properly reclaimed instead of being cached forever.
            precondition(!cacheAllLocalizedStrings, "Extended localized string caches are only supported on unique bundles")
        }

        let queryTableURL = URL(fileURLWithPath: normalizedPath, isDirectory: true)
        guard let queryTable = BundleQueryTable(url: queryTableURL, forceCompatibleApp: treatAsCompatibleApp, isMain: isMain, filteredKeyPaths: filteredInfoKeyPaths) else {
            throw BundleInner.Error.pathUnreadable
        }

        let bundleType: State.BundleType = if isMain {
            .staticBundle
        } else if isFramework {
            .dynamicFramework
        } else {
            .dynamicBundle
        }

        if queryTable.version == .flat {
            guard let isDirectory = normalizedPath.bundleFileIsDirectory else {
                throw BundleInner.Error.pathUnreadable
            }
            
            guard isDirectory else {
                throw BundleInner.Error.pathNotADirectory
            }
        }
        
        let bundleID = queryTable.infoDictionary.bundleIdentifier

        return PreparedBundle(normalizedPath: normalizedPath, resolvedPath: resolvedPath, mode: mode, options: options, bundleType: bundleType, addToTables: addToTables, unique: unique, cacheAllLocalizedStrings: cacheAllLocalizedStrings, bundleID: bundleID, queryTable: queryTable)
    }

    /// Finish a unique bundle. Unique bundles are never added to the tables, so this does not need the lock.
    fileprivate static func makeUniqueBundle(_ prepared: consuming PreparedBundle) throws -> Bundle {
        let mode = prepared.mode
        let options = prepared.options
        let resolvedPath = prepared.resolvedPath

        precondition(!prepared.addToTables, "Unique bundles cannot be added to tables")
        
        if case .main(_) = mode {
            assertionFailure("Main bundle cannot be unique")
        }
        
        if options.contains(.withExecutableURLIfLooksLikeBundle) || options.contains(.withExecutableURLIfMightBeBundle) {
            // TODO: PERF: Do not create intermediate URL type
            let resolvedURL = URL(filePath: resolvedPath).bundleResolvedURLForExecutableURL
            let normalizedResolvedPath = resolvedURL.fileSystemPath().bundleNormalized(skipCryptexNormalization: options.contains(.skippingCryptexNormalization))

            // Find the bundle's own executable.
            let bundleURL = prepared.queryTable.url
            guard let executableName = prepared.queryTable.infoDictionary.executableName(fallbackURL: bundleURL), let bundleExecutableURL = BundleInner._executableURL(at: bundleURL, executableName: executableName, version: prepared.queryTable.version, lookupMainExe: true) else {
                throw BundleInner.Error.executableURLDoesNotLookLikeBundle
            }

            // We need to check if these two paths are the same, but the URL may not literally be `==`
            guard bundleExecutableURL.fileSystemPath() == normalizedResolvedPath else {
                throw BundleInner.Error.executableURLDoesNotLookLikeBundle
            }
        }
        
        if options.contains(.withExecutableURLIfMightBeBundle) {
            // This option applies additional requirements on a bundle to return a result
            // The above makes sure that:
            //  0. Creating the bundle must succeed using a URL derived from the executable URL
            //  1. The bundle must have an executableURL, and it must match the passed in executable URL
            
            // This function additionally requires that
            //  2. If flat, the bundle must have a non-empty Info.plist.
            if prepared.queryTable.version == .flat || prepared.queryTable.version == .notABundle {
                if prepared.queryTable.infoDictionary.contents.count == 0 {
                    // Empty or missing Info.plist
                    throw BundleInner.Error.executableURLDoesNotLookLikeBundle
                }
            }
        }

        let normalizedPath = prepared.normalizedPath
        let cacheAllLocalizedStrings = prepared.cacheAllLocalizedStrings
        let state = BundleInner.State(executableURL: nil /* discovered later */, queryTable: (consume prepared).queryTable)
        let inner = BundleInner(path: normalizedPath, mode: mode, unique: true, cacheAllLocalizedStrings: cacheAllLocalizedStrings, state: state)
        return Bundle(inner: inner)
    }

#if FOUNDATION_FRAMEWORK
    // MARK: - Bundles for Class
        
    func bundle(for cls: AnyClass?) -> Bundle? {
        guard let cls else {
            return nil
        }

        if let metaClass = object_getClass(cls) {
            // Check this outside the lock, because calling into the ObjC runtime can result in a recursive entry into Bundle via ObjC +initialize methods.
            if class_respondsToSelector(metaClass, #selector(getter: NSObject.bundleForClass)) {
                let result = cls.bundleForClass
                if let result = result as? Bundle {
                    return result
                }
            }
        }

        // Check tables
        if let cached = lock.withLock({ $0.cachedBundle(for: cls) }) {
            return cached
        }

        // Check by path, with the lock released. `class_getImageName` takes the ObjC runtime lock, and creating the bundle reads its files.
        guard let imageName = class_getImageName(cls) else {
            return nil
        }
        
#if targetEnvironment(exclaveKit)
        // ExclaveKit has no FileManager, and its file system encoding is UTF-8
        let imageNamePath = String(cString: imageName)
#else
        let imageNamePath = FileManager.default.string(withFileSystemRepresentation: imageName, length: strlen(imageName))
#endif
        let normalizedPath = imageNamePath.bundleNormalizedPath
        let frameworkPath = BundleInner.frameworkPathFromLibraryPath(normalizedPath) ?? BundleInner.bundlePathFromExecutablePath(normalizedPath)

        // `bundleForClass:` is an NSBundle entry point, so it resolves symlinks like the rest of them. The paths dyld reports are normally canonical already, in which case the lookup by the unresolved path hits first and nothing is resolved.
        guard let result = try? bundle(at: frameworkPath, mode: .normal, options: [.resolvingSymlinks], filteredInfoKeyPaths: nil) else {
            return nil
        }
            
        result.inner.markPresent()

        // Another thread may have recorded the same class in the meantime. It found the same bundle, because bundle creation returns the one instance for a path, so recording it again is harmless.
        lock.withLock { $0.recordBundle(result, for: cls) }
        return result
    }
    
#endif

    // MARK: - Global values
    
    // CFBundleAllowMixedLocalizations
    var allowMixedLocalizations: Bool {
        languagesLock.withLock {
            $0.allowMixedLocalizations
        }
    }

    // CFBundleFollowParentLocalization
    var followParentLocalization: Bool {
        languagesLock.withLock {
            $0.followParentLocalization
        }
    }
    
    var bundleUserLanguages: [String] {
        if let languages = languagesLock.withLock({ $0.bundleUserLanguagesOverride ?? $0.cachedBundleUserLanguages }) {
            return languages
        }
        // Read the preferences with the lock released, see `readBundleUserLanguages`
        let languages = LanguagesState.readBundleUserLanguages()
        return languagesLock.withLock { $0.recordBundleUserLanguages(languages) }
    }
    
    // A list of localizations that CoreFoundation has, which is a proxy for "all the languages that Darwin localizes into".
    var appleLocalizations: [String] {
        languagesLock.withLock { state in
            if let localizations = state.appleLocalizations {
                return localizations
            }
               
            let cfURL = URL(filePath: "/System/Library/Frameworks/CoreFoundation.framework", directoryHint: .isDirectory)
            var table = BundleQueryTable(url: cfURL, forceCompatibleApp: false, isMain: false)
            let localizations = table?.bundleLocalizations() ?? [""]
            state.appleLocalizations = localizations
            return localizations
        }
    }
    
    func resetBundleUserLanguages() {
        languagesLock.withLock { state in
            state.resetBundleUserLanguages()
        }
    }

    /// For tests: `languages` are the user's languages of this process while `body` runs. This does not write preferences, so other processes do not see the languages, and nothing stays if the process stops before `body` returns.
    func withBundleUserLanguages<R>(_ languages: [String], _ body: () throws -> R) rethrows -> R {
        languagesLock.withLock { $0.bundleUserLanguagesOverride = languages }
        defer {
            languagesLock.withLock { $0.bundleUserLanguagesOverride = nil }
        }
        return try body()
    }
    
#if FOUNDATION_FRAMEWORK
    // MARK: - Plug In Data

    // CFPlugInFindFactoriesForPlugInType
    func findFactoriesForPlugInType(_ typeUUID: PlugInTypeID) -> [PlugInFactoryID]? {
        lock.withLock { globalData in
            globalData.findFactories(forType: typeUUID, inBundle: nil)
        }
    }
    
    // CFPlugInInstanceCreate
    func createPlugInInstance(allocator: CFAllocator?, factoryID: PlugInFactoryID, typeUUID: PlugInTypeID) -> UnsafeMutableRawPointer? {
        // First step is to make sure the bundle is loaded. We need to do this outside of the lock.
        let closure = lock.withLock { globalData in
            globalData.plugInInstanceCreator(allocator: allocator, factoryID: factoryID, typeUUID: typeUUID)
        }
        
        // Called outside lock
        if let closure {
            return closure()
        } else {
            return nil
        }
    }
    
    // CFPlugInRegisterFactoryFunctionByName
    func registerFactoryFunction(factoryID: PlugInFactoryID, bundle: Bundle, name: String) {
        lock.withLock { globalData in
            globalData.registerFactoryFunction(factoryID: factoryID, bundle: bundle, name: name)
        }
    }

    // CFPlugInRegisterFactoryFunction
    func registerFactoryFunction(factoryID: PlugInFactoryID, function: CFPlugInFactoryFunction) {
        lock.withLock { globalData in
            globalData.registerFactoryFunction(factoryID: factoryID, function: function)
        }
    }
    
    // CFPlugInUnregisterFactory
    func unregisterFactory(factoryID: PlugInFactoryID) {
        lock.withLock { globalData in
            globalData.unregisterFactory(factoryID: factoryID)
        }
    }
    
    // CFPlugInRegisterPlugInType
    func registerPlugInType(factoryID: PlugInFactoryID, typeID: PlugInTypeID) {
        lock.withLock { globalData in
            globalData.registerPlugInType(factoryID: factoryID, typeID: typeID)
        }
    }
    
    // CFPlugInUnregisterPlugInType
    func unregisterPlugInType(factoryID: PlugInFactoryID, typeID: PlugInTypeID) {
        lock.withLock { globalData in
            globalData.unregisterPlugInType(factoryID: factoryID, typeID: typeID)
        }
    }
    
    // CFPlugInAddInstanceForFactory
    func addInstanceForFactory(factoryID: PlugInFactoryID) {
        lock.withLock { globalData in
            globalData.addInstanceForFactory(factoryID: factoryID)
        }
    }
        
    // CFPlugInRemoveInstanceForFactory
    func removeInstanceForFactories<S: Sequence>(factories: S) where S.Element == PlugInFactoryID {
        lock.withLock { globalData in
            globalData.removeInstanceForFactories(factoryIDs: factories)
        }
    }

    func unloadScheduledPlugIns() {
        let bundlesToUnload = lock.withLock { globalData in
            return globalData.unloadPlugIns()
        }
        
        for bundleInner in bundlesToUnload {
            // Don't recursively call back into the cache
            let _ = bundleInner.unload(currentlyUnloadingPlugins: true)
        }
    }
    
    func unscheduleForUnloading(bundle: BundleInner) {
        lock.withLock { globalData in
            globalData.unscheduleForUnloading(bundle: bundle)
        }
    }

    func scheduleForUnloading(bundle: BundleInner) {
        lock.withLock { globalData in
            globalData.scheduleForUnloading(bundle: bundle)
        }
    }

    func isScheduledForUnloading(bundle: BundleInner) -> Bool {
        lock.withLock { globalData in
            globalData.isScheduledForUnloading(bundle: bundle)
        }
    }
    
#endif // FOUNDATION_FRAMEWORK

    // MARK: - Localized String preferences
    
#if !FOUNDATION_FRAMEWORK || targetEnvironment(exclaveKit)
    // There are no preferences here, so none of the localized string debug options are set
    static let showNonLocalizedStrings = false
    static let doubleLocalizedStrings = false
    static let forceRightToLeftLocalizedStrings = false
    static let accentuateLocalizedStrings = false
    static let surroundLocalizedStrings = false
    static let tallLocalizedStrings = false
#else
    static let showNonLocalizedStrings: Bool = {
        CFPreferencesGetAppBooleanValue("NSShowNonLocalizedStrings" as CFString, kCFPreferencesCurrentApplication, nil)
    }()
    
    static let doubleLocalizedStrings: Bool = {
        CFPreferencesGetAppBooleanValue("NSDoubleLocalizedStrings" as CFString, kCFPreferencesCurrentApplication, nil)
    }()
    
    static let forceRightToLeftLocalizedStrings: Bool = {
        CFPreferencesGetAppBooleanValue("NSForceRightToLeftLocalizedStrings" as CFString, kCFPreferencesCurrentApplication, nil)
    }()
    
    static let accentuateLocalizedStrings: Bool = {
        CFPreferencesGetAppBooleanValue("NSAccentuateLocalizedStrings" as CFString, kCFPreferencesCurrentApplication, nil)
    }()
    
    static let surroundLocalizedStrings: Bool = {
        CFPreferencesGetAppBooleanValue("NSSurroundLocalizedStrings" as CFString, kCFPreferencesCurrentApplication, nil)
    }()
    
    static let tallLocalizedStrings: Bool = {
        let value = CFPreferencesCopyAppValue("NSTallLocalizedStrings" as CFString, kCFPreferencesCurrentApplication)
        if let value = value as? String, !value.isEmpty {
            return true
        } else {
            return false
        }
    }()
#endif
    
}

#if os(Linux) || os(FreeBSD) || os(OpenBSD) || os(Android)
/// The same fields in the same order as `Dl_info`, which glibc declares only with `_GNU_SOURCE`.
/// The Swift module for the C library does not define that, so `dladdr` and `Dl_info` are declared here instead.
private struct BundleDynamicLibraryInfo {
    /// `dli_fname`: the path of the image that contains the address. For the main program, this is `argv[0]`.
    var path: UnsafePointer<CChar>? = nil
    /// `dli_fbase`: where the image is loaded.
    var base: UnsafeMutableRawPointer? = nil
    /// `dli_sname`
    var symbolName: UnsafePointer<CChar>? = nil
    /// `dli_saddr`
    var symbolAddress: UnsafeMutableRawPointer? = nil
}

// An `@_extern(c)` function cannot take a pointer to a Swift struct, so `info` is a pointer to a `BundleDynamicLibraryInfo` as raw memory.
@_extern(c, "dladdr")
private func bundle_dladdr(_ address: UnsafeRawPointer, _ info: UnsafeMutableRawPointer) -> Int32

/// The image that contains `address`, from `dladdr`. `nil` if no loaded image contains it.
private func bundleDynamicLibraryInfo(containing address: UnsafeRawPointer) -> BundleDynamicLibraryInfo? {
    var info = BundleDynamicLibraryInfo()
    let found = withUnsafeMutablePointer(to: &info) { bundle_dladdr(address, UnsafeMutableRawPointer($0)) }
    return found != 0 ? info : nil
}
#endif

#if os(Linux) || os(Android)
@_extern(c, "getauxval")
private func bundle_getauxval(_ type: UInt) -> UInt

/// Where the kernel mapped the program headers of the main program, from `getauxval(AT_PHDR)`. The address is in the main program's image.
func bundleMainProgramHeaders() -> UnsafeRawPointer? {
    // AT_PHDR is 3 on Linux and Android
    UnsafeRawPointer(bitPattern: bundle_getauxval(3))
}

/// Whether `address` is in the image of the main program. For the main program, `dladdr` reports `argv[0]` as the path, which can be a relative path or a bare name, so this compares where the images are loaded instead.
private func bundleAddressIsInMainProgram(_ address: UnsafeRawPointer) -> Bool {
    guard let programHeaders = bundleMainProgramHeaders() else {
        return false
    }
    guard let target = bundleDynamicLibraryInfo(containing: address), let main = bundleDynamicLibraryInfo(containing: programHeaders) else {
        return false
    }
    return target.base == main.base
}
#endif
