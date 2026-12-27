import Foundation
import Observation

// Everything in this folder is made up and temporary. Issue #7 replaces `SampleLibrary` with the core module:
// screens only ask it for lists and hand edits back, so listing, searching and filtering stay out of them.

enum CategoryItem: String, CaseIterable, Identifiable {
    case entertainment = "Entertainment"
    case work = "Work"
    case aiTools = "AI Tools"
    case home = "Home"

    var id: Self { self }
    var name: String { rawValue }
}

enum SubscriptionState: String, CaseIterable, Identifiable {
    case trial = "Trial"
    case active = "Active"
    case cancelled = "Cancelled"
    case ended = "Ended"

    var id: Self { self }
    var name: String { rawValue }
}

struct ChargeItem: Identifiable {
    let id = UUID()
    let date: String
    let amount: String
    let evidence: String
}

/// A Subscription as a screen shows it, with prices and dates already formatted.
struct SubscriptionItem: Identifiable {
    let id = UUID()
    var name: String
    var category: CategoryItem
    var state: SubscriptionState
    let price: String
    let interval: String
    let dateLabel: String
    let date: String
    let shortDate: String
    let mailbox: String
    let charges: [ChargeItem]
}

@Observable
final class SampleLibrary {
    private var subscriptions = SampleLibrary.samples

    func subscriptions(in category: CategoryItem?, matching search: String) -> [SubscriptionItem] {
        subscriptions.filter {
            (category == nil || $0.category == category)
                && (search.isEmpty || $0.name.localizedStandardContains(search))
        }
    }

    func count(in category: CategoryItem?) -> Int {
        subscriptions(in: category, matching: "").count
    }

    func subscription(id: SubscriptionItem.ID) -> SubscriptionItem? {
        subscriptions.first { $0.id == id }
    }

    func update(_ subscription: SubscriptionItem) {
        guard let index = subscriptions.firstIndex(where: { $0.id == subscription.id }) else { return }
        subscriptions[index] = subscription
    }

    private static let personal = "personal@example.com"
    private static let work = "work@example.com"

    private static let samples = [
        SubscriptionItem(
            name: "Northlight Films", category: .entertainment, state: .active, price: "€12.99",
            interval: "Monthly", dateLabel: "Next renewal", date: "2 January 2027", shortDate: "2 Jan",
            mailbox: personal,
            charges: [
                ChargeItem(date: "2 December 2026", amount: "€12.99", evidence: "Confirmed"),
                ChargeItem(date: "2 November 2026", amount: "€12.99", evidence: "Expected"),
                ChargeItem(date: "2 October 2026", amount: "€10.99", evidence: "Confirmed"),
            ]),
        SubscriptionItem(
            name: "Quill Assistant", category: .aiTools, state: .trial, price: "$20.00",
            interval: "Monthly", dateLabel: "Trial converts", date: "5 January 2027", shortDate: "5 Jan",
            mailbox: work, charges: []),
        SubscriptionItem(
            name: "Harbour Fibre", category: .home, state: .active, price: "€34.50",
            interval: "Monthly", dateLabel: "Next renewal", date: "9 January 2027", shortDate: "9 Jan",
            mailbox: personal,
            charges: [ChargeItem(date: "9 December 2026", amount: "€34.50", evidence: "Confirmed")]),
        SubscriptionItem(
            name: "Slate Boards", category: .work, state: .active, price: "$96.00",
            interval: "Yearly", dateLabel: "Next renewal", date: "18 January 2027", shortDate: "18 Jan",
            mailbox: work,
            charges: [ChargeItem(date: "18 January 2026", amount: "$96.00", evidence: "Confirmed")]),
        SubscriptionItem(
            name: "Tidepool Music", category: .entertainment, state: .cancelled, price: "€9.99",
            interval: "Monthly", dateLabel: "Usable until", date: "21 January 2027", shortDate: "21 Jan",
            mailbox: personal,
            charges: [ChargeItem(date: "21 December 2026", amount: "€9.99", evidence: "Confirmed")]),
        SubscriptionItem(
            name: "Lantern Code", category: .aiTools, state: .active, price: "$10.00",
            interval: "Monthly", dateLabel: "Next renewal", date: "24 January 2027", shortDate: "24 Jan",
            mailbox: work,
            charges: [ChargeItem(date: "24 December 2026", amount: "$10.00", evidence: "Confirmed")]),
        SubscriptionItem(
            name: "Fernway Storage", category: .home, state: .active, price: "€2.99",
            interval: "Monthly", dateLabel: "Next renewal", date: "28 January 2027", shortDate: "28 Jan",
            mailbox: personal,
            charges: [ChargeItem(date: "28 November 2026", amount: "€2.99", evidence: "Confirmed")]),
        SubscriptionItem(
            name: "Paperplane Mail", category: .work, state: .ended, price: "$48.00",
            interval: "Yearly", dateLabel: "Ended", date: "3 November 2026", shortDate: "3 Nov",
            mailbox: work,
            charges: [ChargeItem(date: "3 November 2025", amount: "$48.00", evidence: "Confirmed")]),
    ]
}
