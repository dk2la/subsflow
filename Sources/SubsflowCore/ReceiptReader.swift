import Foundation

/// Extracts what was paid for from an email that looks like a Receipt.
///
/// On-device (the default) and OpenRouter are interchangeable implementations. They only ever see emails that
/// passed the Receipt filter.
public protocol ReceiptReader: Sendable {
    /// Throws `ReceiptReaderError` if the reader can't be used now. A Scan calls this before it touches the
    /// Mailbox.
    func checkReady() async throws

    /// Reads one email. If this email can't be read, return `.couldNotRead` so it goes to the owner for
    /// review. Throw `ReceiptReaderError` only when no email could be read at the moment: it stops the Scan.
    func read(_ email: Email) async throws -> ReadingResult
}

public enum ReadingResult: Hashable, Sendable {
    /// Everything the email shows being paid for, one-time payments included: the core ignores those. One
    /// Receipt can list several Subscriptions. Empty means the email is not a Receipt.
    case items([ReceiptItem])
    /// A normal result, not a failure. The reason is shown to the owner and stored, so it must not quote the
    /// email.
    case couldNotRead(reason: String)
    /// The reader failed, and it isn't clear that the email is why. It may work at another moment, such as when the app is
    /// no longer in the background. The same rules hold for the reason.
    case readerFailed(reason: String)
}

public enum ReceiptReaderError: Error, Equatable, LocalizedError {
    /// The text says what the owner can do about it.
    case notReady(String)

    public var errorDescription: String? {
        switch self {
        case .notReady(let text): text
        }
    }
}

/// One thing a Receipt shows being paid for. Details the Receipt doesn't give are nil.
public struct ReceiptItem: Hashable, Sendable, Codable {
    public enum Kind: String, Hashable, Sendable, Codable {
        case subscription, usageBased, oneTime
    }

    /// The service, such as "Streamly", rather than the shop or payment company that sent the email.
    public var service: String
    public var kind: Kind
    /// The amount charged. For a Trial, the regular price it converts to.
    public var price: Money?
    /// The date of the charge. When nil, the date of the email is used.
    public var date: Date?
    public var renewal: RenewalInterval?
    public var isTrial: Bool

    public init(
        service: String, kind: Kind, price: Money? = nil, date: Date? = nil, renewal: RenewalInterval? = nil,
        isTrial: Bool = false
    ) {
        self.service = service
        self.kind = kind
        self.price = price
        self.date = date
        self.renewal = renewal
        self.isTrial = isTrial
    }
}

/// An amount in its own currency. It is never converted.
public struct Money: Hashable, Sendable, Codable {
    public var amount: Decimal
    /// ISO 4217 code, such as `EUR`.
    public var currency: String

    public init(_ amount: Decimal, _ currency: String) {
        self.amount = amount
        self.currency = currency
    }
}

/// How often a Subscription renews, such as every 1 month.
public struct RenewalInterval: Hashable, Sendable, Codable {
    public enum Unit: String, Hashable, Sendable, Codable {
        case day, week, month, year
    }

    public var count: Int
    public var unit: Unit

    public init(_ count: Int, _ unit: Unit) {
        self.count = count
        self.unit = unit
    }
}
