import SubsflowCore
import SwiftUI

extension AppAction {
    static let subscriptionActions: [AppAction] = [
        AppAction(title: "Add Subscription…", group: .add, icon: .plus, hotkeys: [.key("c")]) {
            $0.addSubscription()
        },
        AppAction(
            title: "Open", group: .subscription, icon: .layers, hotkeys: [.special(.return)],
            isAvailable: { $0.isReviewing ? $0.focusedEntry != nil : $0.isOnRow && $0.focused != $0.opened }
        ) { workspace in
            if workspace.isReviewing {
                workspace.openFocusedEntry()
            } else if let focused = workspace.focused {
                workspace.open(focused, showsFocus: true)
            }
        },
        AppAction(
            title: "Peek", group: .subscription, icon: .eye, hotkeys: [.special(.space)],
            isAvailable: \.isOnRow,
            perform: { $0.setPeeking(!$0.isPeeking) },
            // A tap keeps it open, holding the key shows it only for as long as that.
            release: { if $1 > 0.35 { $0.setPeeking(false) } }),
        AppAction(
            title: "Edit…", group: .subscription, icon: .pencil, hotkeys: [.key("e")],
            isAvailable: { $0.targets.count == 1 || $0.targetService != nil || $0.isReviewing && $0.focusedEntry != nil }
        ) { workspace in
            if workspace.isReviewing { return workspace.openFocusedEntry() }
            if let target = workspace.targets.first { workspace.edit(target) }
            if let service = workspace.targetService { workspace.edit(service) }
        },
        AppAction(
            title: "Change state…", group: .subscription, icon: .state, hotkeys: [.key("s")],
            isAvailable: { !$0.targets.isEmpty }
        ) { $0.chooseState() },
        AppAction(
            title: "Change reminder…", group: .subscription, icon: .state,
            isAvailable: { $0.targets.count == 1 && $0.targets[0].reminderEvent != nil }
        ) { $0.chooseReminder() },
        AppAction(
            title: "Confirm a Charge…", group: .subscription, icon: .check,
            isAvailable: { !$0.targetExpectedCharges.isEmpty }
        ) { $0.chooseChargeToConfirm() },
        AppAction(
            title: "Open cancellation page", group: .subscription, icon: .externalLink,
            isAvailable: { $0.targetCancellationPage != nil }
        ) { workspace in
            if let page = workspace.targetCancellationPage { workspace.openInBrowser(page) }
        },
        AppAction(
            title: "Select", group: .subscription, icon: .select, hotkeys: [.key("x")],
            isAvailable: \.isOnSubscription
        ) { $0.toggleSelected() },
        AppAction(
            title: "Select all", group: .subscription, icon: .select, hotkeys: [.key("a", .command)],
            isAvailable: { !$0.visibleSubscriptions.isEmpty && $0.isListInUse }
        ) { $0.selectAll() },
    ]
}

extension Workspace {
    fileprivate var targetCancellationPage: URL? {
        targets.count == 1 ? targets.first?.details.cancellationPage?.url : nil
    }

    /// The Charges of one item that were never confirmed, newest first.
    fileprivate var targetExpectedCharges: [Charge] {
        guard targets.count == 1 else { return [] }
        return library.charges.of(targets[0].id).filter { $0.status == .expected }
    }

    fileprivate func chooseChargeToConfirm() {
        choose(
            "Confirm a Charge of \(targetName ?? "")…",
            targetExpectedCharges.map { charge in
                CommandItem(title: "\(charge.day.text) · \(charge.amount.text)") { [self] in
                    attempt { try await self.library.confirmCharge(charge.id) }
                }
            })
    }

    fileprivate func chooseReminder() {
        guard let target = targets.first else { return }
        choose(
            "Remind me of \(target.details.name)…",
            target.reminderOptions.map { option in
                CommandItem(title: option.title, isSelected: option.isSelected) { [self] in
                    attempt { try await self.library.setReminder(of: target.id, to: option.timing) }
                }
            })
    }

    func addSubscription() {
        let draft = SubscriptionDraft(category: query.category ?? .entertainment, today: library.today)
        present { [self] in
            SubscriptionDialog(
                adding: draft, save: { self.open(try await self.library.add($0, state: $1)) },
                close: self.dismiss)
        }
    }

    func edit(_ subscription: Subscription) {
        present { [self] in
            SubscriptionDialog(
                editing: subscription, today: library.today,
                save: { try await self.library.edit(subscription.id, $0, from: subscription.details) }, close: self.dismiss)
        }
    }

    /// Lists the states that the targets can change to.
    func chooseState() {
        let targets = targets
        choose(
            "Change state of \(targetName ?? "")…",
            SubscriptionState.changes(for: targets.map(\.state)).map { state in
                CommandItem(title: state.changeTitle, dot: state.color) { [self] in changeState(of: targets, to: state) }
            })
    }

    /// Asks first if the owner has to do something with the provider.
    func changeState(of subscriptions: [Subscription], to state: SubscriptionState) {
        let changing = subscriptions.filter { $0.state.changes.contains(state) }
        let record = { [self] in
            attempt { try await self.library.changeState(of: changing.map(\.id), to: state) }
        }
        guard state == .cancelled, !changing.isEmpty else { return record() }
        present { [self] in CancelledDialog(subscriptions: changing, record: record, close: dismiss) }
    }
}

extension SubscriptionState {
    /// The name of the action that records this state.
    var changeTitle: String { "Mark as \(name)\(self == .cancelled ? "…" : "")" }
}
