import SubsflowCore
import SwiftUI

/// Adds a Subscription by hand, or edits one.
struct SubscriptionDialog: View {
    private let title: String
    private let saveTitle: String
    private let isNew: Bool
    private let save: (SubscriptionDetails, SubscriptionState) async throws -> Void
    private let close: () -> Void
    @State private var draft: SubscriptionDraft
    @State private var isSaving = false
    @State private var problem: String?

    /// - Parameter save: closes the dialog if it succeeds, and shows what went wrong if it throws.
    init(
        adding draft: SubscriptionDraft,
        save: @escaping (SubscriptionDetails, SubscriptionState) async throws -> Void,
        close: @escaping () -> Void
    ) {
        (title, saveTitle, isNew) = ("Add Subscription", "Add", true)
        _draft = State(initialValue: draft)
        (self.save, self.close) = (save, close)
    }

    init(
        editing subscription: Subscription, today: CalendarDay,
        save: @escaping (SubscriptionDetails) async throws -> Void,
        close: @escaping () -> Void
    ) {
        (title, saveTitle, isNew) = ("Edit Subscription", "Save", false)
        _draft = State(initialValue: SubscriptionDraft(editing: subscription, today: today))
        self.save = { details, _ in try await save(details) }
        self.close = close
    }

    var body: some View {
        ThemeDialog(
            title: title,
            message: isNew ? "Track something that renews, such as rent." : "Correct any of its details.",
            actions: [
                DialogAction(title: "Cancel", perform: close),
                DialogAction(
                    title: saveTitle, variant: .primary, isDisabled: draft.details == nil || isSaving,
                    perform: submit),
            ],
            close: close
        ) {
            LabeledField(label: "Name") {
                ThemeTextField(label: "Name", text: $draft.name, startsFocused: isNew)
            }
            HStack(alignment: .top, spacing: 12) {
                LabeledField(label: priceLabel) {
                    ThemeTextField(label: priceLabel, text: $draft.amount)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                    if let problem = draft.amountProblem { ProblemText(text: problem) }
                }
                LabeledField(label: "Currency") {
                    ThemeSelect(label: "Currency", value: draft.currency, entries: currencyEntries)
                }
            }
            HStack(alignment: .top, spacing: 12) {
                LabeledField(label: "Renews every") {
                    ThemeTextField(label: "Renews every", text: $draft.intervalCount)
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                    if let problem = draft.intervalProblem { ProblemText(text: problem) }
                }
                LabeledField(label: "Period") {
                    ThemeSelect(label: "Period", value: unitName(draft.intervalUnit), entries: unitEntries)
                }
            }
            if isNew {
                LabeledField(label: "State") {
                    ThemeSelect(label: "State", value: draft.state.name, entries: stateEntries)
                }
            }
            HStack(alignment: .top, spacing: 12) {
                if let label = draft.state.dateLabel {
                    LabeledField(label: label) {
                        ThemeDayField(label: label, day: $draft.nextRenewal)
                        if let problem = draft.nextRenewalProblem { ProblemText(text: problem) }
                    }
                }
                LabeledField(label: "Category") {
                    ThemeSelect(label: "Category", value: draft.category.name, entries: categoryEntries)
                }
            }
            LabeledField(label: "Cancellation link") {
                ThemeTextField(label: "Cancellation link", text: $draft.cancellationLink)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    #endif
                if let problem = draft.cancellationLinkProblem { ProblemText(text: problem) }
            }
            if let problem { ProblemText(text: problem) }
        }
    }

    private func submit() {
        guard let details = draft.details, !isSaving else { return }
        isSaving = true
        Task {
            do {
                try await save(details, draft.state)
                close()
            } catch {
                problem = error.localizedDescription
                isSaving = false
            }
        }
    }

    private var priceLabel: String { draft.state == .trial ? "Regular price" : "Price" }

    private var stateEntries: [MenuEntry] {
        [SubscriptionState.active, .trial].map { state in
            .choice(state.name, isSelected: draft.state == state) { draft.state = state }
        }
    }

    private var currencyEntries: [MenuEntry] {
        draft.currencies.map { currency in
            .choice(currency, isSelected: draft.currency == currency) { draft.currency = currency }
        }
    }

    private var unitEntries: [MenuEntry] {
        [RenewalInterval.Unit.day, .week, .month, .year].map { unit in
            .choice(unitName(unit), isSelected: draft.intervalUnit == unit) { draft.intervalUnit = unit }
        }
    }

    private func unitName(_ unit: RenewalInterval.Unit) -> String {
        unit.name(count: Int(draft.intervalCount) ?? 0).capitalized
    }

    private var categoryEntries: [MenuEntry] {
        Category.allCases.map { category in
            .choice(category.name, isSelected: draft.category == category) { draft.category = category }
        }
    }
}
