// STUB (Linux type-check only) for Apple's ServiceManagement (SMAppService, macOS 13+).
@_exported import Foundation

open class SMAppService: NSObject, @unchecked Sendable {
    public enum Status: Int, Sendable { case notRegistered = 0, enabled = 1, requiresApproval = 2, notFound = 3 }
    open class var mainApp: SMAppService { SMAppService() }
    open class func loginItem(identifier: String) -> SMAppService { SMAppService() }
    open class func agent(plistName: String) -> SMAppService { SMAppService() }
    open class func daemon(plistName: String) -> SMAppService { SMAppService() }
    open var status: SMAppService.Status { .notRegistered }
    open func register() throws {}
    open func unregister() throws {}
    open func unregister(completionHandler handler: @escaping @Sendable (Error?) -> Void) {}
    open func unregister() async throws {}
    open class func openSystemSettingsLoginItems() {}
    open class func statusForLegacyURL(_ url: URL) -> SMAppService.Status { .notRegistered }
}
