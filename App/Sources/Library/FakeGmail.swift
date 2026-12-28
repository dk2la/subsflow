#if DEBUG
import Foundation
import SubsflowCore

// Made-up Mailboxes and a made-up reader, for looking at the screens without an account or Apple Intelligence.
// Used only with SUBSFLOW_FAKE_GMAIL, and left out of release builds altogether.

/// Accepts any address and any app password or Composio key except `wrong`. A Mailbox whose address starts with
/// `broken` connects, but can't be Scanned, and one that starts with `ended` loses its connection. Composio's sign-in
/// opens a harmless page and succeeds after a few seconds, or after a minute if the address starts with `slow`. An
/// address that starts with `kept` can't be removed from Composio. With `SUBSFLOW_HOURS_AHEAD`, one that starts with `fades`
/// can't be reached, and one that starts with `lapsed` refuses the password.
struct FakeGmailConnector: MailboxConnector {
    func open(_ mailbox: ConnectedMailbox, secret: Secret) -> any Mailbox {
        FakeGmailMailbox(address: mailbox.address, isRefused: secret.value == "wrong")
    }

    func checkComposioKey(_ key: Secret) async throws {
        try await Task.sleep(for: .milliseconds(500))
        if key.value == "wrong" { throw MailboxError.signInRefused("Composio refused the API key.") }
    }

    func signInThroughComposio(
        to address: String, key: Secret, openSignIn: @Sendable (URL) async throws -> Void
    ) async throws -> String {
        try await checkComposioKey(key)
        try await openSignIn(URL(string: "https://example.com")!)
        try await Task.sleep(for: .seconds(address.hasPrefix("slow") ? 60 : 4))
        return "made-up-\(address)"
    }

    func removeFromComposio(_ account: String, key: Secret, revoking: Bool) async throws {
        if account.hasPrefix("made-up-kept") { throw MailboxError.unreachable("Made-up failure.") }
    }
}

private struct FakeGmailMailbox: Mailbox {
    let address: String
    let isRefused: Bool

    func checkAccess() async throws {
        try await Task.sleep(for: .milliseconds(500))
        if isRefused { throw MailboxError.signInRefused("Google refused the app password for \(address).") }
    }

    func headers(in range: DateInterval) async throws -> [EmailHeader] {
        try await checkAccess()
        if address.hasPrefix("broken") {
            throw MailboxError.unreachable("The connection to Gmail was lost. Try again.")
        }
        if address.hasPrefix("ended") {
            throw MailboxError.signInRefused("Google no longer gives access to \(address). Connect it again.")
        }
        if ProcessInfo.processInfo.environment["SUBSFLOW_HOURS_AHEAD"] != nil {
            if address.hasPrefix("fades") { throw MailboxError.unreachable("Gmail didn't answer in time. Try again.") }
            if address.hasPrefix("lapsed") {
                throw MailboxError.signInRefused("Google refused the app password for \(address).")
            }
        }
        return FakeEmail.all.indices.map { index in
            EmailHeader(
                id: GmailMessageID(UInt64(index + 1)), sender: "Made up <billing@shop.example>",
                subject: FakeEmail.all[index].subject,
                date: Date().addingTimeInterval(-86_400 * FakeEmail.all[index].daysAgo))
        }
    }

    func text(of id: GmailMessageID) -> String? { "Made up" }
}

/// Knows an app password for every Mailbox, so that a store can be opened again.
struct FakeSecrets: SecretStorage {
    private let entered = InMemorySecrets()

    func secret(_ key: SecretKey) async -> Secret? {
        if let secret = await entered.secret(key) { return secret }
        if case .appPassword = key { return Secret("made up") }
        return nil
    }

    func save(_ secret: Secret, for key: SecretKey) async { await entered.save(secret, for: key) }
    func remove(_ key: SecretKey) async { await entered.remove(key) }
}

struct FakeReceiptReader: ReceiptReader {
    func checkReady() {}

    func read(_ email: Email) async throws -> ReadingResult {
        try await Task.sleep(for: .milliseconds(400))
        return FakeEmail.all.first { $0.subject == email.header.subject }?.result ?? .items([])
    }
}

nonisolated struct FakeEmail {
    /// The one that the made-up OpenRouter can read.
    static let thai = "ใบเสร็จรับเงินของคุณ"

    let subject: String
    let daysAgo: Double
    let result: ReadingResult

    static let all: [FakeEmail] = [
        item("Your receipt from Streamly", 5, "Streamly", Money(9.99, "EUR"), .init(1, .month)),
        item("Your receipt from Streamly", 35, "Streamly", Money(8.99, "EUR"), .init(1, .month)),
        item("Invoice from Slate Boards", 200, "Slate Boards", Money(1290, "THB"), .init(1, .year)),
        item("Your receipt from Quill", 3, "Quill", nil, nil),
        item("Your free trial of Pixel Forge", 2, "Pixel Forge", Money(24, "USD"), .init(1, .month), isTrial: true),
        item("Nimbus Cloud invoice", 12, "Nimbus Cloud", Money(3.2, "USD"), nil, .usageBased),
        item("Nimbus Cloud invoice", 42, "Nimbus Cloud", Money(7.45, "USD"), nil, .usageBased),
        item("Receipt for your lamp", 9, "Lamp Shop", Money(40, "EUR"), nil, .oneTime),
        FakeEmail(
            subject: thai, daysAgo: 8,
            result: .couldNotRead(reason: "Apple's model doesn't support this language.")),
        FakeEmail(
            subject: "Ваш чек", daysAgo: 20,
            result: .couldNotRead(reason: "Apple's model doesn't support this language.")),
    ]

    private static func item(
        _ subject: String, _ daysAgo: Double, _ service: String, _ price: Money?, _ renewal: RenewalInterval?,
        _ kind: ReceiptItem.Kind = .subscription, isTrial: Bool = false
    ) -> FakeEmail {
        let item = ReceiptItem(service: service, kind: kind, price: price, renewal: renewal, isTrial: isTrial)
        return FakeEmail(subject: "\(subject) (\(Int(daysAgo)))", daysAgo: daysAgo, result: .items([item]))
    }
}
#endif
