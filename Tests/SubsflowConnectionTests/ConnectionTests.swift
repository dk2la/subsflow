#if os(macOS)
    import AppKit
    import Foundation
    import Security
    import SubsflowAdapters
    import SubsflowCore
    import Testing

    /// Reads one real Mailbox through both connections. Skipped unless it is asked for: the README says how.
    ///
    /// The Mailbox is private, so a failure reports only numbers. Emails must never be passed to `#expect`,
    /// which prints what it is given.
    @Suite(
        .enabled(if: Credentials.address != nil, "Needs a real Mailbox: set SUBSFLOW_TEST_MAILBOX to its address"),
        .enabled(if: Credentials.areSaved, "Needs an app password and a Composio API key in the Keychain"))
    struct ConnectionTests {
        @Test(.timeLimit(.minutes(30)))
        func bothConnectionsGiveTheSameEmailTheSameGmailMessageID() async throws {
            let address = try #require(Credentials.address)
            let appPassword = IMAPMailbox(
                address: address, password: AppPassword(try Credentials.read(Credentials.appPassword)))
            let composio = try await ComposioSignIn(key: ComposioKey(try Credentials.read(Credentials.composioKey)))
                .mailbox(for: address) { link in _ = await MainActor.run { NSWorkspace.shared.open(link) } }

            // Ends an hour ago, so that an email arriving during the test makes no difference.
            let end = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 3600).rounded(.down))
            let range = DateInterval(start: end.addingTimeInterval(-Double(Credentials.days) * 86_400), end: end)
            let overIMAP = try await emails(appPassword, range)
            let overComposio = try await emails(composio, range)

            let shared = Set(overIMAP.keys).intersection(overComposio.keys)
            let onlyIMAP = overIMAP.count - shared.count
            let onlyComposio = overComposio.count - shared.count
            #expect(!shared.isEmpty, "No email in common. Try more days with SUBSFLOW_TEST_DAYS")
            #expect(onlyIMAP == 0, "Emails found only with the app password")
            #expect(onlyComposio == 0, "Emails found only through Composio")

            // The same id has to mean the same email.
            let different = shared.filter { !isSameEmail(overIMAP[$0]!, overComposio[$0]!) }.count
            #expect(different == 0, "Emails with the same id but another date or subject")

            var differentTexts = 0
            for id in shared.sorted(by: { $0.value > $1.value }).prefix(3) {
                let text = try await appPassword.text(of: id)
                let other = try await composio.text(of: id)
                if text == nil || text != other { differentTexts += 1 }
            }
            #expect(differentTexts == 0, "Emails whose text differs, out of the newest 3")
            await appPassword.close()
        }

        private func emails(_ mailbox: any Mailbox, _ range: DateInterval) async throws -> [GmailMessageID: EmailHeader] {
            let headers = try await mailbox.headers(in: range).filter { range.start <= $0.date && $0.date < range.end }
            return Dictionary(headers.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }

        private func isSameEmail(_ one: EmailHeader, _ other: EmailHeader) -> Bool {
            func words(_ header: EmailHeader) -> [Substring] { header.subject.split(whereSeparator: \.isWhitespace) }
            // IMAP gives whole seconds and the Gmail API milliseconds.
            return abs(one.date.timeIntervalSince(other.date)) < 1 && words(one) == words(other)
        }
    }

    private enum Credentials {
        static let appPassword = "app-password"
        static let composioKey = "composio-key"

        private static let environment = ProcessInfo.processInfo.environment
        static var address: String? { environment["SUBSFLOW_TEST_MAILBOX"].flatMap { $0.isEmpty ? nil : $0 } }
        static var days: Int { environment["SUBSFLOW_TEST_DAYS"].flatMap(Int.init) ?? 7 }

        /// Looks without reading, so that macOS doesn't ask for permission yet.
        static var areSaved: Bool {
            [appPassword, composioKey].allSatisfy { SecItemCopyMatching(query($0) as CFDictionary, nil) == errSecSuccess }
        }

        static func read(_ account: String) throws -> String {
            var query = query(account)
            query[kSecReturnData] = true
            var result: CFTypeRef?
            guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
                throw MailboxError.signInRefused("macOS didn't let the test read \(account) from the Keychain.")
            }
            return String(decoding: data, as: UTF8.self)
        }

        private static func query(_ account: String) -> [CFString: Any] {
            [
                kSecClass: kSecClassGenericPassword, kSecAttrService: "subsflow-connection-test",
                kSecAttrAccount: account,
            ]
        }
    }
#endif
