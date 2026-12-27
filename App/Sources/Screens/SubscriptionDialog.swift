import SubsflowCore
import SwiftUI

/// Adds a Subscription by hand, or edits one.
struct SubscriptionDialog: View {
    private let title: String
    private let saveTitle: String
    private let isNew: Bool
    private let save: (SubscriptionDetails) async throws -> Void
    private let close: () -> Void
    @State private var draft: SubscriptionDraft
    @State private var isSaving = false
    @State private var problem: String?

    /// - Parameter save: closes the dialog if it succeeds, and shows what went wrong if it throws.
    init(
        adding draft: SubscriptionDraft, save: @escaping (SubscriptionDetails) async throws -> Void,
        close: @escaping () -> Void
    ) {
        (title, saveTitle, isNew) = ("Add Subscription", "Add", true)
        _draft = State(initialValue: draft)
        (self.save, self.close) = (save, close)
    }

    init(
        editing details: SubscriptionDetails, save: @escaping (SubscriptionDetails) async throws -> Void,
        close: @escaping () -> Void
    ) {
        (title, saveTitle, isNew) = ("Edit Subscription", "Save", false)
        _draft = State(initialValue: SubscriptionDraft(editing: details))
        (self.save, self.close) = (save, close)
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
                LabeledField(label: "Price") {
                    ThemeTextField(label: "Price", text: $draft.amount)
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
            HStack(alignment: .top, spacing: 12) {
                LabeledField(label: "Next renewal") { ThemeDayField(label: "Next renewal", day: $draft.nextRenewal) }
                LabeledField(label: "Category") {
                    ThemeSelect(label: "Category", value: draft.category.name, entries: categoryEntries)
                }
            }
            if let problem { ProblemText(text: problem) }
        }
    }

    private func submit() {
        guard let details = draft.details, !isSaving else { return }
        isSaving = true
        Task {
            do {
                try await save(details)
                close()
            } catch {
                problem = error.localizedDescription
                isSaving = false
            }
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
