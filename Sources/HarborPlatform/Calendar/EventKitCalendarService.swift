#if os(macOS)
import AppKit
import EventKit
import Foundation
import HarborCore

/// Calendar events via EventKit. Needs `NSCalendarsFullAccessUsageDescription`
/// (macOS 14+) and `NSCalendarsUsageDescription` in Info.plist.
public final class EventKitCalendarService: CalendarProviding {
    private let store = EKEventStore()
    private let changes = Broadcaster<Void>()
    private var observer: NSObjectProtocol?

    public init() {
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: nil) { [weak self] _ in
            self?.changes.publish(())
        }
    }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    public var authorization: PermissionState {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: return .granted
        case .notDetermined: return .notDetermined
        case .denied, .restricted, .writeOnly: return .denied
        case .authorized: return .granted
        @unknown default: return .unknown
        }
    }

    public func requestAccess() async -> Bool {
        do {
            if #available(macOS 14.0, *) {
                return try await store.requestFullAccessToEvents()
            } else {
                return try await store.requestAccess(to: .event)
            }
        } catch {
            return false
        }
    }

    public func events(from start: Date, to end: Date) async throws -> [CalendarEvent] {
        guard authorization == .granted else { return [] }
        let calendars = store.calendars(for: .event)
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: calendars)
        return store.events(matching: predicate)
            .filter { $0.status != .canceled }
            .sorted { $0.startDate < $1.startDate }
            .map { e in
                CalendarEvent(id: e.eventIdentifier ?? UUID().uuidString,
                              title: e.title ?? "Untitled",
                              start: e.startDate,
                              end: e.endDate,
                              isAllDay: e.isAllDay,
                              calendarColor: Self.rgba(e.calendar?.color),
                              location: e.location)
            }
    }

    public func subscribeToChanges(_ handler: @escaping () -> Void) -> Subscription {
        changes.subscribe(replay: false) { _ in handler() }
    }

    private static func rgba(_ color: NSColor?) -> RGBAColor {
        guard let c = color?.usingColorSpace(.sRGB) else { return .systemBlue }
        return RGBAColor(red: Double(c.redComponent), green: Double(c.greenComponent), blue: Double(c.blueComponent), alpha: Double(c.alphaComponent))
    }
}
#endif
