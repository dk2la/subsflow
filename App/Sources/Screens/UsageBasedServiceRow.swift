import SubsflowCore
import SwiftUI

/// One Usage-based Service in the list, with what was spent on it this month.
struct UsageBasedServiceRow: View {
    let service: UsageBasedService
    let spent: [Money]
    let isCurrent: Bool
    var isFocused = false
    let open: () -> Void

    var body: some View {
        SidebarCardRow(isCurrent: isCurrent, isFocused: isFocused, action: open) {
            Icon(service.details.category.icon).foregroundStyle(ThemeColor.sidebarMutedForeground)
            Text(service.details.name)
                .textStyle(.small, .medium)
                .foregroundStyle(ThemeColor.sidebarForeground)
            Spacer(minLength: 0)
        } bottom: {
            Text("This month")
                .textStyle(.extraSmall)
                .foregroundStyle(ThemeColor.sidebarSecondaryLabel)
                .fixedSize()
            Spacer(minLength: 0)
            Text(spent.spentText)
                .textStyle(.extraSmall, .medium)
                .monospacedDigit()
                .foregroundStyle(spent.isEmpty ? ThemeColor.sidebarSecondaryLabel : .sidebarForeground)
        }
    }
}

extension [Money] {
    /// Such as `€12.99 + $5.00`, because currencies are never added together.
    var spentText: String { isEmpty ? "No Charges" : map(\.text).joined(separator: " + ") }
}
