import XCTest
@testable import HarborCore

/// `harbor new` templates, `harbor install` copying, and ScriptRunner arguments.
final class ExtensionDeveloperToolsTests: XCTestCase {
    private var tmp: URL!

    override func setUpWithError() throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent("harbor-devtools-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: tmp) }

    private let validator = ManifestValidator(hostVersion: SemanticVersion(0, 1, 0))

    func testSlugAndTypeName() {
        XCTAssertEqual(ExtensionScaffold.slug("My Cool Widget!"), "my-cool-widget")
        XCTAssertEqual(ExtensionScaffold.slug("  ---  "), "extension")
        XCTAssertEqual(ExtensionScaffold.slug("3D Clock"), "x3d-clock")
        XCTAssertEqual(ExtensionScaffold.slug("Café ☕️ Timer"), "caf-timer")
        XCTAssertEqual(ExtensionScaffold.typeName("my cool widget"), "MyCoolWidget")
        XCTAssertEqual(ExtensionScaffold.defaultID(for: "Pomodoro"), "com.example.pomodoro")
        XCTAssertTrue(ManifestValidator(hostVersion: SemanticVersion(1)).validate(
            ExtensionManifest(id: ExtensionScaffold.defaultID(for: "3D Clock"), name: "x", version: SemanticVersion(1), runtime: .builtin,
                              widgets: [WidgetContribution(kind: "k", name: "k")])).filter { $0.field == "id" && $0.severity == .error }.isEmpty)
    }

    func testTemplatesValidate() throws {
        for template in ExtensionScaffold.Template.allCases {
            let name = "Quote \"me\" & <you>"
            let folder = tmp.appendingPathComponent(template.rawValue)
            try ExtensionScaffold.write(ExtensionScaffold.files(template: template, name: name), to: folder)
            let found = ExtensionScanner(validator: validator).inspect(folder: folder)
            XCTAssertNil(found.loadError, "\(template): \(found.loadError ?? "")")
            XCTAssertEqual(found.manifest?.name, name)
            XCTAssertEqual(found.manifest?.id, "com.example.quote-me-you")
            XCTAssertTrue(found.manifest?.acceptsDrops == true, "\(template)")
            XCTAssertNotNil(found.manifest?.actions?.onTap)
            let errors = found.issues.filter { $0.severity == .error }
            if template == .native {
                // The bundle only exists after build.sh.
                XCTAssertEqual(errors.map(\.field), ["entry"], "\(errors)")
                let source = try String(contentsOf: folder.appendingPathComponent("Sources/QuoteMeYou/QuoteMeYou.swift"), encoding: .utf8)
                XCTAssertTrue(source.contains(#"name: "Quote \"me\" & <you>""#))
                XCTAssertTrue(source.contains("func handleDrop(urls: [URL], kind: String, context: InteractionContext) -> Bool"))
            } else {
                XCTAssertEqual(errors, [], "\(template)")
            }
        }
    }

    func testWriteRefusesNonEmptyFolder() throws {
        let folder = tmp.appendingPathComponent("taken")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: folder.appendingPathComponent("file"))
        XCTAssertThrowsError(try ExtensionScaffold.write(ExtensionScaffold.files(template: .script, name: "x"), to: folder))
    }

    func testScriptTemplateRunsWithHooks() throws {
        let folder = tmp.appendingPathComponent("counter")
        try ExtensionScaffold.write(ExtensionScaffold.files(template: .script, name: "Counter"), to: folder)
        let manifest = try XCTUnwrap(ExtensionScanner(validator: validator).inspect(folder: folder).manifest)
        let script = try XCTUnwrap(ExtensionPaths.entryURL(folder: folder, entry: manifest.entry))
        var env = ExtensionPolicy.scriptEnvironment(manifest: manifest, size: .small, tone: .dark, kind: "main", configuration: [:],
                                                    supportDirectory: tmp.appendingPathComponent("support").path,
                                                    hostVersion: SemanticVersion(0, 1, 0), base: ProcessInfo.processInfo.environment)

        func render() throws -> ScriptWidgetOutput {
            try ScriptOutputParser.parse(ScriptRunner.runSync(script: script, workingDirectory: folder, environment: env).stdout)
        }
        XCTAssertEqual(try render().value, "0")

        let tap = try XCTUnwrap({ () -> ScriptInvocation? in
            if case .run(let inv) = ScriptInteraction.tap(output: nil, actions: manifest.actions) { return inv }
            return nil
        }())
        env.merge(tap.environment) { $1 }
        for _ in 0..<2 {
            let out = try ScriptRunner.runSync(script: try XCTUnwrap(tap.executableURL(folder: folder)), arguments: tap.arguments,
                                               workingDirectory: folder, environment: env)
            XCTAssertEqual(out.exitStatus, 0)
        }
        XCTAssertEqual(try render().value, "2")

        let drop = try XCTUnwrap(ScriptInteraction.drop(paths: ["/tmp/a b.txt", "/tmp/c;d"], actions: manifest.actions))
        env.merge(drop.environment) { $1 }
        let out = try ScriptRunner.runSync(script: try XCTUnwrap(drop.executableURL(folder: folder)), arguments: drop.arguments,
                                           workingDirectory: folder, environment: env)
        // Arguments arrive intact (no shell splitting): "$#" is 2.
        XCTAssertEqual(String(decoding: out.stderr, as: UTF8.self), "dropped 2 file(s): /tmp/a b.txt /tmp/c;d\n")
        XCTAssertEqual(try render().value, "0")
    }

    func testInstallerCopiesAndReplaces() throws {
        let source = tmp.appendingPathComponent("src")
        try ExtensionScaffold.write(ExtensionScaffold.files(template: .web, name: "Shelf"), to: source)
        let extensions = tmp.appendingPathComponent("Extensions")
        let checked = try ExtensionFolderInstaller.check(folder: source, validator: validator)
        let destination = try ExtensionFolderInstaller.destination(for: checked.manifest, in: extensions)
        XCTAssertEqual(destination.lastPathComponent, "com.example.shelf")
        try ExtensionFolderInstaller.copy(source, to: destination, extensionsDirectory: extensions)
        try ExtensionFolderInstaller.copy(source, to: destination, extensionsDirectory: extensions)   // replaces
        XCTAssertTrue(FileManager.default.fileExists(atPath: destination.appendingPathComponent("index.html").path))
        XCTAssertThrowsError(try ExtensionFolderInstaller.copy(source, to: tmp.appendingPathComponent("elsewhere"), extensionsDirectory: extensions))

        let broken = tmp.appendingPathComponent("broken")
        try FileManager.default.createDirectory(at: broken, withIntermediateDirectories: true)
        XCTAssertThrowsError(try ExtensionFolderInstaller.check(folder: broken, validator: validator))
    }
}
