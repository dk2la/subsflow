import Foundation
import SubsflowCore
import SubsflowStorage
import SwiftData
import Testing

/// Reminder choices after the app was closed and opened again, or updated.
@Suite final class ReminderStorageTests {
    private let folder = URL.temporaryDirectory.appending(path: "subsflow-tests-\(UUID().uuidString)")
    private var url: URL { folder.appending(path: "Subsflow.store") }

    deinit { try? FileManager.default.removeItem(at: folder) }

    private let rent = SubscriptionDetails(
        name: "Rent", price: Money(850, "EUR"),
        renewal: RenewalSchedule(every: RenewalInterval(1, .year), next: CalendarDay("2027-03-01")!), category: .home)

    @Test(arguments: [
        ReminderChoices(), .init(isOff: true), .init(trialDays: 3), .init(renewalDays: 14),
        .init(isOff: true, trialDays: 1, renewalDays: 30),
    ])
    func choicesAreStillThere(choices: ReminderChoices) async throws {
        let saved = SubsflowCore.Subscription(details: rent, reminders: choices)
        try await SwiftDataStorage(url: url).save(saved)
        #expect(try await SwiftDataStorage(url: url).subscriptions() == [saved])
    }

    @Test func aStoreFromBeforeRemindersOpensWithTheStandardOnes() async throws {
        let id = UUID()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            let container = try ModelContainer(
                for: BeforeReminders.StoredSubscription.self,
                configurations: ModelConfiguration(url: url, cloudKitDatabase: .none))
            let context = ModelContext(container)
            context.insert(BeforeReminders.StoredSubscription(id: id))
            try context.save()
        }

        let subscriptions = try await SwiftDataStorage(url: url).subscriptions()

        #expect(subscriptions == [SubsflowCore.Subscription(id: id, details: rent)])
    }
}

/// The stored model as it was before reminders were added.
private enum BeforeReminders {
    @Model
    final class StoredSubscription {
        var id = UUID()
        var saved = Date.distantPast
        var name = "Rent"
        var amount = "850"
        var currency = "EUR"
        var intervalCount = 1
        var intervalUnit = "year"
        var nextRenewal = "2027-03-01"
        var renewalDayOfMonth = 1
        var category = "home"
        var state = "active"

        init(id: UUID) { self.id = id }
    }
}
