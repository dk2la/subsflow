import Foundation

extension Subsflow {
    /// The connected Mailboxes, by address.
    public func mailboxes() async throws -> [ConnectedMailbox] {
        try await storage.mailboxes().sorted { $0.address < $1.address }
    }

    /// Connects a Mailbox with an app password, once Google has accepted it. A Mailbox that is already connected
    /// gets the new password and keeps everything else.
    @discardableResult
    public func connect(_ address: String, appPassword: Secret) async throws -> ConnectedMailbox {
        let address = GmailAddress.trimmed(address)
        guard GmailAddress.isValid(address) else {
            throw MailboxError.signInRefused("Enter the whole Gmail address, such as you@gmail.com.")
        }
        let known = try await storage.mailboxes().first {
            GmailAddress.canonical($0.address) == GmailAddress.canonical(address)
        }
        var mailbox = known ?? ConnectedMailbox(address: address, connection: .appPassword)
        mailbox.connection = .appPassword

        let gmail = try await connector.open(mailbox, secret: appPassword)
        try await closing(gmail) { try await gmail.checkAccess() }

        // The password goes first: a Mailbox without one would look connected but not work.
        try await secrets.save(appPassword, for: mailbox.connection.secretKey(for: mailbox.address))
        let isKnown = try await storage.updateMailbox(mailbox.address) { $0.connection = .appPassword }
        if !isKnown { try await storage.save(mailbox) }
        return mailbox
    }

    /// Forgets a Mailbox and its password. What was found in it stays.
    public func disconnect(_ address: ConnectedMailbox.ID) async throws {
        guard let mailbox = try await storage.mailboxes().first(where: { $0.address == address }) else { return }
        try await secrets.remove(mailbox.connection.secretKey(for: address))
        try await storage.removeMailbox(address)
    }

    /// Throws `ReceiptReaderError` if Receipts can't be read now, which would stop any Scan.
    public func checkReader() async throws { try await reader.checkReady() }

    /// Scans a connected Mailbox.
    /// - Parameter range: nil for everything since the last Scan. The first Scan needs a range.
    @discardableResult
    public func scan(
        _ address: ConnectedMailbox.ID, _ range: ScanRange? = nil,
        onProgress: @Sendable (ScanProgress) -> Void = { _ in }
    ) async throws -> ScanReport {
        guard let mailbox = try await storage.mailboxes().first(where: { $0.address == address }) else {
            throw ScanError.notConnected
        }
        let interval = try (range ?? mailbox.rangeSinceLastScan(now: now())).interval(now: now())

        guard let secret = try await secrets.secret(mailbox.connection.secretKey(for: address)) else {
            throw MailboxError.signInRefused(
                """
                This device doesn't have the app password for \(address). It may still be arriving through iCloud \
                Keychain. You can also enter it again.
                """)
        }
        let gmail = try await connector.open(mailbox, secret: secret)
        let report = try await closing(gmail) { try await scan(gmail, .between(interval), onProgress: onProgress) }

        _ = try await storage.updateMailbox(address) { mailbox in
            // A Scan that leaves a gap after the last one doesn't move it, or the gap would never be Scanned.
            guard let last = mailbox.lastScan else { return mailbox.lastScan = interval.end }
            if interval.start <= last { mailbox.lastScan = max(last, interval.end) }
        }
        return report
    }

    private func closing<Result>(_ mailbox: any Mailbox, _ work: () async throws -> Result) async throws -> Result {
        do {
            let result = try await work()
            await mailbox.close()
            return result
        } catch {
            await mailbox.close()
            throw error
        }
    }
}

extension ConnectedMailbox {
    /// Overlaps the last Scan by a day, because an email can take a while to be listed.
    fileprivate func rangeSinceLastScan(now: Date) throws -> ScanRange {
        guard let lastScan else { throw ScanError.needsRange }
        return .between(DateInterval(start: min(lastScan, now).addingTimeInterval(-86_400), end: now))
    }
}

public enum ScanError: Error, Equatable {
    case notConnected
    /// The Mailbox was never Scanned, so the owner has to choose a time range.
    case needsRange
}

extension ScanError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notConnected: "This Mailbox is no longer connected."
        case .needsRange: "Choose a time range for the first Scan."
        }
    }
}
