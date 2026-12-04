import Foundation

/// A shareable dock preset file (`.harborpreset`).
///
/// The file is plain JSON so people can share, diff and hand-edit it. Item ids
/// are regenerated on import so two imports of the same file never collide, and
/// the layout is passed through `DockEditor.normalized` so a hand-edited file
/// can't break dock invariants (e.g. a missing or duplicated Trash).
public struct PresetDocument: Codable, Hashable, Sendable {
    /// Bumped when the file format changes incompatibly.
    public static let currentFormatVersion = 1
    public static let fileExtension = "harborpreset"
    /// Uniform type identifier declared in the app's Info.plist.
    public static let typeIdentifier = "app.harbor.preset"
    /// Upper bounds that protect against absurd or malicious files.
    public static let maxItemsPerShelf = 200
    public static let maxFileSize = 2 * 1024 * 1024

    public var formatVersion: Int
    public var name: String
    public var summary: String?
    public var symbolName: String
    public var appearance: DockAppearance?
    public var layout: DockLayout
    public var createdAt: Date
    /// Free-form producer string, e.g. "Harbor 1.0".
    public var generator: String?

    public init(formatVersion: Int = PresetDocument.currentFormatVersion, name: String, summary: String? = nil, symbolName: String = "square.grid.2x2",
                appearance: DockAppearance?, layout: DockLayout, createdAt: Date = Date(), generator: String? = nil) {
        self.formatVersion = formatVersion; self.name = name; self.summary = summary; self.symbolName = symbolName
        self.appearance = appearance; self.layout = layout; self.createdAt = createdAt; self.generator = generator
    }

    /// Builds a document from a space, including the appearance it shows with.
    public init(space: DockSpace, appearance: DockAppearance, summary: String? = nil, generator: String? = nil, createdAt: Date = Date()) {
        self.init(name: space.name, summary: summary, symbolName: space.symbolName, appearance: appearance,
                  layout: space.layout, createdAt: createdAt, generator: generator)
    }

    /// Builds a document from a built-in preset.
    public init(preset: Preset, generator: String? = nil, createdAt: Date = Date()) {
        self.init(name: preset.name, summary: preset.summary, symbolName: preset.symbolName, appearance: preset.appearance,
                  layout: preset.makeLayout(), createdAt: createdAt, generator: generator)
    }
}

public enum PresetDocumentError: Error, Equatable, CustomStringConvertible {
    case tooLarge
    case unreadable(String)
    case newerFormat(Int)
    case invalid(String)

    public var description: String {
        switch self {
        case .tooLarge: return "The preset file is too large."
        case .unreadable(let why): return "The preset file couldn't be read (\(why))."
        case .newerFormat(let v): return "This preset was made by a newer version of Harbor (format \(v))."
        case .invalid(let why): return "The preset file isn't valid: \(why)."
        }
    }
}

public enum PresetDocumentCodec {
    public static func encode(_ doc: PresetDocument) throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return try e.encode(doc)
    }

    /// Decodes, validates and sanitises a preset file.
    /// - Returns: a document whose layout has fresh item ids and satisfies dock invariants.
    public static func decode(_ data: Data, makeID: () -> UUID = { UUID() }) throws -> PresetDocument {
        guard data.count <= PresetDocument.maxFileSize else { throw PresetDocumentError.tooLarge }
        // Peek at the version first so a newer file gets a helpful error rather
        // than a generic decoding failure.
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let v = obj["formatVersion"] as? Int, v > PresetDocument.currentFormatVersion {
            throw PresetDocumentError.newerFormat(v)
        }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        var doc: PresetDocument
        do { doc = try d.decode(PresetDocument.self, from: data) }
        catch { throw PresetDocumentError.unreadable(String(describing: error)) }

        let name = doc.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw PresetDocumentError.invalid("the preset has no name") }
        doc.name = String(name.prefix(60))
        if doc.symbolName.trimmingCharacters(in: .whitespaces).isEmpty { doc.symbolName = "square.grid.2x2" }
        guard doc.layout.apps.count <= PresetDocument.maxItemsPerShelf,
              doc.layout.widgets.count <= PresetDocument.maxItemsPerShelf else {
            throw PresetDocumentError.invalid("too many items")
        }
        if var a = doc.appearance {
            a.iconSize = a.iconSize.clamped(to: DockAppearance.iconSizeRange)
            a.glassOpacity = a.glassOpacity.clamped(to: 0.2...1)
            doc.appearance = a
        }
        doc.layout.apps = doc.layout.apps.map { var i = $0; i.id = makeID(); return i }
        doc.layout.widgets = doc.layout.widgets.map { var i = $0; i.id = makeID(); return i }
        doc.layout = DockEditor.normalized(doc.layout)
        return doc
    }

    /// Turns an imported document into a new Space.
    public static func makeSpace(from doc: PresetDocument, id: UUID = UUID()) -> DockSpace {
        DockSpace(id: id, name: doc.name, symbolName: doc.symbolName, layout: doc.layout, appearanceOverride: doc.appearance, presetID: nil)
    }

    /// Suggested file name, e.g. "Everyday.harborpreset".
    public static func suggestedFileName(for doc: PresetDocument) -> String {
        let illegal = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let cleaned = doc.name.components(separatedBy: illegal).joined(separator: "-").trimmingCharacters(in: .whitespaces)
        return (cleaned.isEmpty ? "Preset" : cleaned) + "." + PresetDocument.fileExtension
    }
}

/// Whole-settings backup used by "Export Settings…" / "Import Settings…".
public enum SettingsArchive {
    public static func encode(_ settings: HarborSettings) throws -> Data {
        try JSONFileSettingsStore.makeEncoder().encode(settings)
    }

    /// Largest backup accepted (a real one is a few hundred KB at most).
    public static let maxFileSize = 8 * 1024 * 1024

    /// Decodes a backup, running schema migrations first.
    ///
    /// An imported file is untrusted: extension permission grants in it are dropped
    /// (the user approves each extension again), unless `keepExtensionGrants` is set.
    public static func decode(_ data: Data, keepExtensionGrants: Bool = false) throws -> HarborSettings {
        guard data.count <= maxFileSize else { throw PresetDocumentError.tooLarge }
        let migrated = try SettingsMigrator.migrate(data)
        var s = try JSONFileSettingsStore.makeDecoder().decode(HarborSettings.self, from: migrated)
        guard let firstSpace = s.spaces.first else { throw PresetDocumentError.invalid("the backup has no Spaces") }
        if !s.spaces.contains(where: { $0.id == s.activeSpaceID }) { s.activeSpaceID = firstSpace.id }
        if !keepExtensionGrants {
            for id in s.extensions.keys { s.extensions[id]?.grantedPermissions = [] }
        }
        let ids = Set(s.spaces.map(\.id))
        s.displayAssignments = s.displayAssignments.filter { ids.contains($0.value) }
        return s
    }
}
