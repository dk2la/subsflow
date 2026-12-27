import Foundation

/// An email that the Receipt filter let through. Readers get no others.
struct LikelyReceipt {
    let email: Email

    /// Nil if it doesn't look like a Receipt.
    init?(_ header: EmailHeader, text: String) {
        switch ReceiptFilter.verdict(on: header) {
        case .receipt: break
        case .possible: guard ReceiptFilter.mentionsAmount(text) else { return nil }
        case .other: return nil
        }
        email = Email(header: header, text: text)
    }
}

/// Reads the emails of one Scan, each as the owner's settings say at that moment. So nothing more is sent once the owner
/// has switched OpenRouter off.
struct EmailReading {
    private let core: Subsflow
    private let isAutomatic: Bool
    /// The reader that was found ready.
    private var ready: ReaderChoice?
    /// Why OpenRouter couldn't be used for a Receipt sent automatically. The rest of the Scan doesn't ask it again.
    private var openRouterProblem: String?

    init(_ core: Subsflow, isAutomatic: Bool) {
        self.core = core
        self.isAutomatic = isAutomatic
    }

    /// Throws `ReceiptReaderError` if the chosen reader can't be used now.
    mutating func checkReady() async throws { _ = try await chosenReader() }

    /// In an automatic Scan the result can be `.readerFailed`, and the email is then left for a later Scan. When the owner
    /// is there, such a Receipt counts as unreadable.
    mutating func read(_ receipt: LikelyReceipt) async throws -> ReadingResult {
        let (choice, reader) = try await chosenReader()
        var result = try await reader.read(receipt.email)
        if case .readerFailed(let reason) = result, !isAutomatic { result = .couldNotRead(reason: reason) }
        guard choice == .onDevice, case .couldNotRead(let reason) = result else { return result }
        guard await core.readingSettings().sendsUnreadable else { return result }
        return try await send(receipt, unreadableBecause: reason)
    }

    private mutating func chosenReader() async throws -> (ReaderChoice, any ReceiptReader) {
        let choice = await core.readingSettings().reader
        let reader =
            switch choice {
            case .onDevice: core.reader
            case .openRouter: try await core.openRouterReader()
            }
        if ready != choice {
            try await reader.checkReady()
            ready = choice
        }
        return (choice, reader)
    }

    /// A failure leaves the Receipt to the owner and doesn't stop the Scan, which can go on without OpenRouter. A locked
    /// Keychain does stop it, because that passes by itself.
    private mutating func send(_ receipt: LikelyReceipt, unreadableBecause reason: String) async throws -> ReadingResult {
        if openRouterProblem == nil {
            do {
                return try await core.openRouterReader().read(receipt.email)
            } catch {
                if error is CancellationError || error is SecretsLocked || Task.isCancelled { throw error }
                openRouterProblem = error.localizedDescription
            }
        }
        return .couldNotRead(reason: "\(reason) OpenRouter couldn't be used: \(openRouterProblem ?? "")")
    }
}

extension ScannedEmail {
    /// What remains of an email after reading it.
    /// - Parameter timeZone: where the owner is.
    init(_ result: ReadingResult, of header: EmailHeader, in mailbox: String, timeZone: TimeZone) {
        let outcome: Outcome =
            switch result {
            case .items(let items):
                .receipts(
                    items.filter { $0.kind != .oneTime }.map {
                        Receipt(mailbox: mailbox, emailID: header.id, date: $0.date ?? header.date, item: $0,
                            received: header.date, receivedDay: CalendarDay(header.date, in: timeZone))
                    })
            case .couldNotRead(let reason), .readerFailed(let reason):
                .unreadable(
                    UnreadableReceipt(
                        mailbox: mailbox, emailID: header.id, date: header.date, sender: header.sender,
                        subject: header.subject, reason: reason))
            }
        self.init(EmailReference(mailbox, header.id), outcome: outcome)
    }
}
