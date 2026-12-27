import SwiftUI
import WidgetKit

@main
struct SubsflowWidgets: WidgetBundle {
    var body: some Widget { NextRenewalsWidget() }
}

struct NextRenewalsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: SharedForecast.widgetKind, provider: RenewalsProvider()) { entry in
            WidgetContent(entry: entry)
        }
        .configurationDisplayName("Next renewals")
        .description("What renews next, with its price and date.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

private struct WidgetContent: View {
    let entry: RenewalsEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        RenewalsView(content: entry.content, family: family)
            .containerBackground(ThemeColor.card, for: .widget)
    }
}
