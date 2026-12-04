import Foundation

/// The state machine behind HarborSDK's `WidgetLoader`, kept free of SwiftUI so
/// it can be tested.
///
/// Stale-while-revalidate: once a load has produced a value, later loads (the
/// loader's `id` changed, a setting changed, a refresh) keep showing that value
/// in the `.ready` phase until the new result arrives, instead of hiding it
/// behind the host's loading spinner. Only the very first load shows `.loading`.
/// A failed revalidation still reports `.error` (with Retry); the last value is
/// kept underneath and shows again as soon as a load succeeds.
public struct WidgetLoadState<Value> {
    public private(set) var value: Value?
    public private(set) var phase: WidgetPhase
    /// True while a load runs behind a value that is still on screen.
    public private(set) var isRevalidating: Bool
    private var phaseBeforeLoad: WidgetPhase

    public init() {
        value = nil
        phase = .placeholder
        isRevalidating = false
        phaseBeforeLoad = .placeholder
    }

    /// A load started.
    public mutating func begin() {
        if phase != .loading { phaseBeforeLoad = phase }
        if value != nil, phase == .ready {
            isRevalidating = true
        } else {
            isRevalidating = false
            phase = .loading
        }
    }

    public mutating func succeed(_ newValue: Value) {
        value = newValue
        phase = .ready
        isRevalidating = false
    }

    /// The load finished with nothing to show.
    public mutating func succeedEmpty(_ message: String) {
        value = nil
        phase = .empty(message)
        isRevalidating = false
    }

    public mutating func fail(_ message: String) {
        phase = .error(message)
        isRevalidating = false
    }

    /// The load was cancelled (the view went away or `id` changed again): go
    /// back to what was shown before it started.
    public mutating func cancel() {
        isRevalidating = false
        if phase == .loading { phase = phaseBeforeLoad }
    }

    /// The value the widget should draw in its current phase, if any.
    public var displayedValue: Value? { phase == .ready ? value : nil }
}
