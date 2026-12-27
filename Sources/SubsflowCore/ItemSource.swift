import CryptoKit
import Foundation

/// A Finding whose Receipts are for a tracked item. The core keeps it, whatever the owner edits.
public struct ItemSource: Hashable, Sendable, Codable {
    /// The address of the Mailbox its Receipts are in.
    public let mailbox: String
    /// The id of the Finding. Later Receipts with the same one are for this item.
    public let findingID: Finding.ID
    /// What the owner corrected when confirming it. The Receipts themselves stay as they were read, because the reader
    /// may make the same mistake again.
    public var correction: Correction?
    /// Set if the owner had dismissed Receipts of it before confirming it: the newest one's date. Those and older ones
    /// were never part of the item.
    public var dismissedUntil: Date?

    public struct Correction: Hashable, Sendable, Codable {
        /// The email of the Receipt that `price` and `day` are for.
        public var emailID: GmailMessageID
        /// The day of the Charge it is for. Nil if it was read correctly.
        public var day: CalendarDay?
        /// Nil if it was read correctly.
        public var price: Money?
        /// Set if every Receipt until then was for a Trial, whatever was read.
        public var trialUntil: Date?
    }

    public init(mailbox: String, findingID: Finding.ID) {
        self.mailbox = mailbox
        self.findingID = Finding.canonical(findingID)
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            mailbox: try values.decode(String.self, forKey: .mailbox),
            findingID: try values.decode(String.self, forKey: .findingID))
        correction = try values.decodeIfPresent(Correction.self, forKey: .correction)
        dismissedUntil = try values.decodeIfPresent(Date.self, forKey: .dismissedUntil)
    }
}

/// A Receipt for a tracked item, as the owner corrected it.
struct CorrectedReceipt {
    /// As it was read, except for the day.
    let receipt: Receipt
    let price: Money?
    let isPriceCorrected: Bool
    let isTrial: Bool
}

extension [ItemSource] {
    /// Their Receipts, newest first for each source.
    func receipts(in all: [Finding.ID: [Receipt]]) -> [CorrectedReceipt] {
        flatMap { source -> [CorrectedReceipt] in
            let receipts = all[source.findingID] ?? []
            let correction = source.correction
            let corrected = receipts.firstIndex { $0.emailID == correction?.emailID }
            return receipts.enumerated().map { index, receipt in
                let correction = index == corrected ? correction : nil
                return CorrectedReceipt(
                    receipt: correction?.day.map(receipt.charged(on:)) ?? receipt,
                    price: correction?.price ?? receipt.item.price, isPriceCorrected: correction?.price != nil,
                    isTrial: receipt.item.isTrial || receipt.date <= source.correction?.trialUntil ?? .distantPast)
            }
        }
    }
}

extension [ItemSource] {
    /// The addresses of the Mailboxes they are in, each once however it is written.
    fileprivate var mailboxes: [String] {
        var seen = Set<String>()
        return map(\.mailbox).filter { seen.insert(GmailAddress.canonical($0)).inserted }
    }
}

extension Subscription {
    /// The addresses of the Mailboxes it was found in. Empty if the owner added it by hand.
    public var mailboxes: [String] { sources.mailboxes }
}

extension UsageBasedService {
    /// The address of the Mailbox it was found in. Empty if the owner added it by hand.
    public var mailboxes: [String] { [source].compactMap(\.self).mailboxes }
}

extension Finding {
    var source: ItemSource { ItemSource(mailbox: mailbox, findingID: id) }

    /// - Parameters:
    ///   - corrected: the Receipt that `price` and `day` are for. The others keep what was read.
    ///   - day: the day of its Charge. Nil if it is right.
    ///   - isTrial: whether the owner said that it is still a Trial.
    func source(correcting corrected: Receipt, to price: Money?, on day: CalendarDay?, isTrial: Bool = false) -> ItemSource {
        var source = source
        let price = price == corrected.item.price ? nil : price
        let trialUntil = isTrial && receipts.contains { !$0.item.isTrial } ? latest.date : nil
        if price != nil || day != nil || trialUntil != nil {
            source.correction = ItemSource.Correction(
                emailID: corrected.emailID, day: day, price: price, trialUntil: trialUntil)
        }
        return source
    }

    /// The id of the item it becomes. It follows from the Finding, so two devices that confirm the same one
    /// before they sync get one item. Confirmed as the other kind, it is another item with Charges of its own.
    func itemID(as kind: ReceiptItem.Kind) -> UUID {
        UUID(hashOf: kind == self.kind ? id : "\(id)|\(kind.rawValue)")
    }
}

extension UUID {
    /// Always the same one for the same text.
    init(hashOf name: String) {
        var bytes = Array(SHA256.hash(data: Data(name.utf8)).prefix(16))
        bytes[6] = bytes[6] & 0x0F | 0x80
        bytes[8] = bytes[8] & 0x3F | 0x80
        self = bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }
}
