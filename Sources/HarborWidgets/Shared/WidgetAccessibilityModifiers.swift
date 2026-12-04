import SwiftUI
import HarborCore

extension View {
    /// Makes this view one VoiceOver element that speaks a widget's summary:
    /// the label says what it is, the value carries the live content
    /// (`WidgetSpokenSummary`). Children are ignored, so put it on the
    /// informational part of a widget and leave its buttons outside.
    func widgetSummary(_ summary: WidgetSpokenSummary) -> some View {
        accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(summary.label))
            .accessibilityValue(Text(summary.value))
    }

    /// The widget's tile as a labelled container: the summary element and the
    /// widget's buttons are its children, in reading order.
    func widgetContainer(_ summary: WidgetSpokenSummary) -> some View {
        accessibilityElement(children: .contain)
            .accessibilityLabel(Text(summary.label))
    }
}
