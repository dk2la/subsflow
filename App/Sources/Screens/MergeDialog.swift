import SubsflowCore
import SwiftUI

/// Merges two Subscriptions into one. The owner chooses which details to keep where the two differ.
struct MergeDialog: View {
    private let library: Library
    private let merged: (Subscription.ID) -> Void
    private let close: () -> Void
    @State private var merge: SubscriptionMerge
    @State private var isSaving = false
    @State private var hasChanged = false
    @State private var problem: String?

    /// - Parameter merged: shows the Subscription that the two became.
    init(
        _ merge: SubscriptionMerge, library: Library, merged: @escaping (Subscription.ID) -> Void,
        close: @escaping () -> Void
    ) {
        _merge = State(initialValue: merge)
        (self.library, self.merged, self.close) = (library, merged, close)
    }

    var body: some View {
        ThemeDialog(
            title: "Merge Subscriptions",
            message: "Both become one, with the Charges and Receipts of both. You can undo this.",
            actions: [
                DialogAction(title: "Cancel", perform: close),
                DialogAction(title: "Merge", variant: .primary, isDisabled: isSaving || problem != nil, perform: submit),
            ],
            close: close
        ) {
            RowGroup(title: "To merge") {
                ForEach(SubscriptionMerge.Side.allCases, id: \.self) { side in
                    ValueRow(label: merge[side].details.name, value: origin(of: merge[side]))
                }
            }
            ForEach(rows, id: \.self) { details in
                HStack(alignment: .top, spacing: 12) {
                    ForEach(details, id: \.self) { detail in
                        LabeledField(label: label(of: detail)) {
                            ThemeSelect(
                                label: label(of: detail), value: value(of: detail, merge[detail]),
                                entries: entries(for: detail))
                        }
                    }
                }
            }
            if merge.sharedCharges > 0 {
                RowGroup(title: "Charges") {
                    SettingRow(title: "Count both", detail: sharedChargesText) {
                        ThemeToggle(label: "Count both", isOn: merge.countsBoth) { merge.countsBoth = $0 }
                    }
                }
            }
            if hasChanged, problem == nil {
                NoteText(text: "Something changed in the meantime. These are the current details.")
            }
            if let problem { ProblemText(text: problem) }
        }
        // Such as when a Scan ends.
        .onChange(of: library.subscriptions) { refresh() }
        .onChange(of: library.charges) { refresh() }
    }

    // MARK: Actions

    private func refresh() {
        guard !isSaving else { return }
        Task { await update() }
    }

    /// Shows both as they are now, with what the owner chose so far.
    private func update() async {
        do {
            var (asked, updated) = (merge, try await library.updated(merge))
            // The owner may have chosen something else while waiting.
            while asked != merge { (asked, updated) = (merge, try await library.updated(merge)) }
            if updated.first != merge.first || updated.second != merge.second
                || updated.sharedCharges != merge.sharedCharges
            {
                (merge, hasChanged) = (updated, true)
            }
        } catch {
            problem = error.localizedDescription
        }
    }

    private func submit() {
        guard !isSaving else { return }
        isSaving = true
        Task {
            do {
                let id = try await library.merge(merge)
                close()
                merged(id)
            } catch SubscriptionMergeError.changed {
                await update()
                isSaving = false
            } catch {
                problem = error.localizedDescription
                isSaving = false
            }
        }
    }

    // MARK: Text

    /// The details that differ. Short ones that belong together are side by side.
    private var rows: [[SubscriptionMerge.Detail]] {
        [[.name], [.price, .interval], [.state, .nextRenewal], [.category], [.reminders], [.cancellationLink]]
            .map { $0.filter(isShown) }.filter { !$0.isEmpty }
    }

    /// One that has Ended has nothing left to wait for, so its date doesn't matter.
    private func isShown(_ detail: SubscriptionMerge.Detail) -> Bool {
        merge.differs(in: detail) && (detail != .nextRenewal || state.dateLabel != nil)
    }

    private var state: SubscriptionState { merge[merge[.state]].state }

    private func origin(of subscription: Subscription) -> String {
        let price = "\(subscription.details.price.text) · \(subscription.details.renewal.interval.text)"
        let mailboxes = subscription.mailboxes
        return "\(price)\n\(mailboxes.isEmpty ? "Added by hand" : mailboxes.joined(separator: ", "))"
    }

    private func label(of detail: SubscriptionMerge.Detail) -> String {
        switch detail {
        case .name: "Name"
        case .price: state == .trial ? "Regular price" : "Price"
        case .interval: "Renews"
        case .state: "State"
        case .nextRenewal: state.dateLabel ?? "Date"
        case .category: "Category"
        case .reminders: "Reminder"
        case .cancellationLink: "Cancellation link"
        }
    }

    private func value(of detail: SubscriptionMerge.Detail, _ side: SubscriptionMerge.Side) -> String {
        let subscription = merge[side]
        let details = subscription.details
        return switch detail {
        case .name: details.name
        case .price: details.price.text
        case .interval: details.renewal.interval.text
        case .state: subscription.state.name
        case .nextRenewal: details.renewal.next.shortText(today: library.today)
        case .category: details.category.name
        case .reminders: subscription.reminders.text
        case .cancellationLink: details.cancellationPage?.text.replacing("https://", with: "") ?? "None"
        }
    }

    private func entries(for detail: SubscriptionMerge.Detail) -> [MenuEntry] {
        SubscriptionMerge.Side.allCases.filter { merge.offers($0, for: detail) }.map { side in
            .choice(value(of: detail, side), isSelected: merge[detail] == side) { merge[detail] = side }
        }
    }

    private var sharedChargesText: String {
        let count = merge.sharedCharges
        return """
            \(count == 1 ? "1 Charge has" : "\(count) Charges have") the same amount on both sides, at most 3 days apart. \
            Each counts once. Turn this on if both were really taken.
            """
    }
}

extension ReminderChoices {
    /// Such as `3 days before renewal`.
    fileprivate var text: String {
        if isOff { return "Off" }
        func text(_ days: Int?, _ event: String) -> String? {
            days.map { "\($0) \($0 == 1 ? "day" : "days") before \(event)" }
        }
        let parts = [text(trialDays, "Trial end"), text(renewalDays, "renewal")].compactMap(\.self)
        return parts.isEmpty ? "Default" : parts.joined(separator: ", ")
    }
}

extension Subscription {
    /// The addresses of the Mailboxes it was found in, each once.
    var mailboxes: [String] {
        var seen = Set<String>()
        return sources.map(\.mailbox).filter { seen.insert($0).inserted }
    }
}
