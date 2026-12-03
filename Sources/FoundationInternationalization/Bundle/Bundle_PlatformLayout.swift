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

/// The platform conventions that decide where a bundle keeps its executable, and how to find a bundle from an executable.
///
/// The cases are values and not compile-time conditions, so the rules of every platform can be tested on any platform. Use `current` for the platform that the code runs on.
enum BundlePlatformLayout : Sendable, Equatable {
    /// Platforms with Mach-O executables.
    case apple
    case windows
    case linux
    case android
    /// The BSDs and WASI.
    case otherUnix

    static var current: BundlePlatformLayout {
#if canImport(Darwin) || targetEnvironment(exclaveKit)
        .apple
#elseif os(Windows)
        .windows
#elseif os(Android)
        .android
#elseif os(Linux)
        .linux
#else
        .otherUnix
#endif
    }

    // MARK: - Capabilities

    /// FHS bundles are `<prefix>/share/<name>.resources`, with the executable in the `bin`, `sbin` or `lib` directory of the prefix. They are supported on Unix platforms other than Android.
    var supportsFHSBundles: Bool {
        switch self {
        case .linux, .otherUnix: true
        case .apple, .windows, .android: false
        }
    }

    /// Freestanding bundles do not have to follow the layout of a Mach-O bundle. Every platform other than the Apple platforms supports them.
    var supportsFreestandingBundles: Bool {
        self != .apple
    }

    // MARK: - Executable names

    /// The file names to try, in order, for an executable called `name` in one directory.
    ///
    /// On Windows, a name that already ends in `.dll` or `.exe` does not get that extension added again.
    func executableFileNames(for name: String) -> [String] {
        switch self {
        case .apple:
            return [name]
        case .windows:
            var result = [name]
            let lowercased = name.lowercased()
            if !lowercased.hasSuffix(".dll") {
                result.append(name + ".dll")
            }
            if !lowercased.hasSuffix(".exe") {
                result.append(name + ".exe")
            }
            return result
        case .linux, .android, .otherUnix:
            return [name, "lib\(name).so"]
        }
    }

    // MARK: - FHS bundles

    /// Whether `bundlePath` has the form `<anywhere>/share/<name>.resources`.
    func isFHSInstalledBundle(atPath bundlePath: String) -> Bool {
        guard supportsFHSBundles else {
            return false
        }
        return bundlePath.pathExtension == "resources" && bundlePath.deletingLastPathComponent().lastPathComponent == "share"
    }

    /// The directories of the prefix that are searched for the executable of an FHS bundle, in order.
    func fhsExecutableDirectories(forBundleAtPath bundlePath: String) -> [String] {
        let prefix = bundlePath.deletingLastPathComponent().deletingLastPathComponent()
        var names = ["bin", "sbin"]
        if self == .linux {
            // lib64 or lib32 comes before lib
            names.append(MemoryLayout<Int>.size == 8 ? "lib64" : "lib32")
        }
        names.append("lib")
        return names.map { prefix.appendingPathComponent($0) }
    }

    /// The directory that holds the executables of an FHS bundle that has its own directory: `<prefix>/libexec/<name>.executables`.
    func fhsExecutablesDirectory(forBundleAtPath bundlePath: String) -> String {
        let name = bundlePath.lastPathComponent.deletingPathExtension()
        let prefix = bundlePath.deletingLastPathComponent().deletingLastPathComponent()
        return prefix.appendingPathComponent("libexec").appendingPathComponent(name + ".executables")
    }

    // MARK: - Finding a bundle from an executable

    /// On Windows, `foo.exe` and `foo.dll` have a bundle called `foo.resources` next to them. Returns the path of that directory, if `exists` says that it exists.
    func siblingResourcesBundlePath(forExecutablePath path: String, exists: (String) -> Bool) -> String? {
        guard self == .windows else {
            return nil
        }

        let lowercased = path.lowercased()
        guard path.count >= 5, lowercased.hasSuffix(".dll") || lowercased.hasSuffix(".exe") else {
            return nil
        }

        let candidate = String(path.dropLast(4)) + ".resources"
        return exists(candidate) ? candidate : nil
    }

    /// On Windows, the frameworks of an executable can be in the `Frameworks` or `PrivateFrameworks` directory next to the directory of the executable. Returns the paths to check, in order.
    func frameworkCandidatePaths(forExecutablePath path: String) -> [String] {
        guard self == .windows else {
            return []
        }

        let name = path.lastPathComponent.deletingPathExtension()
        let sibling = path.deletingLastPathComponent().deletingLastPathComponent()
        return ["Frameworks", "PrivateFrameworks"].map {
            sibling.appendingPathComponent($0).appendingPathComponent(name + ".framework")
        }
    }
}

