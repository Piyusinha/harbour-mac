// STUB (Linux type-check only) for Apple's UserNotifications, macOS 14 SDK shape.
@_exported import Foundation

public struct UNAuthorizationOptions: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let badge = UNAuthorizationOptions(rawValue: 1), sound = UNAuthorizationOptions(rawValue: 2), alert = UNAuthorizationOptions(rawValue: 4)
    public static let carPlay = UNAuthorizationOptions(rawValue: 8), criticalAlert = UNAuthorizationOptions(rawValue: 16), providesAppNotificationSettings = UNAuthorizationOptions(rawValue: 32), provisional = UNAuthorizationOptions(rawValue: 64)
}
public enum UNAuthorizationStatus: Int, Sendable { case notDetermined = 0, denied, authorized, provisional, ephemeral }
public struct UNNotificationPresentationOptions: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let badge = Self(rawValue: 1), sound = Self(rawValue: 2), list = Self(rawValue: 8), banner = Self(rawValue: 16)
}

open class UNNotificationSound: NSObject, NSCopying, @unchecked Sendable {
    open class var `default`: UNNotificationSound { UNNotificationSound() }
    public convenience init(named name: UNNotificationSoundName) { self.init() }
    open func copy(with zone: NSZone? = nil) -> Any { self }
}
public struct UNNotificationSoundName: RawRepresentable, Hashable, Sendable { public var rawValue: String; public init(rawValue: String) { self.rawValue = rawValue } }

open class UNNotificationContent: NSObject, NSCopying, NSMutableCopying, @unchecked Sendable {
    open var title: String { "" }
    open var subtitle: String { "" }
    open var body: String { "" }
    open var badge: NSNumber? { nil }
    open var sound: UNNotificationSound? { nil }
    open var userInfo: [AnyHashable: Any] { [:] }
    open var threadIdentifier: String { "" }
    open var categoryIdentifier: String { "" }
    open func copy(with zone: NSZone? = nil) -> Any { self }
    open func mutableCopy(with zone: NSZone? = nil) -> Any { self }
}
open class UNMutableNotificationContent: UNNotificationContent, @unchecked Sendable {
    public override init() {}
    open override var title: String { get { "" } set {} }
    open override var subtitle: String { get { "" } set {} }
    open override var body: String { get { "" } set {} }
    open override var badge: NSNumber? { get { nil } set {} }
    open override var sound: UNNotificationSound? { get { nil } set {} }
    open override var userInfo: [AnyHashable: Any] { get { [:] } set {} }
    open override var threadIdentifier: String { get { "" } set {} }
    open override var categoryIdentifier: String { get { "" } set {} }
}
open class UNNotificationTrigger: NSObject, NSCopying, @unchecked Sendable {
    open var repeats: Bool { false }
    open func copy(with zone: NSZone? = nil) -> Any { self }
}
open class UNTimeIntervalNotificationTrigger: UNNotificationTrigger, @unchecked Sendable {
    public convenience init(timeInterval: TimeInterval, repeats: Bool) { self.init() }
}
open class UNNotificationRequest: NSObject, NSCopying, @unchecked Sendable {
    public convenience init(identifier: String, content: UNNotificationContent, trigger: UNNotificationTrigger?) { self.init() }
    open var identifier: String { "" }
    open var content: UNNotificationContent { UNNotificationContent() }
    open var trigger: UNNotificationTrigger? { nil }
    open func copy(with zone: NSZone? = nil) -> Any { self }
}
open class UNNotification: NSObject, @unchecked Sendable {
    open var date: Date { Date() }
    open var request: UNNotificationRequest { UNNotificationRequest() }
}
open class UNNotificationResponse: NSObject, @unchecked Sendable {
    open var notification: UNNotification { UNNotification() }
    open var actionIdentifier: String { "" }
}
open class UNNotificationSettings: NSObject, @unchecked Sendable {
    open var authorizationStatus: UNAuthorizationStatus { .notDetermined }
}
public protocol UNUserNotificationCenterDelegate: NSObjectProtocol {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async
}
extension UNUserNotificationCenterDelegate {
    public func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [] }
    public func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {}
}
open class UNUserNotificationCenter: NSObject, @unchecked Sendable {
    open class func current() -> UNUserNotificationCenter { UNUserNotificationCenter() }
    weak open var delegate: UNUserNotificationCenterDelegate?
    open func requestAuthorization(options: UNAuthorizationOptions = [], completionHandler: @escaping @Sendable (Bool, Error?) -> Void) {}
    open func requestAuthorization(options: UNAuthorizationOptions = []) async throws -> Bool { false }
    open func getNotificationSettings(completionHandler: @escaping @Sendable (UNNotificationSettings) -> Void) {}
    open func notificationSettings() async -> UNNotificationSettings { UNNotificationSettings() }
    open func add(_ request: UNNotificationRequest, withCompletionHandler completionHandler: (@Sendable (Error?) -> Void)? = nil) {}
    open func add(_ request: UNNotificationRequest) async throws {}
    open func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {}
    open func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {}
    open func removeAllDeliveredNotifications() {}
    open func setBadgeCount(_ newBadgeCount: Int) async throws {}
}
