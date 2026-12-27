import SubsflowCore

extension Category {
    var name: String {
        switch self {
        case .entertainment: "Entertainment"
        case .work: "Work"
        case .aiTools: "AI Tools"
        case .home: "Home"
        }
    }

    var icon: IconName {
        switch self {
        case .entertainment: .clapperboard
        case .work: .briefcase
        case .aiTools: .sparkles
        case .home: .house
        }
    }
}

extension SubscriptionOrder {
    var name: String {
        switch self {
        case .nextRenewal: "Next renewal"
        case .price: "Price"
        case .name: "Name"
        }
    }
}
