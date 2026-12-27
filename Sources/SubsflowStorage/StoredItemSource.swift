import Foundation
import SubsflowCore

/// A tracked item whose Receipts come from one or more Findings.
protocol StoresSources: AnyObject {
    /// The Finding it was confirmed from. Both empty if the owner entered it by hand.
    var sourceMailbox: String { get set }
    var sourceFinding: String { get set }
    /// What the owner corrected about its Receipts, as JSON. Empty if nothing.
    var sourceCorrection: Data { get set }
    /// The date of the newest of its Receipts that were dismissed before it was confirmed.
    var sourceDismissedUntil: Date? { get set }
    /// Any others, as JSON. Empty if there are none.
    var otherSources: Data { get set }
}

extension StoresSources {
    var sources: [ItemSource] {
        get {
            guard !sourceFinding.isEmpty else { return [] }
            var first = ItemSource(mailbox: sourceMailbox, findingID: sourceFinding)
            first.correction = try? JSONDecoder().decode(ItemSource.Correction.self, from: sourceCorrection)
            first.dismissedUntil = sourceDismissedUntil
            let others = try? JSONDecoder().decode([ItemSource].self, from: otherSources)
            return [first] + (others ?? [])
        }
        set {
            sourceMailbox = newValue.first?.mailbox ?? ""
            sourceFinding = newValue.first?.findingID ?? ""
            sourceCorrection = newValue.first?.correction.flatMap { try? JSONEncoder().encode($0) } ?? Data()
            sourceDismissedUntil = newValue.first?.dismissedUntil
            otherSources = newValue.count > 1 ? (try? JSONEncoder().encode(Array(newValue.dropFirst()))) ?? Data() : Data()
        }
    }
}
