import SwiftUI

/// Something the owner can do, from the command menu, with a hotkey or from the menu bar.
///
/// Every action is listed once, in `AppAction.all`. See "Actions and hotkeys" in `App/DESIGN.md` for how to add one.
struct AppAction: Identifiable {
    /// Where it is listed in the command menu, the hotkey list and the menu bar.
    enum Group: CaseIterable {
        case add, subscription, receipts, goTo, view, export, edit, settings, help

        var title: String {
            switch self {
            case .add: "Add"
            case .subscription: "Subscription"
            case .receipts: "Receipts"
            case .goTo: "Go to"
            case .view: "View"
            case .export: "Export"
            case .edit: "Edit"
            case .settings: "Settings"
            case .help: "Help"
            }
        }
    }

    /// Unique among all actions. Ends in `…` if it asks something first.
    let title: String
    let group: Group
    var icon: IconName?
    var hotkeys: [Hotkey] = []
    /// False for one that makes no sense there, such as moving down one row.
    var isInMenus = true
    /// Whether holding the key down performs it again and again.
    var repeats = false
    var isAvailable: (Workspace) -> Bool = { _ in true }
    let perform: (Workspace) -> Void
    /// Called when its hotkey is released, with how long it was held.
    var release: ((Workspace, TimeInterval) -> Void)?

    var id: String { title }
}

extension AppAction {
    /// Every action. A feature lists its own in one array and adds that array here.
    static let all: [AppAction] = {
        let actions =
            subscriptionActions + mergeActions + noticeActions + usageBasedServiceActions + mailboxActions + receiptActions
            + goToActions + viewActions + settingsActions + generalActions
        assert(Set(actions.map(\.id)).count == actions.count, "Two actions have the same title.")
        let hotkeys = actions.flatMap(\.hotkeys)
        assert(Set(hotkeys).count == hotkeys.count, "Two actions have the same hotkey.")
        return actions
    }()

    static func all(in group: Group) -> [AppAction] { all.filter { $0.group == group } }
}
