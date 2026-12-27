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
        case .charges: csv(header: chargeHeader, rows: chargeRows(try await charges(), of: items))
        }
    }
}

/// A Subscription or Usage-based Service with the details an export needs.
private struct ExportedItem {
    let id: UUID
    let kind: String
    let name: String
    let category: String
    /// The addresses of the Mailboxes it was found in. Empty if the owner added it by hand.
    let mailboxes: String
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
        mailboxes = exportText(of: [subscription.source].compactMap(\.self))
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
        mailboxes = exportText(of: [service.source].compactMap(\.self))
    }

    static let header = [
        "Kind", "Name", "State", "Price", "Currency", "Interval", "Next renewal", "Last usable day", "Category",
        "Mailbox",
    ]

    var row: [CSVCell] {
        [
            .text(kind), .text(name), .text(state), .number(price), .text(currency), .text(interval),
            .text(nextRenewal), .text(lastUsableDay), .text(category), .text(mailboxes),
        ]
    }
}

/// Several Mailboxes share one cell, separated by commas.
private func exportText(of sources: [ItemSource]) -> String {
    var seen = Set<String>()
    return sources.map(\.mailbox).filter { seen.insert($0).inserted }.joined(separator: ", ")
}

private let chargeHeader = ["Date", "Kind", "Name", "Amount", "Currency", "Status", "Category", "Mailbox"]

/// Newest first, like the Charges in the app.
private func chargeRows(_ history: ChargeHistory, of items: [ExportedItem]) -> [[CSVCell]] {
    items.flatMap { item in history.of(item.id).map { (item, $0) } }
        .sorted { ($0.1.day, $0.1.id) > ($1.1.day, $1.1.id) }
        .map { item, charge in
            [
                .text(charge.day.description), .text(item.kind), .text(item.name),
                .number(charge.amount.amount.exportText), .text(charge.amount.currency),
                .text(charge.status == .expected ? "Expected" : "Confirmed"), .text(item.category),
                .text(item.mailboxes),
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
