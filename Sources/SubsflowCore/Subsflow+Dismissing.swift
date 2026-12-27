import Foundation


extension Subsflow {
    /// Hides the Receipts of a Finding for good. Only those the owner saw: one that arrived since then stays, and a
    /// new one from the same service makes a new Finding.
    /// - Returns: what to pass to `undo`.
    @discardableResult
    public func dismiss(_ finding: Finding) async throws -> Dismissal {
        guard let waiting = try await findings().first(where: { $0.id == finding.id }) else {
            throw FindingError.notFound
        }
        let seen = Set(finding.receipts.map(\.emailID))
        let shown = Dictionary(
            try await storage.scannedEmails().map { ([$0.mailbox, $0.emailID.hex], $0.findingIDs) },
            uniquingKeysWith: { $0.union($1) })
        let receipts = Set(
            waiting.receipts.filter { seen.contains($0.emailID) }.map { receipt in
                // An email that shows nothing else is dismissed as a whole. Another device may read a different name
                // in it, which must not bring it back.
                let isAlone = shown[[receipt.mailbox, receipt.emailID.hex]]?.count == 1
                return DismissedReceipt(
                    mailbox: receipt.mailbox, emailID: receipt.emailID, findingID: isAlone ? nil : finding.id)
            })
        guard !receipts.isEmpty else { throw FindingError.notFound }
        return try await dismiss(Array(receipts))
    }

    /// Hides a Receipt that couldn't be read for good.
    /// - Returns: what to pass to `undo`.
    @discardableResult
    public func dismiss(_ receipt: UnreadableReceipt) async throws -> Dismissal {
        try await checkIsWaiting(receipt)
        return try await dismiss([
            DismissedReceipt(mailbox: receipt.mailbox, emailID: receipt.emailID, findingID: nil)
        ])
    }

    /// Brings back what a dismissal hid.
    public func undo(_ dismissal: Dismissal) async throws { try await storage.restore(dismissal.receipts) }

    private func dismiss(_ receipts: [DismissedReceipt]) async throws -> Dismissal {
        try await storage.dismiss(receipts)
        return Dismissal(receipts: receipts)
    }

    func checkIsWaiting(_ receipt: UnreadableReceipt) async throws {
        let isWaiting = try await unreadableReceipts().contains {
            $0.mailbox == receipt.mailbox && $0.emailID == receipt.emailID
        }
        guard isWaiting else { throw FindingError.notFound }
    }

    /// What was learned from emails, without the Receipts the owner dismissed. Older Receipts than a dismissed one of
    /// the same Finding are left out too: a service that was dismissed comes back only with a newer Receipt.
    func undismissedEmails() async throws -> [ScannedEmail] {
        let dismissed = Set(try await storage.dismissedReceipts())
        func isDismissed(_ email: ScannedEmail, _ findingID: Finding.ID?) -> Bool {
            dismissed.contains(
                DismissedReceipt(mailbox: email.mailbox, emailID: email.emailID, findingID: findingID))
        }

        let emails = try await storage.scannedEmails()
        var newest: [Finding.ID: Date] = [:]
        for email in emails {
            for receipt in email.receipts where isDismissed(email, nil) || isDismissed(email, receipt.findingID) {
                newest[receipt.findingID] = max(newest[receipt.findingID] ?? receipt.date, receipt.date)
            }
        }
        return emails.compactMap { email in
            guard !isDismissed(email, nil) else { return nil }
            guard case .receipts(let receipts) = email.outcome else { return email }
            var email = email
            email.outcome = .receipts(
                receipts.filter {
                    !isDismissed(email, $0.findingID) && $0.date >= newest[$0.findingID] ?? .distantPast
                })
            return email
        }
    }
}

extension ScannedEmail {
    fileprivate var receipts: [Receipt] {
        guard case .receipts(let receipts) = outcome else { return [] }
        return receipts
    }

    fileprivate var findingIDs: Set<Finding.ID> { Set(receipts.map(\.findingID)) }
}
