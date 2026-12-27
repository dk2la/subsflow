import SubsflowCore

extension ItemSource {
    /// Nil if nothing was stored.
    init?(storedMailbox mailbox: String, finding: String) {
        guard !finding.isEmpty else { return nil }
        self.init(mailbox: mailbox, findingID: finding)
    }
}
