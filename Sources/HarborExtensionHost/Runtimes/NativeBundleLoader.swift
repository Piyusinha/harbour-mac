import Foundation
import HarborCore
import HarborSDK

/// Loads a native `.bundle` extension.
///
/// The bundle's `NSPrincipalClass` must subclass `HarborExtensionPrincipal`.
/// Bundles are linked with `-undefined dynamic_lookup` so SDK symbols resolve
/// against the running Harbor executable (linked with `-export_dynamic`); this
/// keeps a single copy of every SDK type, which `as?` casts rely on.
///
/// Limitations: a loaded bundle can't be unloaded, so a rebuilt bundle needs a
/// Harbor restart; the bundle must be built with the same Swift compiler major
/// version as Harbor.
enum NativeBundleLoader {
    @MainActor
    static func load(bundleURL: URL, hostSDK: SemanticVersion) throws -> HarborExtension {
        guard bundleURL.pathExtension == "bundle" else {
            throw ExtensionRegistryError.invalidExtension("native entry must be a .bundle")
        }
        guard let bundle = Bundle(url: bundleURL) else {
            throw ExtensionRegistryError.loadFailed("Couldn't open \(bundleURL.lastPathComponent)")
        }
        if !bundle.isLoaded {
            do { try bundle.loadAndReturnError() }
            catch { throw ExtensionRegistryError.loadFailed("Couldn't load \(bundleURL.lastPathComponent): \(error.localizedDescription)") }
        }
        guard let principal = bundle.principalClass else {
            throw ExtensionRegistryError.loadFailed("\(bundleURL.lastPathComponent) has no NSPrincipalClass")
        }
        guard let type = principal as? HarborExtensionPrincipal.Type else {
            throw ExtensionRegistryError.loadFailed("\(NSStringFromClass(principal)) doesn't subclass HarborExtensionPrincipal (was the bundle linked with -undefined dynamic_lookup?)")
        }
        guard let sdk = SemanticVersion(type.sdkVersion), sdk.major == hostSDK.major else {
            throw ExtensionRegistryError.loadFailed("Built for Harbor SDK \(type.sdkVersion); this Harbor provides \(hostSDK)")
        }
        guard let ext = type.init().makeExtension() else {
            throw ExtensionRegistryError.loadFailed("\(NSStringFromClass(principal)).makeExtension() returned nil")
        }
        return ext
    }
}
