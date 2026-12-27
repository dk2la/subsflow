import Foundation

/// A single amount taken for a Subscription or Usage-based Service on a date.
public struct Charge: Hashable, Sendable, Identifiable {
    /// The raw values are stored, so they never change.
    public enum Status: String, Hashable, Sendable {
        /// The renewal date passed without evidence.
        case expected
        /// A Receipt or the owner supports it.
        case confirmed
    }

    /// Never changes. For a renewal it is `renewalID`, even if the day turns out to be a different one.
    public let id: String
    /// The Subscription or Usage-based Service it was taken for.
    public let itemID: UUID
    public var day: CalendarDay
    public var amount: Money
    public var status: Status

    public init(id: String, itemID: UUID, day: CalendarDay, amount: Money, status: Status) {
        self.id = id
        self.itemID = itemID
        self.day = day
        self.amount = amount
        self.status = status
    }

    /// The id of the Charge for one renewal of a Subscription. Every device and every Receipt gets the same one,
    /// so a renewal never has two Charges.
    public static func renewalID(of subscription: Subscription.ID, on renewal: CalendarDay) -> String {
        "\(subscription.uuidString)/\(renewal)"
    }

    /// What `renewalID` was made from. Nil for the id of any other Charge.
    static func renewal(in id: Charge.ID) -> (subscription: Subscription.ID, day: CalendarDay)? {
        let parts = id.split(separator: "/")
        guard parts.count > 1, let subscription = UUID(uuidString: String(parts[0])),
            let day = CalendarDay(String(parts[1]))
        else { return nil }
        return (subscription, day)
    }

    /// The id of the Charge that a Receipt shows for a Usage-based Service, which can take several on one day.
    /// - Parameter line: 0, or higher if the email shows more than one for this service.
    public static func usageID(of service: UsageBasedService.ID, in email: GmailMessageID, line: Int = 0) -> String {
        "\(service.uuidString)/\(email.hex)/\(line)"
    }
}

/// All Charges at one moment, expected and confirmed.
public struct ChargeHistory: Hashable, Sendable {
    /// Newest first.
    private let byItem: [UUID: [Charge]]

    init(_ charges: [Charge]) {
        byItem = Dictionary(grouping: charges, by: \.itemID)
            .mapValues { $0.sorted { ($0.day, $0.id) > ($1.day, $1.id) } }
    }

    /// A history with nothing in it.
    public init() { self.init([]) }

    /// The Charges of a Subscription or Usage-based Service, newest first.
    public func of(_ itemID: UUID) -> [Charge] { byItem[itemID] ?? [] }
}
