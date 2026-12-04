// STUB (Linux type-check only) for Apple's EventKit. macOS 14 SDK shape.
@_exported import Foundation
import AppKit

public enum EKEntityType: UInt, Sendable { case event = 0, reminder = 1 }
public enum EKAuthorizationStatus: Int, Sendable {
    case notDetermined = 0, restricted = 1, denied = 2, fullAccess = 3, writeOnly = 4
    @available(macOS, deprecated: 14.0, message: "Check for .fullAccess or .writeOnly")
    public static var authorized: EKAuthorizationStatus { .fullAccess }
}
public enum EKEventStatus: Int, Sendable { case none = 0, confirmed = 1, tentative = 2, canceled = 3 }
public enum EKEventAvailability: Int, Sendable { case notSupported = -1, busy = 0, free, tentative, unavailable }
public enum EKCalendarType: Int, Sendable { case local, calDAV, exchange, subscription, birthday }
public enum EKSpan: Int, Sendable { case thisEvent, futureEvents }

extension Notification.Name {
    public static let EKEventStoreChanged = Notification.Name("EKEventStoreChangedNotification")
}

open class EKObject: NSObject {
    open var hasChanges: Bool { false }
    open func isNew() -> Bool { false }
}
open class EKCalendar: EKObject {
    open var calendarIdentifier: String { "" }
    open var title: String { get { "" } set {} }
    open var type: EKCalendarType { .local }
    open var allowsContentModifications: Bool { true }
    open var isSubscribed: Bool { false }
    open var isImmutable: Bool { false }
    open var color: NSColor! { get { nil } set {} }
    open var cgColor: CGColor! { get { nil } set {} }
}
open class EKCalendarItem: EKObject {
    open var calendar: EKCalendar! { get { nil } set {} }
    open var title: String! { get { nil } set {} }
    open var location: String? { get { nil } set {} }
    open var notes: String? { get { nil } set {} }
    open var url: URL? { get { nil } set {} }
    open var calendarItemIdentifier: String { "" }
    open var hasAttendees: Bool { false }
    open var hasNotes: Bool { false }
    open var timeZone: TimeZone? { get { nil } set {} }
}
open class EKEvent: EKCalendarItem {
    public convenience init(eventStore: EKEventStore) { self.init() }
    open var eventIdentifier: String! { nil }
    open var isAllDay: Bool { get { false } set {} }
    open var startDate: Date! { get { nil } set {} }
    open var endDate: Date! { get { nil } set {} }
    open var status: EKEventStatus { .none }
    open var availability: EKEventAvailability { get { .busy } set {} }
    open var isDetached: Bool { false }
    open var occurrenceDate: Date! { nil }
    open func compareStartDate(with other: EKEvent) -> ComparisonResult { .orderedSame }
}

public typealias EKEventStoreRequestAccessCompletionHandler = @Sendable (Bool, Error?) -> Void
open class EKEventStore: NSObject {
    public override init() {}
    open class func authorizationStatus(for entityType: EKEntityType) -> EKAuthorizationStatus { .notDetermined }
    @available(macOS, deprecated: 14.0, message: "Use requestFullAccessToEvents or requestWriteOnlyAccessToEvents")
    open func requestAccess(to entityType: EKEntityType, completion: @escaping EKEventStoreRequestAccessCompletionHandler) {}
    @available(macOS, deprecated: 14.0) open func requestAccess(to entityType: EKEntityType) async throws -> Bool { false }
    open func requestFullAccessToEvents(completion: @escaping EKEventStoreRequestAccessCompletionHandler) {}
    open func requestFullAccessToEvents() async throws -> Bool { false }
    open func requestWriteOnlyAccessToEvents() async throws -> Bool { false }
    open func requestFullAccessToReminders() async throws -> Bool { false }
    open var eventStoreIdentifier: String { "" }
    open func calendars(for entityType: EKEntityType) -> [EKCalendar] { [] }
    open var defaultCalendarForNewEvents: EKCalendar? { nil }
    open func calendar(withIdentifier identifier: String) -> EKCalendar? { nil }
    open func predicateForEvents(withStart startDate: Date, end endDate: Date, calendars: [EKCalendar]?) -> NSPredicate { fatalError() }
    open func events(matching predicate: NSPredicate) -> [EKEvent] { [] }
    open func event(withIdentifier identifier: String) -> EKEvent? { nil }
    open func refreshSourcesIfNecessary() {}
    open func reset() {}
}
