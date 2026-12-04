#if canImport(SwiftUI)
import SwiftUI

/// The host insets widget content by `WidgetMetrics.padding` (like WidgetKit's
/// default content margins). Full-bleed widgets (album art, photos, maps) call
/// `.widgetContentMarginsDisabled()` to draw edge to edge.
public struct WidgetContentMarginsDisabledKey: PreferenceKey {
    public static let defaultValue = false
    public static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// A small badge the host draws in the widget's top-trailing corner.
public struct WidgetBadgePreferenceKey: PreferenceKey {
    public static let defaultValue: String? = nil
    public static func reduce(value: inout String?, nextValue: () -> String?) { value = nextValue() ?? value }
}

public extension View {
    /// Draw edge to edge instead of inside the host's content margins.
    func widgetContentMarginsDisabled(_ disabled: Bool = true) -> some View {
        preference(key: WidgetContentMarginsDisabledKey.self, value: disabled)
    }

    /// Shows a badge (e.g. an unread count) on the widget's corner. Pass nil to clear.
    func widgetBadge(_ text: String?) -> some View {
        preference(key: WidgetBadgePreferenceKey.self, value: text)
    }
}
#endif
