import Foundation
import HarborCore

enum AppInfo {
    static var version: SemanticVersion {
        let s = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return s.flatMap(SemanticVersion.init) ?? SemanticVersion(0, 1, 0)
    }

    static var supportDirectory: URL { JSONFileSettingsStore.defaultDirectory() }
}
