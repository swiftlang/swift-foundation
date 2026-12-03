# Deprecate `String(utf8String:)` in favor of the standard library's validating initializers

* Proposal: [SF-NNNN](NNNN-deprecate-string-utf8string.md)
* Authors: [Nikita Tishakov](https://github.com/niktishakov)
* Review Manager: TBD
* Status: **Awaiting review**
* Implementation: [swiftlang/swift-corelibs-foundation#5690](https://github.com/swiftlang/swift-corelibs-foundation/pull/5690)
* Review: ([pitch](https://forums.swift.org/t/91298))

## Introduction

Deprecate the two remaining `String(utf8String:)` initializers in swift-corelibs-foundation, and point to `String(validatingCString:)` and `String(validating:as:)` from the standard library, which do the same work except for one byte (see Motivation).

## Motivation

`String(utf8String:)` was added as a counterpart of `NSString(utf8String:)`. Since [SE-0405](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0405-string-validating-initializers.md), the standard library has initializers with the same job and clearer names:

- `String(validatingCString:)` takes a null-terminated pointer and returns `nil` for invalid UTF-8.
- `String(validating:as:)` takes a sequence of code units and returns `nil` for invalid input.

The standard library initializers work without Foundation, and their names say what they do. When Foundation keeps a second name for the same work, new code has two ways to do one thing, and code moving from `NSString` keeps the older name.

In swift-corelibs-foundation, the pointer overload already calls `String(validatingCString:)` first, and only calls `NSString(utf8String:)` when that fails. The `[CChar]` overload cuts the array at the first null, calls `String(validating:as:)`, and falls back to `NSString(bytes:length:encoding:)`. The `String` and `inout CChar` overloads are already deprecated.

I compared both overloads with the standard library on every 1- and 2-byte input and on 1M random 3–6-byte inputs without zero bytes:

- Linux, Swift 6.4.1: the pointer overload gives the same result as `String(validatingCString:)` on every input. The `[CChar]` overload differs only on inputs with an `0xA9` byte that isn't part of a valid sequence: it returns a string with U+FFFD there, and the standard library returns `nil`.
- macOS 27.0.1 (Foundation.framework): both overloads differ in the same way, and only on those inputs.

The `0xA9` case comes from the CoreFoundation UTF-8 decoder, which lets this byte through for compatibility with existing apps (`CFBuiltinConverters.c`). It isn't valid UTF-8.

GitHub code search finds `String(utf8String:` in about 770 Swift files that don't also call `NSString(utf8String:)`, so a warning would reach real code.

## Proposed solution

Mark the pointer and `[CChar]` overloads deprecated in every language mode, as Foundation does for other deprecations. The pointer overload gets a rename fix-it:

```swift
// Before
let name = String(utf8String: pointer)

// After
let name = String(validatingCString: pointer)
```

The `[CChar]` overload gets a message instead of a fix-it, because the replacement needs the array cut at the first null. The message matches the one the standard library uses for its own deprecated `String(validatingCString: [CChar])`:

```swift
// Before
let name = String(utf8String: bytes)

// After
let end = bytes.firstIndex(of: 0) ?? bytes.endIndex
let name = String(validating: bytes[..<end], as: UTF8.self)
```

## Detailed design

```swift
extension String {
    /// Creates a string by copying the data from a given
    /// null-terminated C array of UTF8-encoded bytes.
    @available(*, deprecated, renamed: "String.init(validatingCString:)")
    public init?(utf8String bytes: UnsafePointer<CChar>)

    /// Creates a string by copying the data from a given
    /// null-terminated array of UTF8-encoded bytes.
    ///
    /// Unlike `String(validating:as:)`, this initializer accepts an `0xA9` byte that isn't part of a valid UTF-8 sequence and replaces it with U+FFFD.
    @_alwaysEmitIntoClient
    @available(*, deprecated, message: "Use String(validating: array, as: UTF8.self) instead, after truncating the null termination.")
    public init?(utf8String bytes: [CChar])
}
```

The behavior of both initializers doesn't change. `NSString(utf8String:)` isn't part of this proposal.

### Foundation on Apple platforms

Until the same change is made in Foundation.framework, the warning appears only on non-Apple platforms, so a package built for Linux and macOS sees it only on Linux.

Foundation.framework has the same two initializers, and the same change can be made there: @jmschonfeld offered to look into it once swift-corelibs-foundation deprecates them. There, both overloads accept the `0xA9` byte, so the documentation note would go on both. `String(validating:as:)` needs macOS 15, iOS 18, tvOS 18, watchOS 11 and visionOS 2. For older targets, `bytes.withUnsafeBufferPointer { String(validatingCString: $0.baseAddress!) }` works after checking that the array has a null.

## Source compatibility

Existing code gets a deprecation warning and keeps building. Code built with warnings as errors stops building until it moves to the new initializers.

Code that moves to the standard library initializers sees two differences:

- An `0xA9` byte that isn't part of a valid UTF-8 sequence makes the result `nil` instead of a string with U+FFFD. In swift-corelibs-foundation this only affects code that passes an array.
- With an array, `String(utf8String:)` stops the program when there's no null. The replacement above uses the whole array instead.

## Implications on adoption

The replacements are in the standard library, so code can move to them with no Foundation dependency and no new deployment target on Linux, Windows, Android and Wasm.

## Future directions

`NSString(utf8String:)` stays as it is. It could be looked at separately, since `NSString` code doesn't always have a `String` to move to.

## Alternatives considered

### Add `String(utf8String:)` to FoundationEssentials

swiftlang/swift-foundation#2430 added these initializers to FoundationEssentials. That keeps two names for the same work and adds API surface that the standard library already covers, so the PR was closed in favor of this proposal.

### Deprecate only in Swift 6 language mode

SE-0405 deprecated `String(validatingUTF8:)` only in Swift 6 language mode. Foundation doesn't usually tie deprecations to a language mode, so this proposal deprecates in every mode.

### Keep the `0xA9` exception in the replacement

The exception exists for compatibility with old apps, and the byte isn't valid UTF-8. The standard library initializers don't have it, and adding it would make them differ from their documentation. The documentation of the deprecated initializers mentions it instead.

## Acknowledgments

Thanks to @jmschonfeld for suggesting this direction in swiftlang/swift-foundation#2430 and for answering the pitch questions, to @glessard, who mentioned this deprecation during the SE-0405 pitch, and to @Karl, who noted there how close these names are.
