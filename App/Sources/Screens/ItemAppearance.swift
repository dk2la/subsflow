extension CategoryItem {
    var icon: IconName {
        switch self {
        case .entertainment: .clapperboard
        case .work: .briefcase
        case .aiTools: .sparkles
        case .home: .house
        }
    }
}

extension SubscriptionState {
    var color: ThemeColor {
        switch self {
        case .trial: .info
        case .active: .success
        case .cancelled: .warning
        case .ended: .mutedForeground
        }
    }
}
