// Copyright (c) 2020 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//

#if canImport(TestSupport)
import TestSupport
#endif

#if FOUNDATION_FRAMEWORK
@_spi(Localization) @testable import Foundation
import Foundation_Private.NSBundle
import Testing
#elseif canImport(FoundationInternationalization)
@testable import FoundationEssentials
@testable import FoundationInternationalization
import Testing
#endif // FOUNDATION_FRAMEWORK

/// A property list value that encodes the loosely typed values the builders accept.
private struct BundleBuilderPropertyListValue : Encodable {
    let value: Any

    func encode(to encoder: Encoder) throws {
        switch value {
        case let v as Bool: try v.encode(to: encoder)
        case let v as Int: try v.encode(to: encoder)
        case let v as Double: try v.encode(to: encoder)
        case let v as String: try v.encode(to: encoder)
        // Data and Date have to go through a container, because the encoder writes them as a property list data and date there. Their own `encode(to:)` writes an array of bytes and a number.
        case let v as Data:
            var container = encoder.singleValueContainer()
            try container.encode(v)
        case let v as Date:
            var container = encoder.singleValueContainer()
            try container.encode(v)
        case let v as [String : Any]: try v.mapValues { BundleBuilderPropertyListValue(value: $0) }.encode(to: encoder)
        case let v as [Any]: try v.map { BundleBuilderPropertyListValue(value: $0) }.encode(to: encoder)
        default:
            throw EncodingError.invalidValue(value, EncodingError.Context(codingPath: encoder.codingPath, debugDescription: "Unsupported property list value of type \(type(of: value))"))
        }
    }
}

func encodeBundleBuilderPropertyList(_ propertyList: Any, format: PropertyListDecoder.PropertyListFormat) throws -> Data {
    let encoder = PropertyListEncoder()
    encoder.outputFormat = format
    return try encoder.encode(BundleBuilderPropertyListValue(value: propertyList))
}

struct KeyValuePair {
    let key : String
    let value : Any
}

infix operator => : AssignmentPrecedence
func => (left: String, right: Any) -> KeyValuePair {
    KeyValuePair(key: left, value: right)
}

private protocol Buildable {
    func build(in directoryURL: URL) throws
}

struct BundleBuilder {
    let contents: [BundleTopLevelBuilder.BundleTopLevelComponent]
    init(@BundleTopLevelBuilder makeTopLevel: () -> [BundleTopLevelBuilder.BundleTopLevelComponent]) {
        self.contents = makeTopLevel()
    }

    init(contents: [BundleTopLevelBuilder.BundleTopLevelComponent]) {
        self.contents = contents
    }

    /// A bundle with the directory layout `layout`, which holds `resources` in its resources directory. A wrapper layout holds the wrapped bundle in `Wrapper/<wrappedName>`.
    init(layout: BundleTestLayout, wrappedName: String = BundleTestLayout.wrappedBundleName, infoPlist: [String : Any]? = nil, resources: [BundleResourcesBuilder.ResourcesComponent]) {
        var inner: [BundleTopLevelBuilder.BundleTopLevelComponent] = []
        if let infoPlist {
            inner.append(.infoPlist(InfoPlist(style: layout.infoPlistStyle, contents: infoPlist)))
        }
        inner.append(.resources(Resources(style: layout.resourcesStyle, components: resources)))

        if layout.isWrapper {
            self.init(contents: [.wrapper(BundleWrapper(wrappedName, contents: inner))])
        } else {
            self.init(contents: inner)
        }
    }

    /// The same, with the resources written as a result builder.
    init(layout: BundleTestLayout, wrappedName: String = BundleTestLayout.wrappedBundleName, infoPlist: [String : Any]? = nil, @BundleResourcesBuilder resources: () -> [BundleResourcesBuilder.ResourcesComponent]) {
        self.init(layout: layout, wrappedName: wrappedName, infoPlist: infoPlist, resources: resources())
    }

    func build(at url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)

        for item in contents {
            try item.build(in: url)
        }
    }

#if FOUNDATION_FRAMEWORK
    func test(unique: Bool = false, options: CFBundleCreateOptions = [], folderName: String? = nil, _ tester: (Bundle) throws -> Void) throws {
        let temp = FileManager.default.bundleTestTemporaryDirectory.appendingPathComponent(UUID().uuidString)

        let destination: URL
        if let folderName {
            destination = temp.appendingPathComponent(folderName)
        } else {
            destination = temp
        }

        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        defer {
            // Clean up temp instead of destination because it's at least one
            // level higher in the hierarchy:
            try? FileManager.default.removeItem(at: temp)
        }

        try self.build(at: destination)

        let bundle : Bundle
        if unique {
            bundle = Bundle._uniqueBundle(with: destination, options: options)
        } else if !options.isEmpty {
            preconditionFailure("Specifying bundle creation options requires a unique bundle")
        } else {
            bundle = Bundle(url: destination)!
        }
        try tester(bundle)
    }
    
#endif // FOUNDATION_FRAMEWORK
#if !FOUNDATION_FRAMEWORK
    func test(unique: Bool = false, folderName: String? = nil, _ tester: (Bundle) throws -> Void) throws {
        let temp = FileManager.default.bundleTestTemporaryDirectory.appendingPathComponent(UUID().uuidString)

        let destination: URL
        if let folderName {
            destination = temp.appendingPathComponent(folderName)
        } else {
            destination = temp
        }

        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: temp)
        }

        try self.build(at: destination)

        let bundle = try #require(unique ? Bundle.uniqueBundle(url: destination) : Bundle(url: destination))
        try tester(bundle)
    }
#endif // !FOUNDATION_FRAMEWORK

    func testPath(_ tester: (String) throws -> Void) throws {
        let temp = FileManager.default.bundleTestTemporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: temp)
        }
        
        try self.build(at: temp)
        try tester(temp.path)
    }
    
    func testURL(_ tester: (URL) throws -> Void) throws {
        try testPath { str in
            try tester(URL(filePath: str, directoryHint: .isDirectory))
        }
    }

    /// The same as `testURL(folderName:)`, with the path of the bundle without a trailing slash.
    func testPath(folderName: String, _ tester: (String) throws -> Void) throws {
        try testURL(folderName: folderName) { url in
            try tester(url.path)
        }
    }

    /// Builds the bundle at `<temporary directory>/<folderName>` and passes its URL, without creating a `Bundle`. The directory that holds the bundle is empty otherwise, so the test can build more bundles or files next to the bundle, or before the bundle first reads its directories. The temporary directory is removed afterwards.
    func testURL(folderName: String, _ tester: (URL) throws -> Void) throws {
        let temp = FileManager.default.bundleTestTemporaryDirectory.appendingPathComponent(UUID().uuidString)
        let destination = temp.appendingPathComponent(folderName, isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: temp)
        }

        try self.build(at: destination)
        try tester(destination)
    }
    
#if FOUNDATION_FRAMEWORK
    func testUniqueCF(filteredKeyPaths: [String] = [], options: CFBundleCreateOptions = [], _ tester: (CFBundle) throws -> Void) throws {
        let temp = FileManager.default.bundleTestTemporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: temp)
        }

        try self.build(at: temp)

        let kpsAsSet = Set(filteredKeyPaths)
        let kpsAsCFSet = kpsAsSet as CFSet
        let bundle = _CFBundleCreateUniqueWithOptions(nil, temp as CFURL, kpsAsCFSet, options).takeRetainedValue()
        try tester(bundle)        
    }
#endif // FOUNDATION_FRAMEWORK
}

@resultBuilder
struct BundleTopLevelBuilder {
    typealias Component = BundleTopLevelComponent

    enum BundleTopLevelComponent : Buildable {
        case infoPlist(InfoPlist)
        case resources(Resources)
        case copiedFile(CopiedFile)
        case wrapper(BundleWrapper)

        func build(in directoryURL: URL) throws {
            switch self {
                case .infoPlist(let x): try x.build(in: directoryURL)
                case .resources(let x): try x.build(in: directoryURL)
                case .copiedFile(let x): try x.build(in: directoryURL)
                case .wrapper(let x): try x.build(in: directoryURL)
            }
        }
    }

    static func buildBlock(_ components: BundleTopLevelComponent...) -> [BundleTopLevelComponent] {
        return components
    }

    static func buildExpression(_ infoPlist: InfoPlist) -> BundleTopLevelComponent {
        return BundleTopLevelComponent.infoPlist(infoPlist)
    }

    static func buildExpression(_ resources: Resources) -> BundleTopLevelComponent {
        return BundleTopLevelComponent.resources(resources)
    }

    static func buildExpression(_ copiedFile: CopiedFile) -> BundleTopLevelComponent {
        return BundleTopLevelComponent.copiedFile(copiedFile)
    }

    static func buildExpression(_ wrapper: BundleWrapper) -> BundleTopLevelComponent {
        return BundleTopLevelComponent.wrapper(wrapper)
    }
}

struct InfoPlist : Buildable {
    enum Style {
        /// <url>/Contents/Info.plist
        case contents
        
        /// <url>/Info.plist
        case flat

        /// <url>/Resources/Info.plist - where an old-style bundle keeps its Info.plist
        case resources

        /// <url>/Support Files/Info.plist
        case supportFiles

        var appendingPath: String? {
            switch self {
            case .flat: return nil
            case .contents: return "Contents"
            case .resources: return "Resources"
            case .supportFiles: return "Support Files"
            }
        }
    }
    
    let contents: [String:Any]
    let style: Style
    
    init(style: Style = .contents, @DictionaryBuilder _ contentsClosure: () -> [String:Any]) {
        self.style = style
        self.contents = contentsClosure()
    }

    init(style: Style = .contents, contents: [String:Any]) {
        self.style = style
        self.contents = contents
    }

    func build(in directoryURL: URL) throws {
        let contentsURL = if let appending = style.appendingPath {
            directoryURL.appending(path: appending, directoryHint: .isDirectory)
        } else {
            directoryURL
        }
        try FileManager.default.createDirectory(at: contentsURL, withIntermediateDirectories: true)

        let url = contentsURL.appending(component: "Info.plist", directoryHint: .notDirectory)
        let data = try encodeBundleBuilderPropertyList(contents, format: .binary)
        try data.write(to: url)
    }
}

struct Resources : Buildable {
    enum Style {
        /// Empty directory of supplied name
        case directory(String)
        
        /// Use the current directory
        case flat
        
        /// <url>/Contents/Resources
        case contentsResources
        
        /// <url>/Resources
        case oldStyle

        /// <url>/Support Files/Resources
        case supportFilesResources

        var appendingPath: String? {
            switch self {
            case .directory(let path): return path
            case .flat: return nil
            case .contentsResources: return "Contents/Resources"
            case .oldStyle: return "Resources"
            case .supportFilesResources: return "Support Files/Resources"
            }
        }
    }
    
    let contents: [BundleResourcesBuilder.ResourcesComponent]
    let style: Style
    init(style: Style = .contentsResources, @BundleResourcesBuilder _ contentsClosure: () -> [BundleResourcesBuilder.ResourcesComponent]) {
        self.style = style
        self.contents = contentsClosure()
    }

    init(style: Style = .contentsResources, components: [BundleResourcesBuilder.ResourcesComponent]) {
        self.style = style
        self.contents = components
    }

    func build(in directoryURL: URL) throws {
        let url = if let path = style.appendingPath {
            directoryURL.appending(path: path, directoryHint: .isDirectory)
        } else {
            directoryURL
        }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)

        for item in contents {
            try item.build(in: url)
        }
    }
}

struct LProj : Buildable {
    let localization : String
    let contents: [BundleResourcesBuilder.ResourcesComponent]
    init(_ localization: String, @BundleResourcesBuilder _ contentsClosure: () -> [BundleResourcesBuilder.ResourcesComponent]) {
        self.localization = localization
        self.contents = contentsClosure()
    }

    init(_ localization: String, components: [BundleResourcesBuilder.ResourcesComponent]) {
        self.localization = localization
        self.contents = components
    }

    func build(in directoryURL: URL) throws {
        let url = directoryURL.appending(path: localization + ".lproj", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)

        for item in contents {
            try item.build(in: url)
        }
    }
}

struct LocTable : Buildable {
    let name: String
    let format: PropertyListDecoder.PropertyListFormat
    let contents: [String : [String : Any]]
    /// When set, written as the `LocProvenance` dictionary instead of the one computed from `contents`. Use this to build malformed loctables.
    let provenance: [String:Int]?
    
    init(_ name: String, format: PropertyListDecoder.PropertyListFormat = .binary, provenance: [String : Int]? = nil, @DictionaryBuilder contentsClosure: () -> [String : Any]) {
        self.name = name
        self.format = format
        self.provenance = provenance
        self.contents = contentsClosure() as! [String:[String:Any]]
    }

    init(_ name: String, format: PropertyListDecoder.PropertyListFormat = .binary, provenance: [String : Int]? = nil, contents: [String : [String : Any]]) {
        self.name = name
        self.format = format
        self.provenance = provenance
        self.contents = contents
    }

    func build(in directoryURL: URL) throws {
        let url = directoryURL.appending(path: name + ".loctable", directoryHint: .notDirectory)

        var anyHasStrings = false
        var anyHasDicts = false
        var provenance = [String:Int]()
        for (language, d) in contents {
            var hasStrings = false
            var hasDicts = false
            for (_, value) in d {
                if value is String { hasStrings = true; anyHasStrings = true }
                if value is Dictionary<AnyHashable,Any> { hasDicts = true; anyHasDicts = true }
            }
            // TODO: Use constants
            provenance[language] = (hasStrings ? 1 : 0) + (hasDicts ? 2 : 0)
        }
        provenance["none"] = (anyHasStrings ? 0 : 1) + (anyHasDicts ? 0 : 2)

        var loctable = contents
        loctable["LocProvenance"] = self.provenance ?? provenance

        let data = try encodeBundleBuilderPropertyList(loctable, format: format)
        try data.write(to: url)
    }
}

struct StringsTable : Buildable {
    let name: String
    let format: PropertyListDecoder.PropertyListFormat
    let contents: [String:String]
    init(_ name: String, format: PropertyListDecoder.PropertyListFormat = .binary, @DictionaryBuilder contentsClosure: () -> [String:Any]) {
        self.name = name
        self.format = format
        self.contents = contentsClosure() as! [String:String]
    }

    init(_ name: String, format: PropertyListDecoder.PropertyListFormat = .binary, contents: [String : String]) {
        self.name = name
        self.format = format
        self.contents = contents
    }

    func build(in directoryURL: URL) throws {
        let url = directoryURL.appending(path: name + ".strings", directoryHint: .notDirectory)
        let data = try encodeBundleBuilderPropertyList(contents, format: format)
        try data.write(to: url)
    }
}

struct StringsDictTable : Buildable {
    let name: String
    let format: PropertyListDecoder.PropertyListFormat
    let contents: [String:Any]
    init(_ name: String, format: PropertyListDecoder.PropertyListFormat = .binary, @DictionaryBuilder contentsClosure: () -> [String:Any]) {
        self.name = name
        self.format = format
        self.contents = contentsClosure()
    }

    init(_ name: String, format: PropertyListDecoder.PropertyListFormat = .binary, contents: [String : Any]) {
        self.name = name
        self.format = format
        self.contents = contents
    }

    func build(in directoryURL: URL) throws {
        let url = directoryURL.appending(path: name + ".stringsdict", directoryHint: .notDirectory)
        let data = try encodeBundleBuilderPropertyList(contents, format: format)
        try data.write(to: url)
    }
}

struct PlainTextFile : Buildable {
    let name: String
    let contents: String
    
    /// A `nil` contents means to use `name` as the contents. Pass an empty string if you want an empty file.
    init(_ name: String, contents: String? = nil) {
        self.name = name
        self.contents = contents ?? name
    }
    
    func build(in directoryURL: URL) throws {
        let url = directoryURL.appending(path: name, directoryHint: .notDirectory)
        let data = contents.data(using: .utf8)!
        try data.write(to: url)
    }
}

/// A file with exactly the bytes given. Use this for files that the other builders cannot write, such as malformed tables.
struct DataFile : Buildable {
    let name: String
    let contents: Data

    init(_ name: String, contents: Data) {
        self.name = name
        self.contents = contents
    }

    /// A file that holds `propertyList` as a binary property list.
    init(_ name: String, propertyList: Any) {
        self.name = name
        self.contents = try! encodeBundleBuilderPropertyList(propertyList, format: .binary)
    }

    func build(in directoryURL: URL) throws {
        let url = directoryURL.appending(path: name, directoryHint: .notDirectory)
        try contents.write(to: url)
    }
}

/// Creates a subdirectory.
struct ResourceSubdirectory : Buildable {
    let name: String

    init(_ name: String) {
        self.name = name
    }
    
    func build(in directoryURL: URL) throws {
        let url = directoryURL.appending(path: name, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
}

/// Empty files at the relative paths given. The directories in the paths are created as needed.
struct EmptyFiles : Buildable {
    let paths: [String]

    init(_ paths: [String]) {
        self.paths = paths
    }

    func build(in directoryURL: URL) throws {
        for path in paths {
            let url = directoryURL.appending(path: path, directoryHint: .notDirectory)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: url)
        }
    }
}

/// The directory layouts of a bundle on disk.
enum BundleTestLayout : String, CaseIterable, Sendable {
    /// <bundle>/Resources
    case oldStyleResources = "resources"
    /// <bundle>/Support Files/Resources
    case supportFiles = "support"
    /// <bundle>/Contents/Resources
    case contentsResources = "contents"
    /// Everything in <bundle>
    case flat
    /// <bundle>/WrappedBundle links to <bundle>/Wrapper/<wrapped bundle>, which is a flat bundle
    case flatWrapper = "wrapperFlat"
    /// <bundle>/WrappedBundle links to <bundle>/Wrapper/<wrapped bundle>, which has Contents/Resources
    case contentsResourcesWrapper = "wrapperContents"

    /// The name of the bundle directory that tests use for this layout, for example `flat.bundle`.
    var bundleName: String {
        rawValue + ".bundle"
    }

    /// Where the `Info.plist` goes. For a wrapper layout, this is for the wrapped bundle. The `Info.plist` has to sit where each layout expects it, otherwise the layout is detected from the directories that the `Info.plist` created rather than the one under test.
    var infoPlistStyle: InfoPlist.Style {
        switch self {
        case .oldStyleResources: .resources
        case .supportFiles: .supportFiles
        case .contentsResources, .contentsResourcesWrapper: .contents
        case .flat, .flatWrapper: .flat
        }
    }

    /// Where the resources go. For a wrapper layout, this is for the wrapped bundle.
    var resourcesStyle: Resources.Style {
        switch self {
        case .oldStyleResources: .oldStyle
        case .supportFiles: .supportFilesResources
        case .contentsResources, .contentsResourcesWrapper: .contentsResources
        case .flat, .flatWrapper: .flat
        }
    }

    /// The resources directory that the bundle reports, relative to the bundle directory. For a wrapper layout, it is in the wrapped bundle.
    func relativeResourceDirectory(wrappedName: String = BundleTestLayout.wrappedBundleName) -> String {
        let inBundle: String = switch self {
        case .oldStyleResources: "Resources"
        case .supportFiles: "Support Files/Resources"
        case .contentsResources, .contentsResourcesWrapper: "Contents/Resources"
        case .flat, .flatWrapper: ""
        }
        guard isWrapper else {
            return inBundle
        }
        let wrapped = "Wrapper/" + wrappedName
        return inBundle.isEmpty ? wrapped : wrapped + "/" + inBundle
    }

    /// The layouts that the tests can build on this platform. A wrapper bundle needs a symbolic link.
    static let supported: [BundleTestLayout] = {
#if os(Windows)
        allCases.filter { !$0.isWrapper }
#else
        allCases
#endif
    }()

    /// The layouts that need a symbolic link.
    var isWrapper: Bool {
        switch self {
        case .flatWrapper, .contentsResourcesWrapper: true
        case .oldStyleResources, .supportFiles, .contentsResources, .flat: false
        }
    }

    /// The name of the bundle inside `Wrapper` unless the test says otherwise.
    static let wrappedBundleName = "Wrapped.bundle"
}

/// The `Wrapper` directory and the `WrappedBundle` symbolic link of a wrapper bundle. The `contents` are built inside the wrapped bundle, `Wrapper/<wrappedName>`.
struct BundleWrapper : Buildable {
    let wrappedName: String?
    let linkDestination: String
    let contents: [BundleTopLevelBuilder.BundleTopLevelComponent]

    /// The link points to `Wrapper/<wrappedName>` unless `linkTo` says otherwise.
    init(_ wrappedName: String, linkTo linkDestination: String? = nil, contents: [BundleTopLevelBuilder.BundleTopLevelComponent]) {
        self.wrappedName = wrappedName
        self.linkDestination = linkDestination ?? "Wrapper/\(wrappedName)"
        self.contents = contents
    }

    init(_ wrappedName: String, linkTo linkDestination: String? = nil, @BundleTopLevelBuilder _ contentsClosure: () -> [BundleTopLevelBuilder.BundleTopLevelComponent]) {
        self.init(wrappedName, linkTo: linkDestination, contents: contentsClosure())
    }

    /// An empty `Wrapper` directory, with a link to somewhere else.
    init(linkTo linkDestination: String) {
        self.wrappedName = nil
        self.linkDestination = linkDestination
        self.contents = []
    }

    func build(in directoryURL: URL) throws {
        let wrapperURL = directoryURL.appending(path: "Wrapper", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: wrapperURL, withIntermediateDirectories: true)

        if let wrappedName {
            let wrappedURL = wrapperURL.appending(path: wrappedName, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: wrappedURL, withIntermediateDirectories: true)
            for item in contents {
                try item.build(in: wrappedURL)
            }
        }

        let linkURL = directoryURL.appending(path: "WrappedBundle", directoryHint: .notDirectory)
        try FileManager.default.createSymbolicLink(atPath: linkURL.path, withDestinationPath: linkDestination)
    }
}

/// Copies a file from a source URL into a location that is relative to the
/// built bundle's root URL.
struct CopiedFile : Buildable {
    let relativeLocation: String
    let sourceURL: URL

    init(from sourceURL: URL, toRelativeLocation relativeLocation: String) {
        self.relativeLocation = relativeLocation
        self.sourceURL = sourceURL
    }

    func build(in directoryURL: URL) throws {
        guard FileManager.default.fileExists(atPath: sourceURL.path) else {
            throw BundleBuilderError.providedURLNotPointingToFile(sourceURL)
        }

        let destinationURL = directoryURL
            .appendingPathComponent(relativeLocation)
            .appendingPathComponent(sourceURL.lastPathComponent)

        let folderURL = destinationURL.deletingLastPathComponent()

        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)

        try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
    }
}

enum BundleBuilderError: Error, CustomStringConvertible{
    case providedURLNotPointingToFile(URL)

    var description: String {
        switch self {
        case .providedURLNotPointingToFile(let url):
            "The provided URL \(url.path) does not point to an accessible resource on disk."
        }
    }
}

@resultBuilder
struct BundleResourcesBuilder {
    typealias Component = ResourcesComponent

    enum ResourcesComponent : Buildable {
        case lproj(LProj)
        case loctable(LocTable)
        case stringsTable(StringsTable)
        case stringsDictTable(StringsDictTable)
        case plainTextFile(PlainTextFile)
        case dataFile(DataFile)
        case resourceSubdirectory(ResourceSubdirectory)
        case emptyFiles(EmptyFiles)

        func build(in directoryURL: URL) throws {
            switch self {
                case .lproj(let x): try x.build(in: directoryURL)
                case .loctable(let x): try x.build(in: directoryURL)
                case .stringsTable(let x): try x.build(in: directoryURL)
                case .stringsDictTable(let x): try x.build(in: directoryURL)
                case .plainTextFile(let x): try x.build(in: directoryURL)
                case .dataFile(let x): try x.build(in: directoryURL)
                case .resourceSubdirectory(let x): try x.build(in: directoryURL)
                case .emptyFiles(let x): try x.build(in: directoryURL)
            }
        }
    }

    static func buildBlock(_ components: ResourcesComponent...) -> [ResourcesComponent] {
        return components
    }

    static func buildExpression(_ lproj: LProj) -> ResourcesComponent {
        return ResourcesComponent.lproj(lproj)
    }

    static func buildExpression(_ loctable: LocTable) -> ResourcesComponent {
        return ResourcesComponent.loctable(loctable)
    }

    static func buildExpression(_ stringsTable: StringsTable) -> ResourcesComponent {
        return ResourcesComponent.stringsTable(stringsTable)
    }

    static func buildExpression(_ stringsDictTable: StringsDictTable) -> ResourcesComponent {
        return ResourcesComponent.stringsDictTable(stringsDictTable)
    }

    static func buildExpression(_ bundleFile: PlainTextFile) -> ResourcesComponent {
        return ResourcesComponent.plainTextFile(bundleFile)
    }

    static func buildExpression(_ dataFile: DataFile) -> ResourcesComponent {
        return ResourcesComponent.dataFile(dataFile)
    }

    static func buildExpression(_ resourceSubdirectory: ResourceSubdirectory) -> ResourcesComponent {
        return ResourcesComponent.resourceSubdirectory(resourceSubdirectory)
    }

    static func buildExpression(_ emptyFiles: EmptyFiles) -> ResourcesComponent {
        return ResourcesComponent.emptyFiles(emptyFiles)
    }

    static func buildExpression(_ anyComponent: ResourcesComponent) -> ResourcesComponent {
        return anyComponent
    }
}

@resultBuilder
struct DictionaryBuilder {
    static func buildBlock(_ components: KeyValuePair...) -> [String:Any] {
        return Dictionary(uniqueKeysWithValues: components.map { ($0.key, $0.value )})
    }
}

#if FOUNDATION_FRAMEWORK
@Suite("Bundle Builder")
private struct BundleBuilderTests {
    @Test func buildAndRemove() throws {
        var url: URL?
        try BundleBuilder {
            InfoPlist {
                "CFBundleName" => "Test"
                "CFBundleIdentifier" => "com.apple.test"
            }
            Resources {
                ResourceSubdirectory("sub")
                PlainTextFile("sub/test", contents: "test")
                LProj("en") {
                    StringsTable("TestTable2") {
                        "Hello" => "World"
                        "ABC" => "XYZ"
                    }
                }
                LProj("uk") { }
                LocTable("TestTable1") {
                    "en" => [
                        "teststring1" : "teststring2",
                        "teststring3" : "teststring4"
                    ]
                    "uk" => [
                        "teststring1" : "teststring2.uk",
                        "teststring3" : "teststring4.uk"
                    ]
                }
            }
        }.test { bundle in
            #expect(bundle.infoDictionary as! [String:String] == [ "CFBundleName" : "Test", "CFBundleIdentifier" : "com.apple.test"])
            #expect(bundle.bundleIdentifier == "com.apple.test")
            #expect(bundle.localizations == [ "en", "uk" ])
            #expect(String(localized: "teststring1", table: "TestTable1", bundle: bundle) == "teststring2")
            #expect(String(localized: "teststring1", table: "TestTable1", bundle: bundle, localization: "uk") == "teststring2.uk")
            #expect(String(localized: "Hello", table: "TestTable2", bundle:bundle) == "World")

            let testFileURL = bundle.url(forResource: "test", withExtension: nil, subdirectory: "sub")
            #expect(testFileURL != nil)

            url = bundle.bundleURL
        }

        // The builder removes the bundle when the test is done
        #expect(FileManager.default.fileExists(atPath: url!.path) == false)
    }
}
#endif // FOUNDATION_FRAMEWORK

extension FileManager {
    /// The temporary directory, in the form that `Bundle(path:)` reports paths. On Windows, `Bundle(path:)` resolves the path, which replaces a drive made with `subst` by its target. The build bots use such a drive for the temporary directory.
    fileprivate var bundleTestTemporaryDirectory: URL {
#if os(Windows)
        temporaryDirectory.resolvingSymlinksInPath()
#else
        temporaryDirectory
#endif
    }
}
