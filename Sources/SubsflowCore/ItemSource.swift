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

    public struct Correction: Hashable, Sendable, Codable {
        /// The email of the Receipt that `price` is for.
        public var emailID: GmailMessageID
        /// Nil if it was read correctly.
        public var price: Money?
        /// Set if every Receipt until then was for a Trial, whatever was read.
        public var trialUntil: Date?
    }

    public init(mailbox: String, findingID: Finding.ID) {
        self.mailbox = mailbox
        self.findingID = findingID
    }
}

/// A Receipt for a tracked item, as the owner corrected it.
struct CorrectedReceipt {
    /// As it was read.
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
            let corrected = correction?.price == nil
                ? nil : receipts.firstIndex { $0.emailID == correction?.emailID }
            return receipts.enumerated().map { index, receipt in
                CorrectedReceipt(
                    receipt: receipt, price: index == corrected ? correction?.price : receipt.item.price,
                    isPriceCorrected: index == corrected,
                    isTrial: receipt.item.isTrial || receipt.date <= correction?.trialUntil ?? .distantPast)
            }
        }
    }
}

extension Finding {
    var source: ItemSource { ItemSource(mailbox: mailbox, findingID: id) }

    /// - Parameters:
    ///   - corrected: the Receipt that `price` is for, if there is one. The others keep what was read.
    ///   - isTrial: whether the owner said that it is still a Trial.
    func source(correcting corrected: Receipt, to price: Money?, isTrial: Bool = false) -> ItemSource {
        var source = source
        let price = price == corrected.item.price ? nil : price
        let trialUntil = isTrial && receipts.contains { !$0.item.isTrial } ? latest.date : nil
        if price != nil || trialUntil != nil {
            source.correction = ItemSource.Correction(
                emailID: corrected.emailID, price: price, trialUntil: trialUntil)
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
