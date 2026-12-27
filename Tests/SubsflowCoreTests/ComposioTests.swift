import Foundation
import Synchronization
import SubsflowCore
import Testing

/// Connecting Mailboxes through Composio, and switching between the two connections.
@Suite struct ComposioTests {
    private let owner = "owner@example.com"
    private let password = Secret("abcd efgh")
    private let key = Secret("ak_made_up")
    private let secrets = InMemorySecrets()
    private let gmail = FakeGmail([
        "owner@example.com": [message(1), message(2, daysAgo: 20)], "work@example.com": [message(3)],
    ])

    private func core(storage: any Storage = InMemoryStorage()) -> Subsflow {
        makeCore(gmail: gmail, secrets: secrets, storage: storage)
    }

    private func removed() -> [FakeGmail.Removal] { gmail.composio.withLock { $0.removed } }
    private func held(_ key: String = "ak_made_up") -> [String: String]? { gmail.composio.withLock { $0.projects[key] } }

    // MARK: Connecting

    @Test func signingInConnectsAMailboxAndKeepsTheKey() async throws {
        let core = core()
        #expect(try await core.hasComposioKey() == false)
        let opened = Mutex<[URL]>([])

        let change = try await core.connectThroughComposio(" Owner@example.com", key: Secret(" ak_made_up\n")) { url in
            opened.withLock { $0.append(url) }
        }

        #expect(change.mailbox.address == owner)
        #expect(change.leftovers.isEmpty)
        #expect(opened.withLock(\.count) == 1)
        #expect(try await core.mailboxes().map(\.connection) == [.composio(account: "ca_1")])
        #expect(await secrets.secret(.composioKey)?.value == "ak_made_up")
        #expect(try await core.hasComposioKey())
        #expect(try await core.scan(owner, .last(days: 30)).receipts.count == 2)
    }

    @Test func eachMailboxHasItsOwnConnection() async throws {
        let core = core()
        try await core.connect("work@example.com", appPassword: password)
        try await core.connectThroughComposio(owner, key: key) { _ in }
        #expect(try await core.mailboxes().map(\.connection) == [.composio(account: "ca_1"), .appPassword])
        #expect(await secrets.secret(.appPassword("work@example.com")) != nil)
    }

    @Test func aStoredKeyIsUsedForTheNextMailbox() async throws {
        let core = core()
        try await core.connectThroughComposio(owner, key: key) { _ in }
        try await core.connectThroughComposio("work@example.com") { _ in }
        #expect(try await core.mailboxes().count == 2)
    }

    @Test func withoutAKeyNothingIsOpened() async throws {
        await #expect(throws: MailboxError.self) {
            try await core().connectThroughComposio(owner) { _ in Issue.record("Opened a sign-in") }
        }
    }

    @Test func aFailedSignInKeepsNeitherMailboxNorKey() async throws {
        gmail.composio.withLock { $0.signInProblem = CancellationError() }
        let core = core()
        await #expect(throws: CancellationError.self) { try await core.connectThroughComposio(owner, key: key) { _ in } }
        #expect(try await core.mailboxes().isEmpty)
        #expect(await secrets.secret(.composioKey) == nil)
    }

    // MARK: Switching

    @Test(arguments: [true, false])
    func switchingCreatesNoDuplicatesAndKeepsItemsAndHistory(composioFirst: Bool) async throws {
        let core = core()
        func connect(throughComposio: Bool) async throws {
            if throughComposio {
                try await core.connectThroughComposio(owner, key: key) { _ in }
            } else {
                try await core.connect(owner, appPassword: password)
            }
        }
        try await connect(throughComposio: composioFirst)
        try await core.scan(owner, .last(days: 30))
        let finding = try #require(try await core.findings().first)
        let details = SubscriptionDetails(
            name: "Streamly", price: Money(9.99, "EUR"),
            renewal: RenewalSchedule(every: RenewalInterval(1, .month), next: CalendarDay("2027-01-25")!),
            category: .entertainment)
        let tracked = try await core.confirm(finding.id, as: details)
        let charges = try await core.charges().of(tracked.id)

        try await connect(throughComposio: !composioFirst)
        let report = try await core.scan(owner, .last(days: 30))

        #expect(report.alreadyScanned == 2 && report.receipts.isEmpty)
        #expect(try await core.findings().isEmpty)
        #expect(try await core.subscriptions().matching() == [tracked])
        #expect(try await core.charges().of(tracked.id) == charges)
        #expect(charges.count == 2)
        #expect(try await core.mailboxes().map(\.address) == [owner])
        #expect(try await core.mailboxes().map(\.lastScan) == [now])
    }

    @Test func aDismissedFindingStaysDismissedAfterASwitch() async throws {
        let core = core()
        try await core.connect(owner, appPassword: password)
        try await core.scan(owner, .last(days: 30))
        try await core.dismiss(try #require(try await core.findings().first))

        try await core.connectThroughComposio(owner, key: key) { _ in }
        try await core.scan(owner, .last(days: 30))

        #expect(try await core.findings().isEmpty)
    }

    @Test func aReceiptFoundBeforeTheSwitchCanStillBeSentToOpenRouter() async throws {
        let owner = try await OpenRouterOwner()
        try await owner.setUpOpenRouter()
        try await owner.scan()
        let receipt = try #require(try await owner.core.unreadableReceipts().first)

        try await owner.core.connectThroughComposio(self.owner, key: key) { _ in }
        try await owner.core.readWithOpenRouter(receipt.emailID, in: receipt.mailbox)

        #expect(owner.openRouter.receivedIDs == [receipt.emailID])
        #expect(try await owner.core.unreadableReceipts().isEmpty)
    }

    @Test func switchingToComposioForgetsTheAppPassword() async throws {
        let core = core()
        try await core.connect(owner, appPassword: password)
        let change = try await core.connectThroughComposio(owner, key: key) { _ in }
        #expect(await secrets.secret(.appPassword(owner)) == nil)
        #expect(change.leftovers.isEmpty)
    }

    @Test func switchingToAnAppPasswordTakesTheAccessFromComposio() async throws {
        let core = core()
        try await core.connectThroughComposio(owner, key: key) { _ in }
        let change = try await core.connect(owner, appPassword: password)
        #expect(removed() == [.init(account: "ca_1", isRevoked: true)])
        #expect(change.leftovers.isEmpty)
        #expect(await secrets.secret(.composioKey) != nil, "Other Mailboxes may use it, and Settings can remove it")
    }

    @Test func aFailedSwitchLeavesTheConnectionAsItWas() async throws {
        let core = core()
        try await core.connect(owner, appPassword: password)
        gmail.composio.withLock { $0.signInProblem = FakeGmail.composioRefused }
        await #expect(throws: FakeGmail.composioRefused) {
            try await core.connectThroughComposio(owner, key: key) { _ in }
        }
        #expect(try await core.mailboxes().map(\.connection) == [.appPassword])
        try await core.scan(owner, .last(days: 30))

        gmail.composio.withLock { $0.signInProblem = nil }
        try await core.connectThroughComposio(owner, key: key) { _ in }
        await #expect(throws: FakeGmail.refused) { try await core.connect(owner, appPassword: Secret("wrong")) }
        #expect(await secrets.secret(.appPassword(owner)) == nil)
        #expect(removed().isEmpty)
        try await core.scan(owner)
    }

    /// Such as a full disk.
    @Test func aSwitchThatCannotBeSavedLeavesNothingBehind() async throws {
        let inner = InMemoryStorage()
        try await core(storage: inner).connect(owner, appPassword: password)
        await #expect(throws: FullStorage.Full.self) {
            try await core(storage: FullStorage(inner)).connectThroughComposio(owner, key: key) { _ in }
        }
        #expect(await secrets.secret(.composioKey) == nil)
        #expect(held() == [:])
        #expect(await secrets.secret(.appPassword(owner)) != nil)

        try await core(storage: inner).connectThroughComposio(owner, key: key) { _ in }
        await #expect(throws: FullStorage.Full.self) {
            try await core(storage: FullStorage(inner)).connect(owner, appPassword: password)
        }
        #expect(await secrets.secret(.appPassword(owner)) == nil)
        try await core(storage: inner).scan(owner, .last(days: 30))
    }

    @Test func accessThatComposioDoesNotGiveUpIsReported() async throws {
        let core = core()
        try await core.connectThroughComposio(owner, key: key) { _ in }
        gmail.composio.withLock { $0.removalProblem = .unreachable("Offline.") }
        let change = try await core.connect(owner, appPassword: password)
        #expect(change.leftovers == [.composio(owner)])
        #expect(change.leftovers[0].explanation.contains(owner))
        #expect(try await core.mailboxes().map(\.connection) == [.appPassword])
    }

    /// The owner stops waiting just as Google says yes.
    @Test func stoppingTooLateStillFinishesTheSwitch() async throws {
        let core = core()
        try await core.connect(owner, appPassword: password)
        gmail.composio.withLock { $0.whileSigningIn = { withUnsafeCurrentTask { $0?.cancel() } } }
        let (owner, key) = (owner, key)
        let change = try await Task { try await core.connectThroughComposio(owner, key: key) { _ in } }.value
        #expect(change.leftovers.isEmpty)
        #expect(await secrets.secret(.appPassword(owner)) == nil)
    }

    // MARK: Fixing

    @Test func signingInAgainReplacesAnEndedConnection() async throws {
        let core = core()
        try await core.connectThroughComposio(owner, key: key) { _ in }
        try await core.scan(owner, .last(days: 30))
        gmail.composio.withLock { $0.projects["ak_made_up"] = ["ca_1": "ended"] }
        await #expect(throws: FakeGmail.composioRefused) { try await core.scan(owner) }

        try await core.connectThroughComposio(owner) { _ in }

        #expect(try await core.mailboxes().map(\.connection) == [.composio(account: "ca_2")])
        #expect(removed() == [.init(account: "ca_1", isRevoked: false)], "Revoking would end the new one too")
        #expect(try await core.scan(owner).alreadyScanned == 1)
    }

    @Test func aWorkingConnectionIsKeptWhenSigningInAgain() async throws {
        let core = core()
        try await core.connectThroughComposio(owner, key: key) { _ in }
        try await core.connectThroughComposio(owner) { _ in Issue.record("Opened a sign-in") }
        #expect(try await core.mailboxes().map(\.connection) == [.composio(account: "ca_1")])
        #expect(removed().isEmpty)
    }

    /// The other device may know the Mailbox before iCloud Keychain brings the key.
    @Test func aKeyMissingFromThisDeviceIsExplainedAndCanBeEntered() async throws {
        let storage = InMemoryStorage()
        try await core(storage: storage).connectThroughComposio(owner, key: key) { _ in }
        let other = makeCore(gmail: gmail, storage: storage)

        let error = await #expect(throws: MailboxError.self) { try await other.scan(owner, .last(days: 30)) }
        guard case .signInRefused(let text) = error else { return #expect(Bool(false), "\(String(describing: error))") }
        #expect(text.contains("Composio key") && text.contains("iCloud Keychain"))

        try await other.connectThroughComposio(owner, key: key) { _ in Issue.record("Opened a sign-in") }
        try await other.scan(owner, .last(days: 30))
    }

    // MARK: Disconnecting

    @Test func disconnectingTakesTheAccessFromComposio() async throws {
        let core = core()
        try await core.connectThroughComposio(owner, key: key) { _ in }
        #expect(try await core.disconnect(owner).isEmpty)
        #expect(try await core.mailboxes().isEmpty)
        #expect(removed() == [.init(account: "ca_1", isRevoked: true)])
    }

    @Test(arguments: [true, false])
    func aMailboxCanBeDisconnectedEvenIfComposioKeepsTheAccess(isKeyMissing: Bool) async throws {
        let core = core()
        try await core.connectThroughComposio(owner, key: key) { _ in }
        if isKeyMissing {
            await secrets.remove(.composioKey)
        } else {
            gmail.composio.withLock { $0.removalProblem = .unreachable("Offline.") }
        }
        #expect(try await core.disconnect(owner) == [.composio(owner)])
        #expect(try await core.mailboxes().isEmpty)
    }

    // MARK: The key

    @Test func aKeyIsCheckedBeforeItReplacesTheOldOne() async throws {
        let core = core()
        try await core.saveComposioKey(key)
        await #expect(throws: FakeGmail.composioRefused) { try await core.saveComposioKey(Secret("ak_wrong")) }
        #expect(await secrets.secret(.composioKey)?.value == "ak_made_up")
    }

    @Test func aKeyThatWouldBreakAnotherMailboxIsNotSaved() async throws {
        gmail.composio.withLock { $0.projects["ak_other"] = [:] }
        let (core, other) = (core(), Secret("ak_other"))
        try await core.connectThroughComposio(owner, key: key) { _ in }

        await #expect(throws: ComposioKeyError.otherProject(owner)) { try await core.saveComposioKey(other) }
        await #expect(throws: ComposioKeyError.otherProject(owner)) {
            try await core.connectThroughComposio("work@example.com", key: other) { _ in Issue.record("Opened a sign-in") }
        }
        #expect(await secrets.secret(.composioKey)?.value == "ak_made_up")
    }

    @Test func aKeyOfAnotherProjectReplacesOneThatNoLongerWorks() async throws {
        gmail.composio.withLock { $0.projects["ak_other"] = [:] }
        let (core, other) = (core(), Secret("ak_other"))
        try await core.connectThroughComposio(owner, key: key) { _ in }
        gmail.composio.withLock { $0.projects["ak_made_up"] = nil }

        try await core.saveComposioKey(other)
        let change = try await core.connectThroughComposio(owner) { _ in }

        #expect(change.leftovers == [.composio(owner)], "Nobody can tell what the old project still holds")
        try await core.scan(owner, .last(days: 30))
    }

    @Test func movingTheOnlyMailboxToAnotherProjectEmptiesTheOldOne() async throws {
        gmail.composio.withLock { $0.projects["ak_other"] = [:] }
        let core = core()
        try await core.connectThroughComposio(owner, key: key) { _ in }
        let change = try await core.connectThroughComposio(owner, key: Secret("ak_other")) { _ in }
        #expect(change.leftovers.isEmpty)
        #expect(held() == [:])
        #expect(await secrets.secret(.composioKey)?.value == "ak_other")
    }

    @Test func aKeyInUseCannotBeRemoved() async throws {
        let core = core()
        try await core.connectThroughComposio(owner, key: key) { _ in }
        await #expect(throws: ComposioKeyError.inUse([owner])) { try await core.removeComposioKey() }
        try await core.disconnect(owner)
        try await core.removeComposioKey()
        #expect(await secrets.secret(.composioKey) == nil)
    }

    // MARK: One address

    /// Google ignores dots and case in Gmail addresses, so these all open one Mailbox.
    @Test func anotherSpellingKeepsTheStoredAddress() async throws {
        let gmail = FakeGmail(["made.up@gmail.com": [message(1)]])
        let core = makeCore(gmail: gmail, secrets: secrets)
        try await core.connect("made.up@gmail.com", appPassword: password)
        try await core.scan("made.up@gmail.com", .last(days: 30))

        try await core.connectThroughComposio("MadeUp@googlemail.com", key: key) { _ in }
        #expect(try await core.mailboxes().map(\.address) == ["made.up@gmail.com"])

        try await core.disconnect("made.up@gmail.com")
        try await core.connect("madeup@gmail.com", appPassword: password)
        #expect(try await core.mailboxes().map(\.address) == ["made.up@gmail.com"], "Its Receipts have this address")
        #expect(try await core.scan("made.up@gmail.com").alreadyScanned == 1)
    }

    /// Two devices that hadn't synced can each connect their own spelling.
    @Test func twoSpellingsFromTwoDevicesAreOneMailbox() async throws {
        let gmail = FakeGmail(["made.up@gmail.com": [], "madeup@gmail.com": []])
        let storage = InMemoryStorage()
        for address in ["made.up@gmail.com", "madeup@gmail.com"] {
            await storage.connectMailbox(address, through: .appPassword)
            await secrets.save(password, for: .appPassword(address))
        }
        let core = makeCore(gmail: gmail, secrets: secrets, storage: storage)
        #expect(try await core.mailboxes().map(\.address) == ["made.up@gmail.com"])
        try await core.disconnect("made.up@gmail.com")
        #expect(try await core.mailboxes().isEmpty)
        #expect(await secrets.secret(.appPassword("madeup@gmail.com")) == nil)
    }
}

/// Holds what another storage holds, but can't connect Mailboxes.
private struct FullStorage: Storage {
    struct Full: Error {}
    let inner: InMemoryStorage
    init(_ inner: InMemoryStorage) { self.inner = inner }

    func mailboxes() async -> [ConnectedMailbox] { await inner.mailboxes() }
    func connectMailbox(_ address: String, through connection: MailboxConnection) throws { throw Full() }
    func disconnectMailbox(_ address: String) throws { throw Full() }
    func saveLastScan(of address: String, _ time: Date) throws { throw Full() }
    func scannedEmails() async -> [ScannedEmail] { await inner.scannedEmails() }
    func save(_ email: ScannedEmail) throws { throw Full() }
    func subscriptions() async -> [Subscription] { await inner.subscriptions() }
    func save(_ subscription: Subscription) throws { throw Full() }
    func updateSubscription(
        _ id: Subscription.ID, _ change: @Sendable (inout Subscription) throws -> [Charge]
    ) throws -> Bool { throw Full() }
    func updateSubscription(
        _ id: Subscription.ID, deletingExpected charges: Set<Charge.ID>,
        _ change: @Sendable (inout Subscription) throws -> [Charge]
    ) throws -> Bool { throw Full() }
    func deleteSubscription(_ id: Subscription.ID) throws -> Bool { throw Full() }
    func deleteCharges(_ ids: Set<Charge.ID>) throws { throw Full() }
    func deleteUsageBasedService(_ id: UsageBasedService.ID) throws -> Bool { throw Full() }
    func charges() async -> [Charge] { await inner.charges() }
    func save(_ charge: Charge) throws { throw Full() }
    func updateCharge(_ id: Charge.ID, _ change: @Sendable (inout Charge) -> Void) throws -> Bool { throw Full() }
    func usageBasedServices() async -> [UsageBasedService] { await inner.usageBasedServices() }
    func save(_ service: UsageBasedService) throws { throw Full() }
    func updateUsageBasedService(
        _ id: UsageBasedService.ID, _ change: @Sendable (inout UsageBasedService) -> Void
    ) throws -> Bool { throw Full() }
    func seenNotices() async -> Set<Notice.ID> { await inner.seenNotices() }
    func setSeen(_ isSeen: Bool, _ id: Notice.ID) throws { throw Full() }
    func dismissedReceipts() async -> [DismissedReceipt] { await inner.dismissedReceipts() }
    func dismiss(_ receipts: [DismissedReceipt]) throws { throw Full() }
    func restore(_ receipts: [DismissedReceipt]) throws { throw Full() }
}
