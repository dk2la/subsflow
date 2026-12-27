import Foundation
import SubsflowCore
import Testing

/// Usage-based Services and the Charges added to them.
@Suite struct UsageBasedServiceTests {
    private let clock = FakeClock("2027-01-10")
    private let core: Subsflow

    init() { core = clock.core() }

    private let cloud = UsageBasedServiceDetails(name: "Nimbus Cloud", category: .work)

    @Test func anAddedServiceIsListedWithItsDetails() async throws {
        let added = try await core.add(cloud)

        #expect(added.details == cloud)
        #expect(try await core.usageBasedServices().matching() == [added])
        #expect(try await core.usageBasedServices()[added.id] == added)
        #expect(try await core.subscriptions().matching().isEmpty)
    }

    @Test func everyDetailCanBeEdited() async throws {
        let id = try await core.add(cloud).id
        let edited = UsageBasedServiceDetails(name: "Quill API", category: .aiTools)

        try await core.edit(id, edited)

        #expect(try await core.usageBasedServices().matching().map(\.details) == [edited])
    }

    @Test func aBlankNameIsRefused() async throws {
        let blank = UsageBasedServiceDetails(name: " \n", category: .work)
        #expect(blank.problems == [.name])
        await #expect(throws: UsageBasedServiceError.invalid([.name])) { try await core.add(blank) }

        let id = try await core.add(cloud).id
        await #expect(throws: UsageBasedServiceError.invalid([.name])) { try await core.edit(id, blank) }
        #expect(try await core.usageBasedServices().matching().map(\.details) == [cloud])
    }

    @Test func spacesAroundANameAreRemoved() async throws {
        let id = try await core.add(UsageBasedServiceDetails(name: " Nimbus ", category: .work)).id
        #expect(try await core.usageBasedServices()[id]?.details.name == "Nimbus")
    }

    @Test func aServiceThatIsGoneIsAnError() async throws {
        await #expect(throws: UsageBasedServiceError.notFound) { try await core.edit(UUID(), cloud) }
        await #expect(throws: UsageBasedServiceError.notFound) {
            try await core.addCharge(ChargeDetails(amount: Money(5, "EUR"), day: .on("2027-01-10")), to: UUID())
        }
        #expect(try await core.charges() == ChargeHistory())
    }

    @Test func servicesAreInNameOrderAndFilteredLikeSubscriptions() async throws {
        for (name, category) in [("quill API", SubsflowCore.Category.aiTools), ("Élan SMS", .work), ("Nimbus", .work)] {
            try await core.add(UsageBasedServiceDetails(name: name, category: category))
        }
        let list = try await core.usageBasedServices()
        func names(_ category: SubsflowCore.Category?, _ search: String = "") -> [String] {
            list.matching(category: category, search: search).map(\.details.name)
        }

        #expect(names(nil) == ["Élan SMS", "Nimbus", "quill API"])
        #expect(names(.work) == ["Élan SMS", "Nimbus"])
        #expect(names(nil, " elan") == ["Élan SMS"])
        #expect(names(.aiTools, "nimbus") == [])
        #expect(list.count(in: .work) == 2)
        #expect(list.count(in: nil) == 3)
    }

    // MARK: Charges

    @Test func aChargeAddedByHandIsConfirmed() async throws {
        let id = try await core.add(cloud).id
        try await core.addCharge(ChargeDetails(amount: Money(12.4, "EUR"), day: .on("2026-12-31")), to: id)
        try await core.addCharge(ChargeDetails(amount: Money(3000, "JPY"), day: .on("2027-01-10")), to: id)

        let charges = try await core.charges().of(id)

        #expect(charges.map(\.day) == [.on("2027-01-10"), .on("2026-12-31")])
        #expect(charges.map(\.amount) == [Money(3000, "JPY"), Money(12.4, "EUR")])
        #expect(charges.allSatisfy { $0.status == .confirmed })
    }

    /// A service can take the same amount twice on one day.
    @Test func twoEqualChargesAreBothKept() async throws {
        let id = try await core.add(cloud).id
        let topUp = ChargeDetails(amount: Money(5, "USD"), day: .on("2027-01-09"))
        try await core.addCharge(topUp, to: id)
        try await core.addCharge(topUp, to: id)
        #expect(try await core.charges().of(id).count == 2)
    }

    @Test(arguments: [
        (ChargeDetails(amount: Money(0, "EUR"), day: .on("2027-01-10")), ChargeDetails.Problem.amount),
        (ChargeDetails(amount: Money(-1, "EUR"), day: .on("2027-01-10")), .amount),
        (ChargeDetails(amount: Money(1, "EUR"), day: .on("2027-01-11")), .day),
    ])
    func aChargeThatMakesNoSenseIsRefused(charge: ChargeDetails, problem: ChargeDetails.Problem) async throws {
        let id = try await core.add(cloud).id
        #expect(charge.problems(today: .on("2027-01-10")) == [problem])
        await #expect(throws: ChargeError.invalid([problem])) { try await core.addCharge(charge, to: id) }
        #expect(try await core.charges().of(id).isEmpty)
    }

    /// It has no renewal, so nothing can be expected of it.
    @Test func nothingIsExpectedAsTimePasses() async throws {
        let id = try await core.add(cloud).id
        clock.set("2028-01-10")
        #expect(try await core.charges().of(id).isEmpty)
    }
}
