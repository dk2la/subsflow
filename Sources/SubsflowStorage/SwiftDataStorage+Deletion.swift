import Foundation
import SubsflowCore
import SwiftData

extension SwiftDataStorage {
    public func deleteSubscription(_ id: Subscription.ID) throws -> Bool {
        let records = try modelContext.fetch(FetchDescriptor<StoredSubscription>(predicate: #Predicate { $0.id == id }))
        guard records.contains(where: { !$0.isRemoved }) else { return false }
        let charges = try modelContext.fetch(FetchDescriptor<StoredCharge>(predicate: #Predicate { $0.itemID == id }))
        try write {
            for record in records { (record.isRemoved, record.saved) = (true, Date()) }
            for charge in charges { (charge.isRemoved, charge.saved) = (true, Date()) }
        }
        return true
    }
}
