import Foundation

extension Subsflow {
    /// The connected Mailboxes, by address.
    ///
    /// Two devices that hadn't synced may each have connected their own spelling of one Gmail address. Only one of them
    /// counts, the same on every device.
    public func mailboxes() async throws -> [ConnectedMailbox] {
        Dictionary(grouping: try await storage.mailboxes()) { GmailAddress.canonical($0.address) }.values
            .compactMap { spellings in
                spellings.min { ($0.lastScan == nil ? 1 : 0, $0.address) < ($1.lastScan == nil ? 1 : 0, $1.address) }
            }
            .sorted { $0.address < $1.address }
    }

    /// Connects a Mailbox with an app password, once Google has accepted it. A Mailbox that is already connected
    /// gets the new password or switches to it, and keeps everything else. If this throws, nothing has changed.
    @discardableResult
    public func connect(_ address: String, appPassword: Secret) async throws -> MailboxChange {
        let address = try await listedAddress(for: address)
        let gmail = try await connector.open(
            ConnectedMailbox(address: address, connection: .appPassword), secret: appPassword)
        try await closing(gmail) { try await gmail.checkAccess() }

        return try await uninterrupted { [self] in
            let old = try await connection(of: address)
            // The password goes first: a Mailbox without one would look connected but not work.
            try await secrets.save(appPassword, for: .appPassword(address))
            do {
                try await storage.connectMailbox(address, through: .appPassword)
            } catch {
                if old != .appPassword {
                    do {
                        try await secrets.remove(.appPassword(address))
                    } catch _ {
                        throw LeftoverAccess.appPassword(address).added(to: error)
                    }
                }
                throw error
            }
            let key = try? await secrets.secret(.composioKey)
            let leftover = await giveUp(old, of: address, for: .appPassword, composioKeys: [key].compactMap(\.self))
            return try await change(address, leftover)
        }
    }

    /// Forgets a Mailbox and how to reach it. What was found in it stays.
    /// - Returns: access that couldn't be given up, for the owner to deal with.
    @discardableResult
    public func disconnect(_ address: ConnectedMailbox.ID) async throws -> [LeftoverAccess] {
        try await uninterrupted { [self] in
            let key = try? await secrets.secret(.composioKey)
            var leftovers: [LeftoverAccess] = []
            // Every spelling, or another one would take its place.
            for mailbox in try await storage.mailboxes()
            where GmailAddress.canonical(mailbox.address) == GmailAddress.canonical(address) {
                if mailbox.connection == .appPassword { try await secrets.remove(.appPassword(mailbox.address)) }
                try await storage.disconnectMailbox(mailbox.address)
                let leftover = await giveUp(
                    mailbox.connection, of: mailbox.address, for: nil, composioKeys: [key].compactMap(\.self))
                if let leftover { leftovers.append(leftover) }
            }
            return leftovers
        }
    }

    /// Throws `ReceiptReaderError` if Receipts can't be read now, which would stop any Scan. For OpenRouter it only looks
    /// for a key and a model, without a request, so it can be called often. A Scan checks whether they work.
    public func checkReader() async throws {
        switch await readingSettings().reader {
        case .onDevice: try await reader.checkReady()
        case .openRouter: _ = try await openRouterReader()
        }
    }

    /// Scans a connected Mailbox.
    /// - Parameters:
    ///   - range: nil for everything since the last Scan. The first Scan needs a range.
    ///   - isAutomatic: whether the owner didn't ask for it. What may only be a bad moment for reading Receipts, such as in
    ///     the background, is then tried again later and doesn't go to the review list.
    @discardableResult
    public func scan(
        _ address: ConnectedMailbox.ID, _ range: ScanRange? = nil, isAutomatic: Bool = false,
        onProgress: @Sendable (ScanProgress) -> Void = { _ in }
    ) async throws -> ScanReport {
        guard let mailbox = try await mailboxes().first(where: { $0.address == address }) else {
            throw ScanError.notConnected
        }
        let interval = try (range ?? mailbox.rangeSinceLastScan(now: now())).interval(now: now())

        guard scanActivity.begin(address) else { throw ScanError.alreadyRunning }
        defer { scanActivity.end(address) }
        let report: ScanReport
        do {
            report = try await withMailbox(address) {
                try await scan($0, .between(interval), isAutomatic: isAutomatic, onProgress: onProgress)
            }
        } catch {
            // An interrupted Scan can carry on at once.
            if !(error is CancellationError), !Task.isCancelled { scanActivity.postpone(address, now: now()) }
            throw error
        }
        scanActivity.forgetFailure(of: address)

        // Read again, because another device may have Scanned it meanwhile. A Scan that leaves a gap after the last one
        // doesn't count, or the gap would never be Scanned.
        let last = try await storage.mailboxes().first { $0.address == address }?.lastScan
        // One in the future comes from a wrong clock, and would otherwise stay.
        let now = now()
        if last.map({ interval.start <= $0 && $0 < interval.end || $0 > now }) ?? true {
            try await storage.saveLastScan(of: address, interval.end)
        }
        return report
    }

    /// Opens a connected Mailbox through its connection, and closes it afterwards.
    func withMailbox<Result>(
        _ address: ConnectedMailbox.ID, _ work: (any Mailbox) async throws -> Result
    ) async throws -> Result {
        // Something found by another device may have another spelling of the address.
        let same = GmailAddress.canonical(address)
        guard let mailbox = try await mailboxes().first(where: { GmailAddress.canonical($0.address) == same }) else {
            throw ScanError.notConnected
        }
        guard let secret = try await secrets.secret(mailbox.connection.secretKey(for: mailbox.address)) else {
            throw mailbox.missingSecret
        }
        let gmail = try await connector.open(mailbox, secret: secret)
        return try await closing(gmail) { try await work(gmail) }
    }

    func closing<Result>(_ mailbox: any Mailbox, _ work: () async throws -> Result) async throws -> Result {
        do {
            let result = try await work()
            await mailbox.close()
            return result
        } catch {
            await mailbox.close()
            throw error
        }
    }

    /// The address a Mailbox is listed under, however the owner spells it. Everything found in it has that address, even
    /// if it isn't connected now.
    func listedAddress(for typed: String) async throws -> ConnectedMailbox.ID {
        let address = GmailAddress.trimmed(typed)
        guard GmailAddress.isValid(address) else {
            throw MailboxError.signInRefused("Enter the whole Gmail address, such as you@gmail.com.")
        }
        func isSame(_ other: String) -> Bool { GmailAddress.canonical(other) == GmailAddress.canonical(address) }
        if let known = try await mailboxes().first(where: { isSame($0.address) }) { return known.address }
        return try await storage.scannedEmails().map(\.email.mailbox).filter(isSame).min() ?? address
    }

    func connection(of address: ConnectedMailbox.ID) async throws -> MailboxConnection? {
        try await mailboxes().first { $0.address == address }?.connection
    }

    func change(_ address: ConnectedMailbox.ID, _ leftover: LeftoverAccess?) async throws -> MailboxChange {
        guard let mailbox = try await mailboxes().first(where: { $0.address == address }) else {
            throw ScanError.notConnected
        }
        scanActivity.forgetFailure(of: address)
        return MailboxChange(mailbox: mailbox, leftovers: [leftover].compactMap(\.self))
    }

    /// Finishes even if the caller is cancelled, so that access isn't left half changed.
    func uninterrupted<Result: Sendable>(_ work: @escaping @Sendable () async throws -> Result) async throws -> Result {
        try await Task { try await work() }.value
    }
}

extension ConnectedMailbox {
    fileprivate var missingSecret: MailboxError {
        let secret =
            switch connection {
            case .appPassword: "the app password for \(address)"
            case .composio: "the Composio key that \(address) needs"
            }
        return .signInRefused(
            """
            This device doesn't have \(secret). It may still be arriving through iCloud Keychain. \
            You can also enter it again.
            """)
    }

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
    case alreadyRunning
}

extension ScanError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notConnected: "This Mailbox is no longer connected."
        case .needsRange: "Choose a time range for the first Scan."
        case .alreadyRunning: "This Mailbox is being Scanned already."
        }
    }
}
