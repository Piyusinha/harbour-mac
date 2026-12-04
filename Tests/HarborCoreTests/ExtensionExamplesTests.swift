import XCTest
@testable import HarborCore

/// Keeps the bundled example extensions valid as the manifest format evolves.
final class ExtensionExamplesTests: XCTestCase {
    private var examplesDir: URL {
        URL(fileURLWithPath: #filePath).resolvingSymlinksInPath()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Examples")
    }

    func testExamplesValidate() throws {
        guard FileManager.default.fileExists(atPath: examplesDir.path) else { throw XCTSkip("Examples folder not found") }
        let found = ExtensionScanner(validator: ManifestValidator(hostVersion: SemanticVersion(1))).scan(root: examplesDir)
        XCTAssertGreaterThanOrEqual(found.count, 4)
        for ex in found {
            XCTAssertNil(ex.loadError, "\(ex.folder.lastPathComponent): \(ex.loadError ?? "")")
            guard let m = ex.manifest else { continue }
            let errors = ex.issues.filter { $0.severity == .error }
            if m.runtime == .native {
                // The bundle only exists after build.sh runs.
                XCTAssertTrue(errors.allSatisfy { $0.field == "entry" }, "\(m.id): \(errors)")
            } else {
                XCTAssertTrue(errors.isEmpty, "\(m.id): \(errors)")
            }
        }
    }

    func testClaudeHooksSnippetIsValidJSON() throws {
        let url = examplesDir.appendingPathComponent("claude-hooks/settings.snippet.json")
        guard FileManager.default.fileExists(atPath: url.path) else { throw XCTSkip("snippet not found") }
        let obj = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        let hooks = obj?["hooks"] as? [String: Any]
        XCTAssertNotNil(hooks?["Notification"])
        XCTAssertNotNil(hooks?["Stop"])
    }
}
