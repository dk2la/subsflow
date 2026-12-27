import Foundation

// The rule for what may reach OpenRouter is here and in `EmailReading`: `openRouterReader()` is the only way to a reader
// that sends emails, and it is given only a `LikelyReceipt`.

extension Subsflow {
    // MARK: Settings

    /// How this device reads Receipts.
    public func readingSettings() async -> ReadingSettings { await readingSettingsStorage.readingSettings() }

    /// Chooses what reads Receipts from now on, also in a Scan that is running. OpenRouter needs a key and a model first.
    public func chooseReader(_ reader: ReaderChoice) async throws {
        if reader == .openRouter { _ = try await openRouterReader() }
        await changeReadingSettings { $0.reader = reader }
    }

    /// Sends Receipts that later Scans can't read on this device to OpenRouter by themselves, or stops doing so. It needs a
    /// key and a model first.
    public func sendUnreadableToOpenRouter(automatically isOn: Bool) async throws {
        if isOn { _ = try await openRouterReader() }
        await changeReadingSettings { $0.sendsUnreadable = isOn }
    }

    public func chooseOpenRouterModel(_ id: OpenRouterModel.ID) async {
        await changeReadingSettings { $0.model = id }
    }

    private func changeReadingSettings(_ change: (inout ReadingSettings) -> Void) async {
        var settings = await readingSettings()
        change(&settings)
        await readingSettingsStorage.save(settings)
    }

    // MARK: Key

    /// Whether this device has an OpenRouter key, entered here or synced from another device.
    public func hasOpenRouterKey() async throws -> Bool { try await secrets.secret(.openRouterKey) != nil }

    /// Keeps the owner's OpenRouter key once OpenRouter has accepted it. That sends no email, and allows sending none.
    public func saveOpenRouterKey(_ key: Secret) async throws {
        try await openRouter.check(key)
        try await secrets.save(key, for: .openRouterKey)
    }

    /// Forgets the key on all of the owner's devices. This one goes back to reading on the device only.
    public func removeOpenRouterKey() async throws {
        // First, so that nothing more is sent even if the key can't be removed.
        await changeReadingSettings { $0 = ReadingSettings(model: $0.model) }
        try await secrets.remove(.openRouterKey)
    }

    /// The models the owner can choose from, by name.
    public func openRouterModels() async throws -> [OpenRouterModel] {
        guard let key = try await secrets.secret(.openRouterKey) else { throw Self.missingKey }
        return try await openRouter.models(for: key)
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Throws `ReceiptReaderError` until there is a key and a model. Makes no request.
    func openRouterReader() async throws -> any ReceiptReader {
        guard let key = try await secrets.secret(.openRouterKey) else { throw Self.missingKey }
        guard let model = await readingSettings().model else {
            throw ReceiptReaderError.notReady("Choose an OpenRouter model in Settings first.")
        }
        return openRouter.reader(key: key, model: model)
    }

    private static let missingKey = ReceiptReaderError.notReady(
        """
        This device has no OpenRouter key. Add one in Settings, or wait if you added it on another device: it may still \
        be arriving through iCloud Keychain.
        """)

    // MARK: One email

    /// Sends one unreadable Receipt to OpenRouter, whatever the settings say about Scans, and records what it shows. It
    /// downloads that email again and no other.
    ///
    /// If this throws, nothing has changed and the Receipt still waits for review. If OpenRouter can't read it either, it
    /// waits with the new reason.
    @discardableResult
    public func readWithOpenRouter(_ id: GmailMessageID, in mailbox: String) async throws -> ScannedEmail.Outcome {
        let receipt = try await waitingReceipt(id, in: mailbox)
        // Before the download, which would be for nothing.
        let reader = try await openRouterReader()

        let header = EmailHeader(id: id, sender: receipt.sender, subject: receipt.subject, date: receipt.date)
        guard ReceiptFilter.verdict(on: header) != .other else { throw SendingError.notAReceipt }
        guard let text = try await withMailbox(mailbox, { try await $0.text(of: id) }) else {
            throw SendingError.emailIsGone
        }
        guard let email = LikelyReceipt(header, text: text) else { throw SendingError.notAReceipt }

        // The owner may have dismissed it or filled it in during the download, and again while it is read.
        _ = try await waitingReceipt(id, in: mailbox)
        let read = ScannedEmail(try await reader.read(email.email), of: header, in: mailbox, timeZone: timeZone())
        _ = try await waitingReceipt(id, in: mailbox)
        try await storage.save(read)
        return read.outcome
    }

    /// Throws unless it is in the review list, so a dismissed Receipt is never sent.
    private func waitingReceipt(_ id: GmailMessageID, in mailbox: String) async throws -> UnreadableReceipt {
        let waiting = try await unreadableReceipts().first { $0.email == EmailReference(mailbox, id) }
        guard let waiting else { throw SendingError.notUnreadable }
        return waiting
    }
}
