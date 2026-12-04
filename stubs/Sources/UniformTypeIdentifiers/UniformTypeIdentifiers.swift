// STUB (Linux type-check only) for Apple's UniformTypeIdentifiers. macOS 14 SDK shape.
@_exported import Foundation

public struct UTType: Hashable, Codable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public init?(_ identifier: String) {}
    public init?(filenameExtension: String) {}
    public init?(filenameExtension: String, conformingTo supertype: UTType) {}
    public init?(mimeType: String) {}
    public init?(mimeType: String, conformingTo supertype: UTType) {}
    public init(exportedAs identifier: String, conformingTo parentType: UTType? = nil) {}
    public init(importedAs identifier: String, conformingTo parentType: UTType? = nil) {}
    public static func types(tag: String, tagClass: UTTagClass, conformingTo supertype: UTType?) -> [UTType] { [] }
    public var identifier: String { "" }
    public var preferredFilenameExtension: String? { nil }
    public var preferredMIMEType: String? { nil }
    public var localizedDescription: String? { nil }
    public var isDynamic: Bool { false }
    public var isDeclared: Bool { true }
    public var isPublic: Bool { true }
    public var supertypes: Set<UTType> { [] }
    public func conforms(to type: UTType) -> Bool { false }
    public func isSupertype(of type: UTType) -> Bool { false }
    public func isSubtype(of type: UTType) -> Bool { false }
    public var description: String { "" }
    public var debugDescription: String { "" }

    public static let item = UTType("public.item")!
    public static let content = UTType("public.content")!
    public static let compositeContent = UTType("public.composite-content")!
    public static let data = UTType("public.data")!
    public static let directory = UTType("public.directory")!
    public static let folder = UTType("public.folder")!
    public static let volume = UTType("public.volume")!
    public static let package = UTType("com.apple.package")!
    public static let bundle = UTType("com.apple.bundle")!
    public static let application = UTType("com.apple.application")!
    public static let applicationBundle = UTType("com.apple.application-bundle")!
    public static let executable = UTType("public.executable")!
    public static let unixExecutable = UTType("public.unix-executable")!
    public static let aliasFile = UTType("com.apple.alias-file")!
    public static let symbolicLink = UTType("public.symlink")!
    public static let resolvable = UTType("com.apple.resolvable")!
    public static let url = UTType("public.url")!
    public static let fileURL = UTType("public.file-url")!
    public static let text = UTType("public.text")!
    public static let plainText = UTType("public.plain-text")!
    public static let utf8PlainText = UTType("public.utf8-plain-text")!
    public static let json = UTType("public.json")!
    public static let xml = UTType("public.xml")!
    public static let propertyList = UTType("com.apple.property-list")!
    public static let sourceCode = UTType("public.source-code")!
    public static let script = UTType("public.script")!
    public static let shellScript = UTType("public.shell-script")!
    public static let pythonScript = UTType("public.python-script")!
    public static let image = UTType("public.image")!
    public static let png = UTType("public.png")!
    public static let jpeg = UTType("public.jpeg")!
    public static let gif = UTType("com.compuserve.gif")!
    public static let tiff = UTType("public.tiff")!
    public static let heic = UTType("public.heic")!
    public static let webP = UTType("org.webmproject.webp")!
    public static let icns = UTType("com.apple.icns")!
    public static let svg = UTType("public.svg-image")!
    public static let pdf = UTType("com.adobe.pdf")!
    public static let movie = UTType("public.movie")!
    public static let audio = UTType("public.audio")!
    public static let archive = UTType("public.archive")!
    public static let zip = UTType("public.zip-archive")!
    public static let html = UTType("public.html")!
}
public struct UTTagClass: RawRepresentable, Hashable, Sendable {
    public var rawValue: String; public init(rawValue: String) { self.rawValue = rawValue }
    public static let filenameExtension = UTTagClass(rawValue: "public.filename-extension"), mimeType = UTTagClass(rawValue: "public.mime-type")
}

extension URL {
    public func appendingPathComponent(_ partialName: String, conformingTo contentType: UTType) -> URL { self }
    public func appendingPathExtension(for contentType: UTType) -> URL { self }
}

extension NSItemProvider {
    public convenience init(contentsOf fileURL: URL, contentType: UTType?, openInPlace: Bool = false, coordinated: Bool = false, visibility: NSItemProvider.RepresentationVisibility = .all) { self.init() }
    public var registeredContentTypes: [UTType] { [] }
    public func registeredContentTypes(conformingTo contentType: UTType) -> [UTType] { [] }
    @discardableResult public func loadDataRepresentation(for contentType: UTType, completionHandler: @escaping @Sendable (Data?, Error?) -> Void) -> Progress { fatalError() }
    @discardableResult public func loadFileRepresentation(for contentType: UTType, openInPlace: Bool = false, completionHandler: @escaping @Sendable (URL?, Bool, Error?) -> Void) -> Progress { fatalError() }
    public func registerDataRepresentation(for contentType: UTType, visibility: NSItemProvider.RepresentationVisibility = .all, loadHandler: @escaping @Sendable (@escaping (Data?, Error?) -> Void) -> Progress?) {}
}
