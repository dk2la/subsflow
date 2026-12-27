import SubsflowCore
import SwiftUI

/// Where a Subscription stands: a coloured dot and the state's name.
struct StateLabel: View {
    let state: SubscriptionState
    var size = TextSize.extraSmall

    var body: some View {
        HStack(spacing: 6) {
            Circle().frame(width: 6, height: 6)
            Text(state.name).textStyle(size, .medium)
        }
        .foregroundStyle(state.color)
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

extension SubscriptionState {
    var name: String {
        switch self {
        case .trial: "Trial"
        case .active: "Active"
        case .cancelled: "Cancelled"
        case .ended: "Ended"
        }
    }

    var color: ThemeColor {
        switch self {
        case .trial: .info
        case .active: .success
        case .cancelled: .warning
        case .ended: .mutedForeground
        }
    }

    /// What the schedule's next date means in this state. Nil once there is nothing left to wait for.
    var dateLabel: String? {
        switch self {
        case .trial: "Trial ends"
        case .active: "Next renewal"
        case .cancelled: "Usable until"
        case .ended: nil
        }
    }
}
