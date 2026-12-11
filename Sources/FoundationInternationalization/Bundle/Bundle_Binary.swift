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

#if canImport(os)
internal import os
#endif
internal import Synchronization
#if FOUNDATION_FRAMEWORK
internal import MachO_Private.dyld
#endif
#if canImport(Darwin) && !targetEnvironment(exclaveKit)
internal import MachO.dyld.utils
#endif

extension BundleInner {
    
    // MARK: - Loading and Unloading
    
#if canImport(Darwin) || canImport(Glibc) || canImport(Musl) || canImport(Android) || targetEnvironment(exclaveKit)
    func dlfcnLoadBundle(forcingGlobal: Bool, debugIdentifier: String) throws {
        // _CFBundleDlfcnLoadBundle
        // Somewhat racy (e.g. we could decide not to proceed after unloading), but accepted since unloading is barely supported anyway
        let isLoaded = mutableState.withLock { $0.isLoaded }
        guard !isLoaded else {
            return
        }
        
        guard let executableURL = self.executableURL else {
#if canImport(os)
            Logger(bundleLoadingLog).error("Cannot find executable for bundle \(self.path, privacy: .private) \(debugIdentifier, privacy: .private)")
#endif
            throw error(for: .notFound, executableURL: executableURL)
        }

        let mode: Int32 = forcingGlobal ? (RTLD_LAZY | RTLD_GLOBAL | RTLD_FIRST) : (RTLD_NOW | RTLD_LOCAL | RTLD_FIRST)
        let cookie = executableURL.withUnsafeFileSystemRepresentation { buff in
            dlopen(buff, mode)
        }
        
#if canImport(os)
        Logger(bundleLoadingLog).debug("dlfcn load bundle \(debugIdentifier, privacy: .private) mode \(mode)")
#endif

        guard let cookie else {
            // Fetch the dlerror string before anything else (including preflight) resets it
            let dyldError = dlerrorString()
#if canImport(os)
            Logger(bundleLoadingLog).error("Error loading \(executableURL, privacy: .private): \(dyldError, privacy: .private)")
#endif

            // Try a preflight to gather the rest of the error. Preflight does not bind symbols, so it can succeed even though dlopen failed. In that case, this is a link error.
            try dlfcnPreflight(debugIdentifier: debugIdentifier)
            throw error(for: .linkError, executableURL: executableURL, debugString: dyldError)
        }

        // during the call to dlopen, arbitrary init routines may have run and caused `state.handle` to be set, in which case proper reference counting requires that reference to be released with dlclose. We don't want to call out during a lock.
        // Convert the pointer into an integer so we know it's sendable-safe. We never need to dereference it.
        let wrappedCookie = Int(bitPattern: cookie)
        let callDlclose = mutableState.withLock { state in
            let alreadyHaveHandle = wrappedCookie == state.handle
            state.executableState = .opened(handle: wrappedCookie)
            return alreadyHaveHandle
        }

        if callDlclose {
            // Release the extra reference. The bundle is still loaded.
#if canImport(os)
            Logger(bundleLoadingLog).debug("dlfcn load bundle \(debugIdentifier, privacy: .private) closing existing reference to handle")
#endif
            dlclose(cookie)
        }
    }
#endif
    
#if os(Windows)
    func dllLoad(debugIdentifier: String) throws {
        // _CFBundleDLLLoad
        let isLoaded = mutableState.withLock { $0.isLoaded }
        guard !isLoaded else {
            return
        }

        guard let executableURL = self.executableURL else {
#if canImport(os)
            Logger(bundleLoadingLog).error("Cannot find executable for bundle \(self.path, privacy: .private) \(debugIdentifier, privacy: .private)")
#endif
            throw error(for: .notFound, executableURL: nil)
        }

        let module = try? executableURL.fileSystemPath().withNTPathRepresentation {
            LoadLibraryW($0)
        }
        
        guard let module else {
            let lastError = GetLastError()
#if canImport(os)
            Logger(bundleLoadingLog).error("Failed to load bundle \(self.path, privacy: .private) \(debugIdentifier, privacy: .private): error \(lastError)")
#endif
            throw error(for: .linkError, executableURL: executableURL, debugString: "LoadLibrary failed with error \(lastError)")
        }

        // Initialization of the library may have run code that set `state.handle`, in which case the reference that we just took has to be released.
        let wrappedModule = Int(bitPattern: module)
        let releaseExtraReference = mutableState.withLock { state in
            let alreadyHaveHandle = wrappedModule == state.handle
            state.executableState = .opened(handle: wrappedModule)
            return alreadyHaveHandle
        }

        if releaseExtraReference {
            _ = FreeLibrary(module)
        }
    }
#endif
    
    // MARK: - Preflight
    
#if canImport(Darwin) || canImport(Glibc) || canImport(Musl) || canImport(Android) || targetEnvironment(exclaveKit)
    func dlfcnPreflight(debugIdentifier: String) throws {
        // _CFBundleDlfcnPreflight
        // Somewhat racy (e.g. we could decide not to proceed after unloading), but accepted since unloading is barely supported anyway
        let isLoaded = mutableState.withLock { $0.isLoaded }
        guard !isLoaded else {
            return
        }

        guard let executableURL = self.executableURL else {
#if canImport(os)
            Logger(bundleLoadingLog).error("Cannot find executable for bundle \(self.path, privacy: .private) \(debugIdentifier, privacy: .private)")
#endif
            throw error(for: .notFound, executableURL: executableURL)
        }

#if !canImport(Darwin) && !targetEnvironment(exclaveKit)
        try preflightHeader(of: executableURL)
        return
#else
        let result = executableURL.withUnsafeFileSystemRepresentation {
            dlopen_preflight($0)
        }
        
        if result {
            return
        }
        
        // The rest of this function is dedicated to figuring out more information for the purpose of giving a useful error message
        let dlerror = dlerrorString()
        guard let archs = executableArchitectures else {
            throw error(for: .loadError, executableURL: executableURL, debugString: dlerror)
        }
        
        // _CFBundleCurrentArchitecture
#if arch(i386)
        let arch: Int32 = Int32(kCFBundleExecutableArchitectureI386)
#elseif arch(x86_64)
        let arch: Int32 = Int32(kCFBundleExecutableArchitectureX86_64)
#elseif targetEnvironment(exclaveKit)
        // ExclaveKit has no dyld API to get the current architecture
        let arch: Int32 = 0
#else
        let arch: Int32
        // TODO: Replace deprecated function
        if let archInfo = NXGetLocalArchInfo() {
            arch = Int32(archInfo.pointee.cputype)
        } else {
            arch = 0
        }
#endif
        
        if !archs.contains(arch) {
            throw error(for: .architectureMismatchError, executableURL: executableURL, debugString: dlerror)
        }
        
        // No other info, default to a regular error
        // historical note: This function used to check for the presence of ObjC info, but given that nearly every executable will have that in modern times, it was not deemed worthy to keep the extra checking.
        throw error(for: .loadError, executableURL: executableURL, debugString: dlerror)
#endif
    }
#endif

#if !canImport(Darwin) && !targetEnvironment(exclaveKit)
    /// There is no preflight function on this platform. Without loading, this checks that the file is in a format that a loader opens: ELF or PE. An empty file or a script is not.
    func preflightHeader(of executableURL: URL) throws {
        guard let header = try? Data(contentsOf: executableURL, options: .alwaysMapped), BundleInner.isLoadableBinaryHeader(header.span) else {
            throw error(for: .notLoadable, executableURL: executableURL)
        }
    }
#endif
}
