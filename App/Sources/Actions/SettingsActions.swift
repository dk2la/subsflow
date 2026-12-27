import SubsflowCore
import SwiftUI

extension AppAction {
    /// What can also be changed in the settings, apart from the Composio key, which is with the Mailboxes.
    static let settingsActions: [AppAction] = [
        AppAction(title: "Read Receipts with…", group: .settings, icon: .sparkles) { $0.chooseReader() },
        AppAction(title: "Set the OpenRouter key…", group: .settings, icon: .settings) { $0.enterOpenRouterKey() },
        AppAction(
            title: "Choose an OpenRouter model…", group: .settings, icon: .sparkles,
            isAvailable: { $0.library.openRouter.hasKey }
        ) { $0.chooseOpenRouterModel() },
        AppAction(
            title: "Remove the OpenRouter key…", group: .settings, icon: .close,
            isAvailable: { $0.library.openRouter.hasKey }
        ) { $0.removeOpenRouterKey() },
        AppAction(
            title: "Send unreadable Receipts automatically", group: .settings, icon: .sparkles,
            isAvailable: { $0.library.openRouter.settings.canStartSending }
        ) { $0.sendUnreadable(automatically: true) },
        AppAction(
            title: "Stop sending unreadable Receipts automatically", group: .settings, icon: .close,
            isAvailable: { $0.library.openRouter.settings.sendsUnreadable }
        ) { $0.sendUnreadable(automatically: false) },
        AppAction(
            title: "Turn on reminders on this \(deviceName)", group: .settings, icon: .check,
            isAvailable: { !$0.library.reminders.isOn }
        ) { $0.turnReminders(on: true) },
        AppAction(
            title: "Turn off reminders on this \(deviceName)", group: .settings, icon: .close,
            isAvailable: { $0.library.reminders.isOn }
        ) { $0.turnReminders(on: false) },
    ]
}

extension ReadingSettings {
    fileprivate var canStartSending: Bool { reader == .onDevice && !sendsUnreadable }
}

extension Workspace {
    fileprivate func chooseReader() {
        let openRouter = library.openRouter
        choose(
            "Read Receipts with…",
            [ReaderChoice.onDevice, .openRouter].map { reader in
                CommandItem(title: reader.name, isSelected: reader == openRouter.settings.reader) { [self] in
                    changeReading { await openRouter.choose(reader) }
                }
            })
    }

    fileprivate func sendUnreadable(automatically isOn: Bool) {
        changeReading { await self.library.openRouter.sendUnreadable(automatically: isOn) }
    }

    /// The settings aren't on screen to say what went wrong.
    private func changeReading(_ change: @escaping () async -> Void) {
        Task {
            await change()
            if let problem = library.openRouter.problem { show(problem: problem) }
        }
    }

    func enterOpenRouterKey() {
        let openRouter = library.openRouter
        present { [self] in
            OpenRouterKeyDialog(
                save: { key in
                    try await openRouter.save(key)
                    // Neither is of use without the other.
                    if openRouter.settings.model == nil { self.chooseOpenRouterModel() } else { self.dismiss() }
                }, close: self.dismiss)
        }
    }

    func chooseOpenRouterModel() {
        let openRouter = library.openRouter
        present { [self] in
            OpenRouterModelDialog(
                current: openRouter.settings.model, load: openRouter.models,
                choose: { model in self.changeReading { await openRouter.choose(model) } }, close: self.dismiss)
        }
    }

    func removeOpenRouterKey() {
        present { [self] in RemoveOpenRouterKeyDialog(remove: self.library.openRouter.removeKey, close: self.dismiss) }
    }

    func turnReminders(on isOn: Bool) { Task { await library.turnReminders(on: isOn) } }
}
