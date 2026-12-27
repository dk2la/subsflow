import CryptoKit
import Foundation

/// The Finding that a tracked item was confirmed from. The core keeps it, whatever the owner edits.
public struct ItemSource: Hashable, Sendable {
    /// The address of the Mailbox its Receipts are in.
    public let mailbox: String
    /// The id of the Finding. Later Receipts with the same one are for this item.
    public let findingID: Finding.ID

    public init(mailbox: String, findingID: Finding.ID) {
        self.mailbox = mailbox
        self.findingID = findingID
    }
}

extension Finding {
    var source: ItemSource { ItemSource(mailbox: mailbox, findingID: id) }

    /// The id of the item it becomes. It follows from the Finding, so two devices that confirm the same one
    /// before they sync get one item. Confirmed as the other kind, it is another item with Charges of its own.
    func itemID(as kind: ReceiptItem.Kind) -> UUID {
        let name = kind == self.kind ? id : "\(id)|\(kind.rawValue)"
        var bytes = Array(SHA256.hash(data: Data(name.utf8)).prefix(16))
        bytes[6] = bytes[6] & 0x0F | 0x80
        bytes[8] = bytes[8] & 0x3F | 0x80
        return bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }
}
