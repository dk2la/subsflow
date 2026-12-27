import SubsflowCore
import SwiftUI

/// The past Charges of one Subscription or Usage-based Service, newest first.
struct ChargeRows: View {
    let charges: [Charge]
    let confirm: (Charge.ID) -> Void
    @Environment(\.isCompactLayout) private var isCompact

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            RowGroup(title: "Charges") {
                if charges.isEmpty {
                    Text("No Charges yet")
                        .textStyle(.small)
                        .foregroundStyle(ThemeColor.mutedForeground)
                        .padding(.horizontal, isCompact ? 12 : 16)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(charges) { charge in
                    ChargeRow(charge: charge) { confirm(charge.id) }
                }
            }
            if charges.contains(where: { $0.status == .expected }) {
                Text("Expected Charges are assumed, because their renewal date passed without a Receipt.")
                    .textStyle(.extraSmall)
                    .foregroundStyle(ThemeColor.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct ChargeRow: View {
    let charge: Charge
    let confirm: () -> Void
    @Environment(\.isCompactLayout) private var isCompact

    private var isExpected: Bool { charge.status == .expected }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text(charge.day.text)
                    .textStyle(.small)
                    .foregroundStyle(ThemeColor.foreground)
                Text(isExpected ? "Expected" : "Confirmed")
                    .textStyle(.extraSmall)
                    .foregroundStyle(isExpected ? ThemeColor.mutedForeground : .success)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if isExpected {
                Button("Confirm", action: confirm)
                    .buttonStyle(.theme(.outline, size: .small))
                    .accessibilityLabel("Confirm the Charge of \(charge.day.text)")
            }
            Text(charge.amount.text)
                .textStyle(.small, .medium)
                .monospacedDigit()
                .foregroundStyle(isExpected ? ThemeColor.mutedForeground : .foreground)
        }
        .padding(.horizontal, isCompact ? 12 : 16)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
    }
}
