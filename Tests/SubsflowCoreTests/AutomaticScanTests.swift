import Foundation
import Synchronization
import SubsflowCore
import Testing

/// Scans the owner didn't ask for: which Mailboxes are due, and what happens when one can't finish.
@Suite struct AutomaticScanTests {
    /// A clock that a test moves on.
    private final class Clock: Sendable {
        private let time = Mutex(now)
        var date: Date { time.withLock { $0 } }
        func pass(minutes: Double) { time.withLock { $0 += minutes * 60 } }
        func pass(days: Double) { pass(minutes: days * 1440) }
    }

    private let clock = Clock()
    private let gmail = FakeGmail()
    private let owner = "owner@example.com"

    private func core(
        _ reader: FakeReader = FakeReader(.items([.streamly()])), storage: InMemoryStorage = InMemoryStorage(),
        secrets: any SecretStorage = InMemorySecrets(), openRouter: any OpenRouterService = NoOpenRouter()
    ) -> Subsflow {
        Subsflow(
            reader: reader, storage: storage, connector: gmail, secrets: secrets, openRouter: openRouter,
            now: { clock.date }, timeZone: { .gmt })
    }

    /// Connects Mailboxes and has the owner Scan them once.
    private func scanOnce(_ core: Subsflow, _ addresses: String...) async throws {
        for address in addresses {
            try await core.connect(address, appPassword: Secret("abcd efgh"))
            try await core.scan(address, .last(days: 30))
        }
    }

    // MARK: Which Mailboxes are due

    @Test func aMailboxIsDueOnceAnHourHasPassedSinceItsLastScan() async throws {
        let core = core()
        try await scanOnce(core, owner)
        #expect(try await core.mailboxesDueForScan().isEmpty)

        clock.pass(minutes: 59)
        #expect(try await core.mailboxesDueForScan().isEmpty)
        clock.pass(minutes: 1)
        #expect(try await core.mailboxesDueForScan().map(\.address) == [owner])
    }
    @Test func theOwnerChoosesTheFirstTimeRange() async throws {
        let core = core()
        try await core.connect(owner, appPassword: Secret("abcd efgh"))
        clock.pass(days: 3)

        #expect(try await core.mailboxesDueForScan().isEmpty)
        #expect(try await core.nextBackgroundScan() == nil)
    }

    @Test func theMailboxThatWaitedLongestComesFirst() async throws {
        gmail.set("work@example.com", [])
        let core = core()
        try await scanOnce(core, "work@example.com")
        clock.pass(minutes: 5)
        try await scanOnce(core, owner)
        clock.pass(days: 1)

        #expect(try await core.mailboxesDueForScan().map(\.address) == ["work@example.com", owner])
    }

    @Test func aLastScanInTheFutureDoesNotStopLaterScans() async throws {
        let storage = InMemoryStorage()
        let core = core(storage: storage)
        try await scanOnce(core, owner)
        await storage.saveLastScan(of: owner, clock.date + 86_400 * 365)

        #expect(try await core.mailboxesDueForScan().map(\.address) == [owner])
        try await core.scan(owner)
        #expect(try await core.mailboxes().first?.lastScan == clock.date)
    }

    @Test func aBackgroundScanIsWantedADayAfterTheLastOne() async throws {
        gmail.set("work@example.com", [])
        let core = core()
        try await scanOnce(core, "work@example.com")
        let first = clock.date
        clock.pass(minutes: 300)
        try await scanOnce(core, owner)

        #expect(try await core.nextBackgroundScan() == first + 86_400)
    }

    // MARK: Failures

    @Test func aFailedScanIsTriedAgainLaterButNotAtOnce() async throws {
        let core = core()
        try await scanOnce(core, owner)
        let lastScan = clock.date
        clock.pass(days: 2)
        gmail.breakConnection(to: owner, .unreachable("Offline."))

        await #expect(throws: MailboxError.unreachable("Offline.")) { try await core.scan(owner) }

        #expect(try await core.mailboxes().map(\.lastScan) == [lastScan], "It doesn't count as successful")
        #expect(try await core.mailboxesDueForScan().isEmpty)
        #expect(try await core.nextBackgroundScan() == clock.date + 15 * 60)
        clock.pass(minutes: 15)
        #expect(try await core.mailboxesDueForScan().map(\.address) == [owner])
    }

    @Test func aScanTheOwnerStoppedDoesNotStartAgainAtOnce() async throws {
        let core = core()
        try await scanOnce(core, owner)
        clock.pass(days: 1)
        core.postponeAutomaticScan(of: owner)
        #expect(try await core.mailboxesDueForScan().isEmpty)
    }

    /// Such as by iOS, which gives a Scan little time in the background.
    @Test func anInterruptedScanKeepsWhatItReadAndCarriesOnAtOnce() async throws {
        let reader = FakeReader(.items([.streamly()]))
        let core = core(reader)
        try await scanOnce(core, owner)
        let lastScan = clock.date
        clock.pass(days: 3)
        gmail.set(owner, [message(1, daysAgo: -2), message(2, daysAgo: -1)])

        reader.beforeAnswering { withUnsafeCurrentTask { $0?.cancel() } }
        let scan = Task { _ = try await core.scan(owner) }
        await #expect(throws: CancellationError.self) { try await scan.value }

        #expect(try await core.mailboxes().map(\.lastScan) == [lastScan])
        #expect(try await core.findings().map(\.receipts.count) == [1])
        #expect(try await core.mailboxesDueForScan().map(\.address) == [owner])

        reader.beforeAnswering {}
        try await core.scan(owner)
        #expect(try await core.findings().map(\.receipts.count) == [2])
        #expect(reader.seenIDs == [GmailMessageID(1), GmailMessageID(2)], "Each email is read once")
        #expect(try await core.mailboxes().map(\.lastScan) == [clock.date])
    }

    @Test func aMailboxIsNotScannedTwiceAtOnce() async throws {
        let reader = FakeReader(.items([.streamly()]))
        let core = core(reader)
        try await scanOnce(core, owner)
        clock.pass(days: 1)
        gmail.set(owner, [message(1, daysAgo: -0.5)])
        reader.beforeAnswering {
            let due = try await core.mailboxesDueForScan()
            #expect(due.isEmpty)
            await #expect(throws: ScanError.alreadyRunning) { try await core.scan(owner, .last(days: 7)) }
        }

        try await core.scan(owner)

        #expect(reader.seenIDs.count == 1)
        reader.beforeAnswering {}
        try await core.scan(owner)
    }

    // MARK: Time range

    @Test func aScanCoversEverythingSinceTheLastSuccessfulOne() async throws {
        let core = core()
        try await scanOnce(core, owner)
        clock.pass(days: 400)
        gmail.set(
            owner,
            [
                message(1, daysAgo: 2), message(2, daysAgo: 0.9), message(3, daysAgo: -1), message(4, daysAgo: -399),
            ])
        gmail.breakConnection(to: owner, .unreachable("Offline."))
        _ = try? await core.scan(owner)
        gmail.set(
            owner,
            [
                message(1, daysAgo: 2), message(2, daysAgo: 0.9), message(3, daysAgo: -1), message(4, daysAgo: -399),
            ])

        try await core.scan(owner)

        let read = try await core.findings().flatMap(\.receipts).map(\.emailID.value)
        #expect(Set(read) == [2, 3, 4], "Also what arrived a day before the last Scan, in case it was listed late")
    }
    /// iOS decides when a Scan runs: every day, or once after months.
    @Test(arguments: [1, 10, 95])
    func theResultIsTheSameWheneverTheScansRan(daysBetweenScans: Int) async throws {
        // One on 26 December 2026, and one 30, 60 and 90 days later.
        let receipts = [0.0, 30, 60, 90].map { message(UInt64($0) + 1, "Receipt \($0)", daysAgo: 0.01 - $0) }
        let reader = FakeReader(
            .items([.streamly()]), bySubject: ["Receipt 60.0": .items([.streamly(price: 12)]), "Receipt 90.0": .items([.streamly(price: 12)])])
        let core = core(reader)
        gmail.set(owner, [receipts[0]])
        try await scanOnce(core, owner)
        let finding = try #require(try await core.findings().first)
        let details = SubscriptionDetails(
            name: "Streamly", price: Money(9.99, "EUR"),
            renewal: RenewalSchedule(every: RenewalInterval(1, .month), next: .on("2027-01-26")), category: .entertainment)
        let id = try await core.confirm(finding.id, as: details).id

        gmail.set(owner, receipts)
        for _ in 0..<(95 / daysBetweenScans) {
            clock.pass(days: Double(daysBetweenScans))
            for mailbox in try await core.mailboxesDueForScan() { try await core.scan(mailbox.id, isAutomatic: true) }
        }
        clock.pass(days: Double(95 % daysBetweenScans))
        for mailbox in try await core.mailboxesDueForScan() { try await core.scan(mailbox.id, isAutomatic: true) }

        let charges = try await core.charges().of(id)
        #expect(charges.map(\.status) == Array(repeating: .confirmed, count: 4))
        #expect(charges.map(\.day.description) == ["2027-03-26", "2027-02-24", "2027-01-25", "2026-12-26"])
        #expect(try await core.subscriptions()[id]?.details.price == Money(12, "EUR"))
        #expect(try await core.subscriptions()[id]?.details.renewal.next.description == "2027-04-26")
        #expect(try await core.findings().isEmpty)
        #expect(reader.seenIDs.count == 4)
    }

    // MARK: Reading in the background

    private let failing = ReadingResult.readerFailed(reason: "The model failed.")

    @Test func aReaderThatFailsDuringAnAutomaticScanIsTriedAgainLater() async throws {
        let storage = InMemoryStorage()
        let background = core(
            FakeReader(.items([.streamly()]), bySubject: ["Your receipt from Quill": failing]), storage: storage)
        try await scanOnce(background, owner)
        let lastScan = clock.date
        clock.pass(days: 1)
        gmail.set(owner, [message(1, "Your receipt from Quill", daysAgo: -0.9), message(2, daysAgo: -0.5)])

        await #expect(throws: ReceiptReaderError.self) { try await background.scan(owner, isAutomatic: true) }

        #expect(try await background.unreadableReceipts().isEmpty)
        #expect(try await background.findings().flatMap(\.receipts).map(\.emailID.value) == [2], "Others are still read")
        #expect(try await background.mailboxes().map(\.lastScan) == [lastScan])

        clock.pass(minutes: 15)
        #expect(try await background.mailboxesDueForScan().map(\.address) == [owner])
    }

    @Test func aReaderThatFailsDuringTheOwnersOwnScanLeavesTheReceiptForReview() async throws {
        gmail.set(owner, [message(1)])
        let core = core(FakeReader(failing))
        try await scanOnce(core, owner)
        #expect(try await core.unreadableReceipts().map(\.reason) == ["The model failed."])
    }

    @Test func aFailureOfTheReaderSendsNothingToOpenRouterDuringAnAutomaticScan() async throws {
        let person = try await OpenRouterOwner([], onDevice: FakeReader(failing))
        try await person.setUpOpenRouter()
        try await person.core.sendUnreadableToOpenRouter(automatically: true)
        try await person.scan()
        person.gmail.set(owner, [message(1, daysAgo: 0.5)])

        await #expect(throws: ReceiptReaderError.self) { try await person.core.scan(owner, isAutomatic: true) }
        #expect(person.openRouter.receivedIDs.isEmpty)
    }

    @Test func aLockedKeychainIsTriedAgainLater() async throws {
        let secrets = LockableSecrets()
        let core = core(secrets: secrets)
        try await scanOnce(core, owner)
        clock.pass(days: 1)
        gmail.set(owner, [message(1, daysAgo: -0.5)])
        secrets.isLocked = true

        await #expect(throws: SecretsLocked()) { try await core.scan(owner, isAutomatic: true) }

        secrets.isLocked = false
        clock.pass(minutes: 15)
        #expect(try await core.mailboxesDueForScan().map(\.address) == [owner])
        try await core.scan(owner, isAutomatic: true)
        #expect(try await core.findings().count == 1)
    }

    /// The Receipt would otherwise wait for the owner, although OpenRouter could read it a moment later.
    @Test func aKeychainThatLocksDuringAScanLeavesNoReceiptUnread() async throws {
        let secrets = LockableSecrets()
        let onDevice = FakeReader(thaiIsUnsupported)
        let core = core(onDevice, secrets: secrets, openRouter: FakeOpenRouter())
        try await scanOnce(core, owner)
        try await core.saveOpenRouterKey(FakeOpenRouter.key)
        await core.chooseOpenRouterModel("example/small")
        try await core.sendUnreadableToOpenRouter(automatically: true)
        gmail.set(owner, [thaiReceipt])
        onDevice.beforeAnswering { secrets.isLocked = true }

        await #expect(throws: SecretsLocked()) { try await core.scan(owner, .last(days: 7), isAutomatic: true) }

        #expect(try await core.unreadableReceipts().isEmpty)
    }
}

/// A Keychain that can't be read while the device is locked.
private final class LockableSecrets: SecretStorage {
    private let inner = InMemorySecrets()
    private let locked = Mutex(false)

    var isLocked: Bool {
        get { locked.withLock { $0 } }
        set { locked.withLock { $0 = newValue } }
    }

    func secret(_ key: SecretKey) async throws -> Secret? {
        if isLocked { throw SecretsLocked() }
        return await inner.secret(key)
    }

    func save(_ secret: Secret, for key: SecretKey) async throws { await inner.save(secret, for: key) }
    func remove(_ key: SecretKey) async throws { await inner.remove(key) }
}
