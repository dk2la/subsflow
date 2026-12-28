import Foundation
import Synchronization
import SubsflowCore
import Testing

/// Connecting Mailboxes and Scanning them.
@Suite struct MailboxTests {
    private let password = Secret("abcd efgh")

    // MARK: Connecting

    @Test func severalMailboxesHaveTheirOwnAppPasswords() async throws {
        let gmail = FakeGmail()
        gmail.set("home@example.com", password: "home password", [])
        gmail.set("work@example.com", password: "work password", [])
        let secrets = InMemorySecrets()
        let core = makeCore(gmail: gmail, secrets: secrets)

        try await core.connect("work@example.com", appPassword: Secret("work password"))
        try await core.connect(" Home@Example.com ", appPassword: Secret("home password"))

        #expect(try await core.mailboxes().map(\.address) == ["home@example.com", "work@example.com"])
        #expect(try await core.mailboxes().map(\.connection) == [.appPassword, .appPassword])
        #expect(await secrets.secret(.appPassword("home@example.com"))?.value == "home password")
        #expect(await secrets.secret(.appPassword("work@example.com"))?.value == "work password")
    }

    @Test func aRefusedMailboxIsNotConnectedAndItsPasswordIsNotKept() async throws {
        let secrets = InMemorySecrets()
        let core = makeCore(gmail: FakeGmail(), secrets: secrets)

        await #expect(throws: FakeGmail.refused) {
            try await core.connect("owner@example.com", appPassword: Secret("wrong"))
        }

        #expect(try await core.mailboxes().isEmpty)
        #expect(await secrets.secret(.appPassword("owner@example.com")) == nil)
    }

    @Test(arguments: ["", "owner", "@example.com", "owner@", "an owner@example.com"])
    func somethingThatIsNotAnAddressIsRefused(address: String) async throws {
        let core = makeCore(gmail: FakeGmail([address: []]))
        await #expect(throws: MailboxError.self) { try await core.connect(address, appPassword: password) }
        #expect(try await core.mailboxes().isEmpty)
    }

    /// Such as in an unsigned build, which has no access to iCloud Keychain.
    @Test func aPasswordThatCannotBeKeptIsAnErrorAndConnectsNothing() async throws {
        let core = Subsflow(
            reader: FakeReader(), storage: InMemoryStorage(), connector: FakeGmail(), secrets: LockedSecrets())
        await #expect(throws: LockedSecrets.Locked.self) {
            try await core.connect("owner@example.com", appPassword: password)
        }
        #expect(try await core.mailboxes().isEmpty)
    }

    @Test func aNewAppPasswordReplacesTheOldOneAndKeepsTheLastScan() async throws {
        let gmail = FakeGmail()
        let core = makeCore(gmail: gmail)
        try await core.connect("owner@example.com", appPassword: password)
        try await core.scan("owner@example.com", .last(days: 30))
        gmail.set("owner@example.com", password: "new", [])

        try await core.connect("owner@example.com", appPassword: Secret("new"))

        #expect(try await core.mailboxes().map(\.lastScan) == [now])
        try await core.scan("owner@example.com")
    }

    /// Google ignores dots and case in Gmail addresses, so these all open one Mailbox.
    @Test func oneGmailAddressWrittenDifferentlyIsOneMailbox() async throws {
        let core = makeCore(gmail: FakeGmail(["made.up@gmail.com": []]))
        try await core.connect("made.up@gmail.com", appPassword: password)
        try await core.connect("MadeUp@googlemail.com", appPassword: password)
        #expect(try await core.mailboxes().map(\.address) == ["made.up@gmail.com"])
    }

    @Test func disconnectingForgetsThePasswordAndKeepsWhatWasFound() async throws {
        let secrets = InMemorySecrets()
        let core = makeCore(gmail: FakeGmail(["owner@example.com": [message(1)]]), secrets: secrets)
        try await core.connect("owner@example.com", appPassword: password)
        try await core.scan("owner@example.com", .last(days: 30))

        try await core.disconnect("owner@example.com")

        #expect(try await core.mailboxes().isEmpty)
        #expect(await secrets.secret(.appPassword("owner@example.com")) == nil)
        #expect(try await core.findings().count == 1)
    }

    // MARK: Scanning

    @Test func theFirstScanCoversTheChosenRange() async throws {
        let core = makeCore(
            gmail: FakeGmail(["owner@example.com": [message(1, daysAgo: 20), message(2, daysAgo: 40)]]))
        try await core.connect("owner@example.com", appPassword: password)
        #expect(try await core.mailboxes().first?.lastScan == nil)
        await #expect(throws: ScanError.needsRange) { try await core.scan("owner@example.com") }

        try await core.scan("owner@example.com", .last(days: 30))

        #expect(try await core.findings().flatMap(\.receipts).map(\.emailID) == [GmailMessageID(1)])
        #expect(try await core.mailboxes().first?.lastScan == now)
    }

    @Test func aLaterScanPicksUpEverythingSinceTheLastOne() async throws {
        let clock = Mutex(now)
        let gmail = FakeGmail(["owner@example.com": [message(1, daysAgo: 2), message(2, daysAgo: 40)]])
        let core = makeCore(gmail: gmail, now: { clock.withLock { $0 } })
        try await core.connect("owner@example.com", appPassword: password)
        try await core.scan("owner@example.com", .last(days: 30))

        clock.withLock { $0 = daysAgo(-100) }
        gmail.set(
            "owner@example.com",
            [message(1, daysAgo: 2), message(2, daysAgo: 40), message(3, daysAgo: -1), message(4, daysAgo: -99)])
        try await core.scan("owner@example.com")

        #expect(try await core.findings().flatMap(\.receipts).map(\.emailID.value) == [4, 3, 1])
        #expect(try await core.mailboxes().first?.lastScan == daysAgo(-100))
    }

    /// Otherwise the next Scan would skip the time in between.
    @Test func aScanOfAnEarlierTimeDoesNotCountAsTheLastOne() async throws {
        let clock = Mutex(now)
        let core = makeCore(gmail: FakeGmail(), now: { clock.withLock { $0 } })
        try await core.connect("owner@example.com", appPassword: password)
        try await core.scan("owner@example.com", .last(days: 30))
        clock.withLock { $0 = daysAgo(-50) }

        try await core.scan("owner@example.com", .between(DateInterval(start: daysAgo(90), end: daysAgo(60))))
        #expect(try await core.mailboxes().first?.lastScan == now)
        try await core.scan("owner@example.com", .last(days: 7))
        #expect(try await core.mailboxes().first?.lastScan == now)
        try await core.scan("owner@example.com", .last(days: 50))
        #expect(try await core.mailboxes().first?.lastScan == daysAgo(-50))
    }

    @Test func aBrokenMailboxDoesNotAffectAnother() async throws {
        let gmail = FakeGmail(["home@example.com": [message(1)], "work@example.com": [message(2)]])
        let core = makeCore(gmail: gmail)
        try await core.connect("home@example.com", appPassword: password)
        try await core.connect("work@example.com", appPassword: password)
        gmail.breakConnection(to: "home@example.com")

        await #expect(throws: FakeGmail.refused) { try await core.scan("home@example.com", .last(days: 30)) }
        try await core.scan("work@example.com", .last(days: 30))

        #expect(try await core.findings().map(\.mailbox) == ["work@example.com"])
        #expect(try await core.mailboxes().map(\.lastScan) == [nil, now])
    }

    /// The other device may know the Mailbox before iCloud Keychain brings its password.
    @Test func aPasswordMissingFromThisDeviceIsExplained() async throws {
        let (gmail, storage) = (FakeGmail(), InMemoryStorage())
        try await makeCore(gmail: gmail, storage: storage).connect("owner@example.com", appPassword: password)
        let other = makeCore(gmail: gmail, storage: storage)

        let error = await #expect(throws: MailboxError.self) {
            try await other.scan("owner@example.com", .last(days: 30))
        }
        #expect(error?.localizedDescription.contains("owner@example.com") == true)
    }

    @Test func aMailboxThatIsNotConnectedCannotBeScanned() async throws {
        await #expect(throws: ScanError.notConnected) {
            try await makeCore(gmail: FakeGmail()).scan("owner@example.com", .last(days: 30))
        }
    }

    @Test func theAppCanTellThatReceiptsCannotBeReadYet() async throws {
        let notReady = ReceiptReaderError.notReady("Turn on Apple Intelligence.")
        let core = makeCore(FakeReader(notReady: notReady), gmail: FakeGmail())
        try await core.connect("owner@example.com", appPassword: password)

        await #expect(throws: notReady) { try await core.checkReader() }
        await #expect(throws: notReady) { try await core.scan("owner@example.com", .last(days: 30)) }
        #expect(try await core.mailboxes().first?.lastScan == nil)
    }
}

private struct LockedSecrets: SecretStorage {
    struct Locked: Error {}
    func secret(_ key: SecretKey) throws -> Secret? { nil }
    func save(_ secret: Secret, for key: SecretKey) throws { throw Locked() }
    func remove(_ key: SecretKey) throws {}
}
