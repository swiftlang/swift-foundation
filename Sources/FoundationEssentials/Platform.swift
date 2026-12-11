//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2022 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
//
//===----------------------------------------------------------------------===//

#if !NO_CSHIMS
internal import _FoundationCShims
#endif

#if canImport(Darwin)
import Darwin
#if !hasFeature(Embedded)
internal import MachO.dyld
#endif

fileprivate let _pageSize: Int = {
    Int(_platform_shims_vm_size())
}()
#elseif canImport(WinSDK)
import WinSDK
fileprivate let _pageSize: Int = {
    var sysInfo: SYSTEM_INFO = SYSTEM_INFO()
    GetSystemInfo(&sysInfo)
    return Int(sysInfo.dwPageSize)
}()
#elseif os(WASI)
// WebAssembly defines a fixed page size
fileprivate let _pageSize: Int = 65_536
#elseif os(Emscripten)
// WebAssembly defines a fixed page size
fileprivate let _pageSize: Int = 65_536
#elseif canImport(Android)
@preconcurrency import Android
fileprivate let _pageSize: Int = Int(getpagesize())
#elseif canImport(Glibc)
@preconcurrency import Glibc
fileprivate let _pageSize: Int = Int(getpagesize())
#elseif canImport(Musl)
@preconcurrency import Musl
fileprivate let _pageSize: Int = Int(getpagesize())
#elseif canImport(C)
#if canImport(C.unistd)
import C.unistd
import C.strings
#else
import C
#endif
fileprivate let _pageSize: Int = Int(getpagesize())
#elseif canImport(_FoundationDarwinExtras)
internal import _FoundationDarwinExtras
internal import _FoundationDarwinExtras._string_runtime.xlocale
import stdlib_h
internal import unistd

fileprivate let _pageSize: Int = Int(getpagesize())
#elseif canImport(_FoundationEmbeddedExtras)
import _FoundationEmbeddedExtras
fileprivate let _pageSize: Int = Int(getpagesize())
#elseif canImport(stdlib_h)
import stdlib_h
#endif // canImport(Darwin)

#if canImport(Bionic)
@preconcurrency import Bionic
#endif
#if canImport(WASILibc)
@preconcurrency import WASILibc
#endif
#if canImport(EmscriptenLibc)
@preconcurrency import EmscriptenLibc
#endif

#if FOUNDATION_FRAMEWORK
internal import CoreFoundation_Private
#endif

package struct Platform {
    static var pageSize: Int {
        _pageSize
    }

    static let MAX_HOSTNAME_LENGTH = 1024

    static func roundDownToMultipleOfPageSize(_ size: Int) -> Int {
        return size & ~(self.pageSize - 1)
    }

    static func roundUpToMultipleOfPageSize(_ size: Int) -> Int {
        return (self.pageSize + size - 1) & ~(self.pageSize - 1)
    }

    static func copyMemoryPages(_ source: UnsafeRawPointer, _ dest: UnsafeMutableRawPointer, _ length: Int) {
#if canImport(Darwin)
        if vm_copy(
            mach_task_self_,
            vm_address_t(UInt(bitPattern: source)),
            vm_size_t(length),
            vm_address_t(UInt(bitPattern: dest))) != KERN_SUCCESS {
            memmove(dest, source, length)
        }
#else
        memmove(dest, source, length)
#endif // canImport(Darwin)
    }
}

// MARK: - EUID & EGID

#if !NO_PROCESS
#if canImport(Darwin)
private func _getSVUID() -> uid_t? {
    var kinfo = kinfo_proc()
    var len: size_t = 0
    var mib = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
    let ret = mib.withUnsafeMutableBufferPointer {
        sysctl($0.baseAddress!, u_int($0.count), &kinfo, &len, nil, 0)
    }
    guard ret == 0 else { return nil }
    return kinfo.kp_eproc.e_pcred.p_svuid
}

private let _canChangeUIDs: Bool = {
    let euid = geteuid()
    let uid = getuid()
    let svuid = _getSVUID()
    return uid == 0 || uid != euid || svuid != euid || svuid == nil
}()

private func _lookupUGIDs() -> (uid_t, gid_t) {
    var uRes = uid_t()
    var gRes = gid_t()
    if pthread_getugid_np(&uRes, &gRes) != 0 {
        uRes = geteuid()
        gRes = getegid()
    }
    return (uRes, gRes)
}

private let _cachedUGIDs: (uid_t, gid_t) = {
    _lookupUGIDs()
}()
#endif

#if !os(Windows) && !os(WASI) && !os(Emscripten)
extension Platform {
    private static var ROOT_USER: UInt32 { 0 }
    static func getUGIDs(allowEffectiveRootUID: Bool = true) -> (uid: UInt32, gid: UInt32) {
        var result: (uid: UInt32, gid: UInt32)
        #if canImport(Darwin)
        if _canChangeUIDs {
            result = _lookupUGIDs()
        } else {
            result = _cachedUGIDs
        }
        #else
        result = (uid: geteuid(), gid: getegid())
        #endif
        // Some callers need to use the real UID in cases where a process has called seteuid(0)
        // If that is the case for this caller, and the eUID is the root user, return the real UID instead
        if !allowEffectiveRootUID && result.uid == Self.ROOT_USER {
            result.uid = getuid()
        }
        return result
    }
    
    #if canImport(Darwin)
    typealias Operation<Input, Output> = (Input, UnsafeMutablePointer<Output>?, UnsafeMutablePointer<CChar>?, Int, UnsafeMutablePointer<UnsafeMutablePointer<Output>?>?) -> Int32
    #else
    typealias Operation<Input, Output> = (Input, UnsafeMutablePointer<Output>, UnsafeMutablePointer<CChar>, Int, UnsafeMutablePointer<UnsafeMutablePointer<Output>?>) -> Int32
    #endif
    
    private static func withUserGroupBuffer<Input, Output, R>(_ input: Input, _ output: Output, sizeProperty: Int32, operation: Operation<Input, Output>, block: (Output) throws -> R?) rethrows -> R? {
        var bufferLen = sysconf(sizeProperty)
        if bufferLen == -1 {
            bufferLen = 4096 // Generous default size estimate
        }
        return try withUnsafeTemporaryAllocation(of: CChar.self, capacity: bufferLen) {
            var result = output
            var ptr: UnsafeMutablePointer<Output>?
            let error = operation(input, &result, $0.baseAddress!, bufferLen, &ptr)
            guard error == 0 && ptr != nil else {
                return nil
            }
            return try block(result)
        }
    }
    
    static func uid(forName name: String) -> uid_t? {
        withUserGroupBuffer(name, passwd(), sizeProperty: Int32(_SC_GETPW_R_SIZE_MAX), operation: getpwnam_r) {
            $0.pw_uid
        }
    }
    
    static func gid(forName name: String) -> gid_t? {
        withUserGroupBuffer(name, group(), sizeProperty: Int32(_SC_GETGR_R_SIZE_MAX), operation: _filemanager_shims_getgrnam_r) {
            $0.gr_gid
        }
    }
    
    static func name(forUID uid: uid_t) -> String? {
        withUserGroupBuffer(uid, passwd(), sizeProperty: Int32(_SC_GETPW_R_SIZE_MAX), operation: getpwuid_r) {
            // Android's pw_name `char *`` is nullable when it should be non-null.
            // FIXME: avoid the coerce cast workaround once https://github.com/android/ndk/issues/2098 is fixed.
            let pw_name: UnsafeMutablePointer<CChar>? = $0.pw_name
            return pw_name.flatMap { String(cString: $0) }
        }
    }
    
    static func fullName(forUID uid: uid_t) -> String? {
        withUserGroupBuffer(uid, passwd(), sizeProperty: Int32(_SC_GETPW_R_SIZE_MAX), operation: getpwuid_r) {
#if os(Android) && _pointerBitWidth(_32)
            // pw_gecos isn't available on 32-bit Android.
            let pw_gecos: UnsafeMutablePointer<CChar>? = nil
#else
            // Android's pw_gecos `char *`` is nullable, so always coerce to a nullable pointer
            // in order to be compatible with Android.
            let pw_gecos: UnsafeMutablePointer<CChar>? = $0.pw_gecos
#endif
            return pw_gecos.flatMap { String(cString: $0) }
        }
    }
    
    static func name(forGID gid: gid_t) -> String? {
        withUserGroupBuffer(gid, group(), sizeProperty: Int32(_SC_GETGR_R_SIZE_MAX), operation: _filemanager_shims_getgrgid_r) {
            // Android's gr_name `char *`` is nullable when it should be non-null.
            // FIXME: avoid the coerce cast workaround once https://github.com/android/ndk/issues/2098 is fixed.
            let gr_name: UnsafeMutablePointer<CChar>? = $0.gr_name
            return gr_name.flatMap { String(cString: $0) }
        }
    }
    
    static func homeDirectory(forUserName userName: String) -> String? {
        withUserGroupBuffer(userName, passwd(), sizeProperty: Int32(_SC_GETPW_R_SIZE_MAX), operation: getpwnam_r) {
            // Android's pw_dir `char *`` is nullable when it should be non-null.
            // FIXME: avoid the coerce cast workaround once https://github.com/android/ndk/issues/2098 is fixed.
            let pw_dir: UnsafeMutablePointer<CChar>? = $0.pw_dir
            return pw_dir.flatMap { String(cString: $0) }
        }
    }
    
    static func homeDirectory(forUID uid: uid_t) -> String? {
        withUserGroupBuffer(uid, passwd(), sizeProperty: Int32(_SC_GETPW_R_SIZE_MAX), operation: getpwuid_r) {
            // Android's pw_dir `char *`` is nullable when it should be non-null.
            // FIXME: avoid the coerce cast workaround once https://github.com/android/ndk/issues/2098 is fixed.
            let pw_dir: UnsafeMutablePointer<CChar>? = $0.pw_dir
            return pw_dir.flatMap { String(cString: $0) }
        }
    }
}
#endif

// MARK: - Environment Variables
extension Platform {
    package static func getEnvSecure(_ name: String) -> String? {
        #if canImport(Glibc) && !os(OpenBSD)
        if let value = secure_getenv(name) {
            return String(cString: value)
        } else {
            return nil
        }
        #elseif os(Windows)
        var hToken: HANDLE? = nil
        guard OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &hToken) else {
            return nil
        }
        defer { CloseHandle(hToken) }

        var dwLength: DWORD = 0
        var elevation: TOKEN_ELEVATION = .init()
        guard GetTokenInformation(hToken, TokenElevation, &elevation, DWORD(MemoryLayout<TOKEN_ELEVATION>.size), &dwLength) else {
            return nil
        }

        if elevation.TokenIsElevated == 0 { return nil }

        return name.withCString(encodedAs: UTF16.self) { pwszName in
            let dwLength = GetEnvironmentVariableW(pwszName, nil, 0)
            return withUnsafeTemporaryAllocation(of: WCHAR.self, capacity: Int(dwLength)) { lpBuffer in
                guard GetEnvironmentVariableW(pwszName, lpBuffer.baseAddress, dwLength) == dwLength - 1 else {
                    return nil
                }
                return String(decodingCString: lpBuffer.baseAddress!, as: UTF16.self)
            }
        }
        #else
        // FIXME: bionic implements this as `return 0;` and does not expose the
        // function via headers. We should be able to shim this and use the call
        // if it is available.
#if !canImport(Android) && !os(WASI) && !os(Emscripten)
        guard issetugid() == 0 else { return nil }
#endif
        if let value = getenv(name) {
            return String(cString: value)
        } else {
            return nil
        }
        #endif
    }
}
#endif // !NO_PROCESS

// MARK: - Strings
extension Platform {
    @discardableResult
    package static func copyCString(dst: UnsafeMutablePointer<CChar>, src: UnsafePointer<CChar>, size: Int) -> Int {
        #if canImport(Darwin) || canImport(Android) || canImport(string_h)
        return strlcpy(dst, src, size)
        #else
        // Glibc doesn't support strlcpy
        let dstBuffer = UnsafeMutableBufferPointer(start: dst, count: size)
        let srcLen = strlen(src)
        let srcBuffer = UnsafeBufferPointer(start: src, count: srcLen + 1)
        var (unwrittenIterator, _) = dstBuffer.update(from: srcBuffer)
        if unwrittenIterator.next() != nil {
            // Destination's space was insufficient, ensure it is truncated and null terminated
            dstBuffer[dstBuffer.count - 1] = 0
        }
        return srcLen
        #endif
    }
}

// MARK: - Hostname
extension Platform {
#if !FOUNDATION_FRAMEWORK
    static func getHostname() -> String {
#if os(Windows)
        var dwLength: DWORD = 0
        _ = GetComputerNameExW(ComputerNameDnsHostname, nil, &dwLength)
        return withUnsafeTemporaryAllocation(of: WCHAR.self, capacity: Int(dwLength)) {
          dwLength -= 1 // null-terminator reservation
          guard GetComputerNameExW(ComputerNameDnsHostname, $0.baseAddress!, &dwLength) else {
            return "localhost"
          }
          return String(decodingCString: $0.baseAddress!, as: UTF16.self)
        }
#elseif os(WASI) || targetEnvironment(exclaveCore) || hasFeature(Embedded) // WASI and embedded have no uname
        return "localhost"
#else
        return withUnsafeTemporaryAllocation(of: CChar.self, capacity: Platform.MAX_HOSTNAME_LENGTH + 1) {
            guard gethostname($0.baseAddress!, numericCast(Platform.MAX_HOSTNAME_LENGTH)) == 0 else {
                return "localhost"
            }
            return String(cString: $0.baseAddress!)
        }
#endif
    }
#endif // !FOUNDATION_FRAMEWORK
}

#if os(Android)
// MARK: - Android System Properties
extension Platform {
    /// The value of the Android system property `name`, or `nil` if the property isn't set.
    static func androidSystemProperty(_ name: String) -> String? {
        withUnsafeTemporaryAllocation(of: CChar.self, capacity: Int(PROP_VALUE_MAX)) { buffer in
            guard let base = buffer.baseAddress, __system_property_get(name, base) > 0 else {
                return nil
            }
            return String(cString: base)
        }
    }
}
#endif

// MARK: - Executable Path
extension Platform {
    /// The path of the main executable.
    ///
    /// Pass `standardized: true` to get the path through `standardizingPath`, on the platforms that standardize it. That also removes the `/private` prefix of paths in `/private/tmp`, `/private/var` and `/private/etc`. Pass `false` to get the path as the system gives it, for example to compare it with the paths of the loaded images.
    package static func getFullExecutablePath(standardized: Bool) -> String? {
#if !NO_FILESYSTEM && (canImport(Darwin) || os(Linux) || os(Android))
        return if standardized {
            _getFullExecutablePath()?.standardizingPath
        } else {
            _getFullExecutablePath()
        }
#else
        // These platforms do not standardize the path
        return _getFullExecutablePath()
#endif
    }
    
#if os(Windows)
    /// The path of the file that `module` was loaded from, or the path of the executable of the process if `module` is `nil`. `nil` if the path cannot be read.
    package static func moduleFileName(_ module: HMODULE?) -> String? {
        // A path can be longer than MAX_PATH. When the buffer is too small, the result is cut off and the return value is the size of the buffer, so try again with a larger buffer.
        // With long paths enabled, a Windows path can have up to 32,767 UTF-16 characters, plus the null terminator
        let maximumCapacity = 32768
        var capacity = Int(MAX_PATH)
        while true {
            let result: String?? = withUnsafeTemporaryAllocation(of: WCHAR.self, capacity: capacity) { lpBuffer in
                let actualLength = GetModuleFileNameW(module, lpBuffer.baseAddress!, DWORD(lpBuffer.count))
                // Windows Documentation:
                // If the function fails, the return value is 0 (zero).
                // To get extended error information, call GetLastError.
                guard actualLength > 0 else {
                    return .some(nil)
                }
                guard Int(actualLength) < lpBuffer.count else {
                    // The path was cut off
                    return nil
                }
                return String(decodingCString: lpBuffer.baseAddress!, as: UTF16.self)
            }
            if let result {
                return result
            }
            guard capacity < maximumCapacity else {
                return nil
            }
            capacity = min(capacity * 2, maximumCapacity)
        }
    }
#endif

    private static func _getFullExecutablePath() -> String? {
#if FOUNDATION_FRAMEWORK && !NO_FILESYSTEM
        guard let cPath = _CFProcessPath() else {
            return nil
        }
        return String(cString: cPath)
#elseif canImport(Darwin) && hasFeature(Embedded)
        // Embedded Swift has no MachO module (for _NSGetExecutablePath) and no FileManager.
        // proc_pidpath returns an absolute path with symlinks resolved.
        let size = 4 * Int(MAXPATHLEN) // PROC_PIDPATHINFO_MAXSIZE
        return withUnsafeTemporaryAllocation(of: CChar.self, capacity: size) { buffer -> String? in
            guard proc_pidpath(getpid(), buffer.baseAddress!, UInt32(size)) > 0 else {
                return nil
            }
            return String(cString: buffer.baseAddress!)
        }
#elseif canImport(Darwin)
        // Apple platforms, first check for env override
        #if os(macOS)
        if let override = Self.getEnvSecure("CFProcessPath") {
            return override
        }
        #endif

        // use _NSGetExecutablePath
        return withUnsafeTemporaryAllocation(
            of: CChar.self, capacity: FileManager.MAX_PATH_SIZE
        ) { buffer -> String? in
            var size: UInt32 = UInt32(FileManager.MAX_PATH_SIZE)
            guard _NSGetExecutablePath(buffer.baseAddress!, &size) == 0 else {
                return nil
            }
            return String(cString: buffer.baseAddress!)
        }
#elseif os(Linux) || os(Android)
        // For Linux, read /proc/self/exe
        return try? FileManager.default.destinationOfSymbolicLink(
            atPath: "/proc/self/exe")
#elseif os(Windows)
        return moduleFileName(nil)
#elseif os(FreeBSD) || os(OpenBSD)
        return bsdExecutablePath()
#elseif !NO_FILESYSTEM && !hasFeature(Embedded)
        if let processPath = CommandLine.arguments.first {
            return processPath
        }
        return nil
#else
        return nil
#endif
    }

#if os(FreeBSD) || os(OpenBSD)
    /// The absolute path of the main executable on FreeBSD and OpenBSD.
    ///
    /// FreeBSD gives the path with `sysctl`. OpenBSD has no such call, so the path starts from argv[0]. If that path is not absolute, the directories in `PATH` are searched for an executable with that name, and then the `_` variable that the shell sets is used. The environment is not read in a process that runs with other privileges than its user.
    private static func bsdExecutablePath() -> String? {
        var argv0: String? = nil
#if os(FreeBSD)
        // A process ID of -1 means the current process
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PATHNAME, -1]
        var length = 0
        if sysctl(&mib, UInt32(mib.count), nil, &length, nil, 0) == 0, length > 0 {
            var buffer = [CChar](repeating: 0, count: length)
            if sysctl(&mib, UInt32(mib.count), &buffer, &length, nil, 0) == 0 {
                argv0 = buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
            }
        }
#else
        if let first = CommandLine.arguments.first {
            if let resolved = realpath(first, nil) {
                argv0 = String(cString: resolved)
                free(resolved)
            } else {
                argv0 = first
            }
        }
#endif
        guard let argv0, !argv0.isEmpty else {
            return getEnvSecure("_")
        }
        if argv0.hasPrefix("/") {
            return argv0
        }

        // Search PATH for an executable with this name
        if let path = getEnvSecure("PATH") {
            for directory in path.split(separator: ":", omittingEmptySubsequences: false) {
                guard let resolved = realpath("\(directory)/\(argv0)", nil) else {
                    continue
                }
                defer { free(resolved) }
                if access(resolved, X_OK) == 0 {
                    return String(cString: resolved)
                }
            }
        }

        // The shell sets `_` to the path of the program it started
        return getEnvSecure("_")
    }
#endif
}

extension Platform {
    #if canImport(Darwin) || canImport(_FoundationDarwinExtras)
    private static var cLocale: locale_t? { /* LC_C_LOCALE */ nil }
    #elseif os(Windows)
    private static let cLocale: _locale_t = {
        _create_locale(LC_ALL, "C")
    }()
    #elseif NO_C_LOCALE
    // No C locale
    #else
    private static let cLocale: locale_t = {
        newlocale(_stringshims_LC_ALL_MASK(), "C", locale_t(bitPattern: 0))!
    }()
    #endif

    public static func strncasecmp_clocale(_ s1: UnsafePointer<UInt8>, _ s2: UnsafePointer<UInt8>, _ n: Int) -> Int32 {
        #if os(Windows)
        return _strnicmp_l(s1, s2, n, Self.cLocale);
        #elseif NO_LOCALIZATION
        return strncasecmp(s1, s2, n);
        #else
        return strncasecmp_l(s1, s2, n, Self.cLocale);
        #endif
    }

    public static func strtod_clocale(_ nptr: UnsafePointer<UInt8>, _ endptr: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Double {
        #if os(Windows)
        return _strtod_l(nptr, endptr, Self.cLocale)
        #elseif NO_LOCALIZATION || os(OpenBSD)
        return strtod(nptr, endptr);
        #else
        return strtod_l(nptr, endptr, Self.cLocale)
        #endif
    }

    public static func strtof_clocale(_ nptr: UnsafePointer<UInt8>, _ endptr: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Float {
        #if os(Windows)
        return _strtof_l(nptr, endptr, Self.cLocale)
        #elseif NO_LOCALIZATION || os(OpenBSD)
        return strtof(nptr, endptr);
        #else
        return strtof_l(nptr, endptr, Self.cLocale)
        #endif
    }
    
#if canImport(Darwin)
    static let calloc = Darwin.calloc
    static let malloc = Darwin.malloc
    static let free = Darwin.free
    static let memset = Darwin.memset
    static let memcpy = Darwin.memcpy
    static let memcmp = Darwin.memcmp
#elseif os(Windows)
    static let calloc = ucrt.calloc
    static let malloc = ucrt.malloc
    static let free = ucrt.free
    static let memset = ucrt.memset
    static let memcpy = ucrt.memcpy
    static let memcmp = ucrt.memcmp
#elseif canImport(Bionic)
    static let calloc = Bionic.calloc
    static let malloc = Bionic.malloc
    static let free = Bionic.free
    static let memset = Bionic.memset
    static let memcpy = Bionic.memcpy
    static let memcmp = Bionic.memcmp
#elseif canImport(Glibc)
    static let calloc = Glibc.calloc
    static let malloc = Glibc.malloc
    static let free = Glibc.free
    static let memset = Glibc.memset
    static let memcpy = Glibc.memcpy
    static let memcmp = Glibc.memcmp
#elseif canImport(Musl)
    static let calloc = Musl.calloc
    static let malloc = Musl.malloc
    static let free = Musl.free
    static let memset = Musl.memset
    static let memcpy = Musl.memcpy
    static let memcmp = Musl.memcmp
#elseif canImport(WASILibc)
    static let calloc = WASILibc.calloc
    static let malloc = WASILibc.malloc
    static let free = WASILibc.free
    static let memset = WASILibc.memset
    static let memcpy = WASILibc.memcpy
    static let memcmp = WASILibc.memcmp
#elseif canImport(EmscriptenLibc)
    static let calloc = EmscriptenLibc.calloc
    static let malloc = EmscriptenLibc.malloc
    static let free = EmscriptenLibc.free
    static let memset = EmscriptenLibc.memset
    static let memcpy = EmscriptenLibc.memcpy
    static let memcmp = EmscriptenLibc.memcmp
#elseif canImport(_FoundationDarwinExtras)
    static let memset = _FoundationDarwinExtras.memset
    static let memcpy = _FoundationDarwinExtras.memcpy
    static let memcmp = _FoundationDarwinExtras.memcmp
#elseif canImport(_FoundationEmbeddedExtras)
    static let calloc = _FoundationEmbeddedExtras.calloc
    static let malloc = _FoundationEmbeddedExtras.malloc
    static let memcmp = _FoundationEmbeddedExtras.memcmp
#elseif !NO_CSHIMS
    // Fall back to the imported C headers
    static let calloc = _FoundationCShims.calloc
    static let malloc = _FoundationCShims.malloc
    static let free = _FoundationCShims.free
    static let memset = _FoundationCShims.memset
    static let memcpy = _FoundationCShims.memcpy
    static let memcmp = _FoundationCShims.memcmp
#endif
}
