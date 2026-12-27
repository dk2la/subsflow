import Foundation
import SubsflowCore

/// A tracked item whose Receipts come from a Finding.
protocol StoresSource: AnyObject {
    /// The Finding it was confirmed from. Both empty if the owner entered it by hand.
    var sourceMailbox: String { get set }
    var sourceFinding: String { get set }
    /// What the owner corrected about its Receipts, as JSON. Empty if nothing.
    var sourceCorrection: Data { get set }
    /// The date of the newest of its Receipts that were dismissed before it was confirmed.
    var sourceDismissedUntil: Date? { get set }
}

extension StoresSource {
    var source: ItemSource? {
        get {
            guard !sourceFinding.isEmpty else { return nil }
            var source = ItemSource(mailbox: sourceMailbox, findingID: sourceFinding)
            source.correction = try? JSONDecoder().decode(ItemSource.Correction.self, from: sourceCorrection)
            source.dismissedUntil = sourceDismissedUntil
            return source
        }
        set {
            sourceMailbox = newValue?.mailbox ?? ""
            sourceFinding = newValue?.findingID ?? ""
            sourceCorrection = newValue?.correction.flatMap { try? JSONEncoder().encode($0) } ?? Data()
            sourceDismissedUntil = newValue?.dismissedUntil
        }
    }
}

extension StoredSubscription {
    /// The one it was confirmed from, and any that a merge added.
    var sources: [ItemSource] {
        get {
            guard let source else { return [] }
            return [source] + ((try? JSONDecoder().decode([ItemSource].self, from: otherSources)) ?? [])
        }
        set {
            source = newValue.first
            otherSources = newValue.count > 1 ? (try? JSONEncoder().encode(Array(newValue.dropFirst()))) ?? Data() : Data()
        }
    }
}
