import Foundation

extension Subsflow {
    /// Hides the Receipts of a Finding for good. Only those the owner saw: one that arrived since then stays, and a
    /// new one from the same service makes a new Finding.
    public func dismiss(_ finding: Finding) async throws {
        guard let waiting = try await findings().first(where: { $0.id == finding.id }) else {
            throw FindingError.notFound
        }
        let seen = Set(finding.receipts.map(\.emailID))
        let shown = Dictionary(
            uniqueKeysWithValues: try await storage.scannedEmails().map { ($0.email, Set($0.receipts.map(\.findingID))) })
        let receipts = Set(
            waiting.receipts.filter { seen.contains($0.emailID) }.map { receipt in
                // An email that shows nothing else is dismissed as a whole. Another device may read a different name
                // in it, which must not bring it back.
                let isAlone = shown[receipt.email]?.count == 1
                return DismissedReceipt(receipt.email, findingID: isAlone ? nil : finding.id)
            })
        guard !receipts.isEmpty else { throw FindingError.notFound }
        try await dismiss(Array(receipts))
    }

    /// Hides a Receipt that couldn't be read for good.
    public func dismiss(_ receipt: UnreadableReceipt) async throws {
        let waiting = try await waiting(receipt)
        try await dismiss([DismissedReceipt(receipt.email, findingID: nil)], forgetting: waiting)
        // If this fails, the next Scan does it.
        try? await storage.forgetSenders(of: [receipt.email])
    }

    /// - Parameter unreadable: what it is saved as, to bring it back.
    private func dismiss(_ receipts: [DismissedReceipt], forgetting unreadable: UnreadableReceipt? = nil) async throws {
        try await storage.dismiss(receipts)
        await record(UndoableChange(.dismissed, [])) { core in
            if let unreadable {
                try await core.storage.save(ScannedEmail(unreadable.email, outcome: .unreadable(unreadable)))
            }
            try await core.storage.restore(receipts)
        }
    }

    /// The Receipt as it is saved. Throws if it no longer waits for review.
    func waiting(_ receipt: UnreadableReceipt) async throws -> UnreadableReceipt {
        guard let waiting = try await unreadableReceipts().first(where: { $0.email == receipt.email }) else {
            throw FindingError.notFound
        }
        return waiting
    }

    /// Deletes the senders and subjects that this device saved and that the owner no longer needs, because the Receipt has
    /// been read, filled in or dismissed, maybe on another device.
    func forgetSenders() async throws {
        let emails = try await storage.scannedEmails()
        let dismissals = Dismissals(try await storage.dismissedReceipts(), among: emails)
        let done = emails.filter { email in
            if case .receipts = email.outcome { return true }
            return dismissals.hides(email)
        }
        try await storage.forgetSenders(of: Set(done.map(\.email)))
    }

    /// What was learned from emails, without the Receipts the owner dismissed.
    func undismissedEmails() async throws -> [ScannedEmail] {
        let emails = try await storage.scannedEmails()
        let dismissals = Dismissals(try await storage.dismissedReceipts(), among: emails)
        var tracked: [Finding.ID: ItemSource] = [:]
        for source in try await trackedSources() { tracked[source.findingID] = source }
        return emails.compactMap { email in
            guard case .receipts(let receipts) = email.outcome else { return dismissals.hides(email) ? nil : email }
            var email = email
            email.outcome = .receipts(
                receipts.filter { receipt in
                    tracked[receipt.findingID].map { !dismissals.hides(receipt, of: $0) } ?? !dismissals.hides(receipt)
                })
            return email
        }
    }

    /// The Findings whose Receipts are for something tracked.
    func trackedSources() async throws -> [ItemSource] {
        try await storage.subscriptions().flatMap(\.sources) + storage.usageBasedServices().compactMap(\.source)
    }
}

/// Which Receipts are hidden because the owner dismissed them.
struct Dismissals {
    private let dismissed: Set<DismissedReceipt>
    /// The date of the newest one dismissed of each Finding.
    private var newest: [Finding.ID: Date] = [:]

    init(_ dismissed: [DismissedReceipt], among emails: [ScannedEmail]) {
        self.dismissed = Set(dismissed)
        for receipt in emails.flatMap(\.receipts) where isDismissed(receipt) {
            newest[receipt.findingID] = max(newest[receipt.findingID] ?? receipt.occurred, receipt.occurred)
        }
    }

    func newest(of finding: Finding.ID) -> Date? { newest[finding] }

    /// An email that couldn't be read.
    func hides(_ email: ScannedEmail) -> Bool { dismissed.contains(DismissedReceipt(email.email, findingID: nil)) }

    /// Older Receipts than a dismissed one of the same Finding are hidden too: a service that was dismissed comes back only
    /// with a newer Receipt, or with one the owner filled in.
    func hides(_ receipt: Receipt) -> Bool { hides(receipt, until: newest[receipt.findingID]) }

    /// A Receipt for something tracked is hidden only if the owner had dismissed it before they confirmed that. One
    /// dismissed later was dismissed on a device that didn't know of it yet, and its Charge stays.
    func hides(_ receipt: Receipt, of source: ItemSource) -> Bool {
        guard let before = source.dismissedUntil, let newest = newest[receipt.findingID] else { return false }
        return hides(receipt, until: min(before, newest))
    }

    private func hides(_ receipt: Receipt, until newest: Date?) -> Bool {
        guard let newest, receipt.occurred <= newest else { return false }
        return isDismissed(receipt) || receipt.occurred < newest && receipt.filledIn != true
    }

    private func isDismissed(_ receipt: Receipt) -> Bool {
        dismissed.contains(DismissedReceipt(receipt.email, findingID: nil))
            || dismissed.contains(DismissedReceipt(receipt.email, findingID: receipt.findingID))
    }
}
