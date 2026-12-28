import SubsflowCore
import Testing

/// When the app says that it isn't syncing, and why.
@Suite struct SyncHealthTests {
    private var health = SyncHealth()

    @Test func nothingIsWrongUntilSomethingIsKnown() {
        #expect(health.status == .on)
    }

    @Test(arguments: [
        (SyncHealth.Account.available, SyncStatus.on), (.signedOut, .off(.signedOut)), (.restricted, .off(.restricted)),
        (.unavailable, .off(.unavailable)),
    ])
    func theAccountDecidesWhetherItSyncs(account: SyncHealth.Account, status: SyncStatus) {
        var health = health
        health.account = account
        #expect(health.status == status)
    }

    @Test func offlineItSaysSoUntilBackOnline() {
        var health = health
        health.account = .available
        health.isOnline = false
        #expect(health.status == .off(.offline))
        health.isOnline = true
        #expect(health.status == .on)
    }

    @Test func aFailureLastsUntilTheSameStepSucceeds() {
        var health = health
        health.finished(.sending, problem: "Made-up problem.")
        health.finished(.receiving, problem: nil)
        #expect(health.status == .off(.failing("Made-up problem.")))
        health.finished(.sending, problem: nil)
        #expect(health.status == .on)
    }

    /// The owner can act on it, while a failure only follows from it.
    @Test func beingSignedOutIsNamedBeforeWhatItCauses() {
        var health = health
        health.finished(.settingUp, problem: "Made-up problem.")
        health.isOnline = false
        health.account = .signedOut
        #expect(health.status == .off(.signedOut))
    }
}
