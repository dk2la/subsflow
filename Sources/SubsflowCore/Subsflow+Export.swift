import Foundation

/// What the owner can take out of the app as a CSV file.
public enum Export: Hashable, Sendable, CaseIterable {
    /// Every Subscription and Usage-based Service.
    case items
    /// Every Charge, expected and confirmed.
    case charges
}

extension Subsflow {
    /// A CSV file as it stands today, ready to be written to disk. It holds only the columns listed here.
    public func export(_ export: Export) async throws -> Data {
        let subscriptions = try await subscriptions().matching()
        let services = try await usageBasedServices().matching()
        let items = subscriptions.map(ExportedItem.init) + services.map(ExportedItem.init)
        return switch export {
        case .items: csv(header: ExportedItem.header, rows: items.map(\.row))
        case .charges: csv(header: chargeHeader, rows: chargeRows(try await storage.charges(), for: items))
        }
    }
}

/// A Subscription or Usage-based Service with the details an export needs.
private struct ExportedItem {
    let id: UUID
    let kind: String
    let name: String
    let category: String
    /// The address of the Mailbox it was found in. Empty if the owner added it by hand.
    let mailbox: String
    /// Only a Subscription has these.
    var state = ""
    var price = ""
    var currency = ""
    var interval = ""
    var nextRenewal = ""
    var lastUsableDay = ""

    init(_ subscription: Subscription) {
        let details = subscription.details
        id = subscription.id
        kind = "Subscription"
        name = details.name
        category = details.category.exportName
        // TODO: #12 records the source Mailbox. Fill it in here and in the initializer below.
        mailbox = ""
        state = subscription.state.exportName
        price = details.price.amount.exportText
        currency = details.price.currency
        let count = details.renewal.interval.count
        interval = "\(count) \(details.renewal.interval.unit.rawValue)\(count == 1 ? "" : "s")"
        if subscription.state.renews { nextRenewal = details.renewal.next.description }
        if subscription.state == .cancelled { lastUsableDay = details.renewal.next.description }
    }

    init(_ service: UsageBasedService) {
        id = service.id
        kind = "Usage-based Service"
        name = service.details.name
        category = service.details.category.exportName
        mailbox = ""
    }

    static let header = [
        "Kind", "Name", "State", "Price", "Currency", "Interval", "Next renewal", "Last usable day", "Category",
        "Mailbox",
    ]

    var row: [CSVCell] {
        [
            .text(kind), .text(name), .text(state), .number(price), .text(currency), .text(interval),
            .text(nextRenewal), .text(lastUsableDay), .text(category), .text(mailbox),
        ]
    }
}

private let chargeHeader = ["Date", "Kind", "Name", "Amount", "Currency", "Status", "Category", "Mailbox"]

/// Newest first. A Charge whose item can't be read is still there, without the item's details.
private func chargeRows(_ charges: [Charge], for items: [ExportedItem]) -> [[CSVCell]] {
    let items = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    return charges.sorted { ($0.day, $0.id) > ($1.day, $1.id) }.map { charge in
        let item = items[charge.itemID]
        return [
            .text(charge.day.description), .text(item?.kind ?? ""), .text(item?.name ?? ""),
            .number(charge.amount.amount.exportText), .text(charge.amount.currency),
            .text(charge.status == .expected ? "Expected" : "Confirmed"), .text(item?.category ?? ""),
            .text(item?.mailbox ?? ""),
        ]
    }
}

extension Decimal {
    /// Such as `1234.5`, whatever the device's region.
    fileprivate var exportText: String {
        NSDecimalNumber(decimal: self).description(withLocale: Locale(identifier: "en_US_POSIX"))
    }
}

extension Category {
    fileprivate var exportName: String {
        switch self {
        case .entertainment: "Entertainment"
        case .work: "Work"
        case .aiTools: "AI Tools"
        case .home: "Home"
        }
    }
}

extension SubscriptionState {
    fileprivate var exportName: String {
        switch self {
        case .trial: "Trial"
        case .active: "Active"
        case .cancelled: "Cancelled"
        case .ended: "Ended"
        }
    }
}
