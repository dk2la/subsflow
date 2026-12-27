import SubsflowCore
import SwiftUI

/// What the owner is committed to paying, one line per currency, and below it what Usage-based Services cost
/// this month. It covers everything, whichever Category is chosen.
struct TotalsView: View {
    let totals: [CurrencyTotal]
    /// Nil if there are no Usage-based Services.
    let usage: [Money]?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !totals.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    column("Per month", totals.map(\.monthly))
                    column("Per year", totals.map(\.yearly))
                }
            }
            if let usage {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    label("Usage this month")
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 0) {
                        if usage.isEmpty { label("None") }
                        amounts(usage)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, Metrics.rowInset)
    }

    private func column(_ title: String, _ values: [Money]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            label(title)
            amounts(values)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .textStyle(.extraSmall)
            .foregroundStyle(ThemeColor.sidebarSecondaryLabel)
    }

    private func amounts(_ values: [Money]) -> some View {
        ForEach(values, id: \.currency) { value in
            Text(value.text)
                .textStyle(.small, .medium)
                .monospacedDigit()
                .foregroundStyle(ThemeColor.sidebarForeground)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }
}
