import SubsflowCore
import SwiftUI

extension AppAction {
    static let usageBasedServiceActions: [AppAction] = [
        AppAction(title: "Add Usage-based Service…", group: .add, icon: .plus) { $0.addUsageBasedService() },
        AppAction(
            title: "Add Charge…", group: .add, icon: .plus, isAvailable: { $0.targetService != nil }
        ) { workspace in
            if let service = workspace.targetService { workspace.addCharge(to: service) }
        },
    ]
}

extension Workspace {
    func addUsageBasedService() {
        let category = query.category ?? .work
        present { [self] in
            UsageBasedServiceDialog(
                addingIn: category, save: { self.open(try await self.library.add($0)) }, close: self.dismiss)
        }
    }

    func edit(_ service: UsageBasedService) {
        present { [self] in
            UsageBasedServiceDialog(
                editing: service, save: { try await self.library.edit(service.id, $0, from: service.details) }, close: self.dismiss)
        }
    }

    func addCharge(to service: UsageBasedService) {
        present { [self] in
            ChargeDialog(
                serviceName: service.details.name, latest: library.charges.of(service.id).first, today: library.today,
                save: { try await self.library.addCharge($0, to: service.id) }, close: self.dismiss)
        }
    }
}
