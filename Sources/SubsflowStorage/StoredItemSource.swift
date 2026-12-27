import Foundation
import SubsflowCore

/// A tracked item whose Receipts come from one or more Findings.
protocol StoresSources: AnyObject {
    /// The Finding it was confirmed from. Both empty if the owner entered it by hand.
    var sourceMailbox: String { get set }
    var sourceFinding: String { get set }
    /// Any others, as JSON. Empty if there are none.
    var otherSources: Data { get set }
}

extension StoresSources {
    var sources: [ItemSource] {
        get {
            guard !sourceFinding.isEmpty else { return [] }
            let others = try? JSONDecoder().decode([ItemSource].self, from: otherSources)
            return [ItemSource(mailbox: sourceMailbox, findingID: sourceFinding)] + (others ?? [])
        }
        set {
            sourceMailbox = newValue.first?.mailbox ?? ""
            sourceFinding = newValue.first?.findingID ?? ""
            otherSources = newValue.count > 1 ? (try? JSONEncoder().encode(Array(newValue.dropFirst()))) ?? Data() : Data()
        }
    }
}
