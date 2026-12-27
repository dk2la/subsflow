import SubsflowCore
import SwiftUI

extension AppAction {
    static let generalActions: [AppAction] = [
        undo,
        AppAction(title: "Export all items as CSV…", group: .export, icon: .externalLink) { $0.export = .items },
        AppAction(title: "Export Charge history as CSV…", group: .export, icon: .externalLink) { $0.export = .charges },
        AppAction(
            title: "Command menu", group: .help, icon: .search, hotkeys: [.key("k", .command)], isInMenus: false
        ) { $0.openCommandMenu() },
        AppAction(title: "Show all hotkeys", group: .help, icon: .keyboard, hotkeys: [.key("?")]) { workspace in
            workspace.present { HotkeyList { workspace.dismiss() } }
        },
    ]

    static let undo = AppAction(
        title: "Undo", group: .edit, icon: .undo, hotkeys: [.key("z", .command)],
        isAvailable: { $0.library.undoable != nil }
    ) { workspace in
        workspace.attempt { try await workspace.library.undo() }
    }
}

extension Workspace {
    /// Every action that is available now.
    func openCommandMenu() {
        let sections = AppAction.Group.allCases.map { group in
            CommandSection(
                title: group == .subscription ? targetName ?? group.title : group.title,
                items: AppAction.all(in: group).filter { $0.isInMenus && $0.isAvailable(self) }.map { action in
                    CommandItem(
                        title: action.id == AppAction.undo.id ? undoTitle : action.title, icon: action.icon,
                        hotkey: action.hotkeys.first
                    ) { [self] in action.perform(self) }
                })
        }
        present(.top) { [self] in CommandMenuDialog(prompt: "Search actions…", sections: sections, close: dismiss) }
    }

    /// Lets the owner choose from a list, in the same menu.
    func choose(_ prompt: String, _ items: [CommandItem]) {
        let section = CommandSection(title: nil, items: items)
        present(.top) { [self] in CommandMenuDialog(prompt: prompt, sections: [section], close: dismiss) }
    }

    /// Such as "Undo change of state".
    var undoTitle: String {
        switch library.undoable?.kind {
        case .added: "Undo add"
        case .edited: "Undo edit"
        case .changedState: "Undo change of state"
        case .addedCharge: "Undo add Charge"
        case .confirmedCharge: "Undo confirmation of a Charge"
        case .changedReminder: "Undo change of reminder"
        case .confirmedFinding: "Undo confirmation of a Finding"
        case .sawNotice: "Undo mark Notices as seen"
        case .filledInReceipt: "Undo filling in a Receipt"
        case .dismissed: "Undo dismissal"
        case .merged: "Undo merge"
        case nil: "Undo"
        }
    }
}
