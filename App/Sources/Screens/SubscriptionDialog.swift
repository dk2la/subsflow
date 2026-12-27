import SubsflowCore
import SwiftUI

/// Adds a Subscription by hand, edits one, or confirms what waits for review, which may be a Usage-based Service.
struct SubscriptionDialog: View {
    private let title: String
    private let message: String
    private let saveTitle: String
    private let isNew: Bool
    private let startsFocused: Bool
    /// Given the day of the Charge too, if it confirms one.
    private let save: (SubscriptionDetails, SubscriptionState, CalendarDay?) async throws -> Void
    /// Nil if it can only be a Subscription.
    private var saveUsage: ((UsageBasedServiceDetails, Money?, CalendarDay?) async throws -> Void)?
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
        (title, saveTitle, isNew, startsFocused) = ("Add Subscription", "Add", true, true)
        message = "Track something that renews, such as rent."
        _draft = State(initialValue: draft)
        self.save = { details, state, _ in try await save(details, state) }
        self.close = close
    }

    init(
        editing subscription: Subscription, today: CalendarDay,
        save: @escaping (SubscriptionDetails) async throws -> Void,
        close: @escaping () -> Void
    ) {
        (title, saveTitle, isNew, startsFocused) = ("Edit Subscription", "Save", false, false)
        message = "Correct any of its details."
        _draft = State(initialValue: SubscriptionDraft(editing: subscription, today: today))
        self.save = { details, _, _ in try await save(details) }
        self.close = close
    }

    init(
        confirming finding: Finding, draft: SubscriptionDraft,
        save: @escaping (SubscriptionDetails, SubscriptionState, CalendarDay?) async throws -> Void,
        saveUsage: @escaping (UsageBasedServiceDetails, Money?, CalendarDay?) async throws -> Void,
        close: @escaping () -> Void
    ) {
        (title, saveTitle, isNew, startsFocused) = ("Confirm \(finding.service)", "Confirm", true, false)
        message = "Found in \(finding.mailbox). Check the details before it is tracked."
        _draft = State(initialValue: draft)
        (self.save, self.saveUsage, self.close) = (save, saveUsage, close)
    }

    init(
        fillingIn receipt: UnreadableReceipt, draft: SubscriptionDraft,
        save: @escaping (SubscriptionDetails, SubscriptionState, CalendarDay?) async throws -> Void,
        saveUsage: @escaping (UsageBasedServiceDetails, Money?, CalendarDay?) async throws -> Void,
        close: @escaping () -> Void
    ) {
        (title, saveTitle, isNew, startsFocused) = ("Fill in Receipt", "Confirm", true, true)
        message = """
            “\(receipt.subject)” from \(receipt.sender), \(receipt.date.dayText). If this service is already tracked \
            from this Mailbox, only the Charge is added.
            """
        _draft = State(initialValue: draft)
        (self.save, self.saveUsage, self.close) = (save, saveUsage, close)
    }

    var body: some View {
        ThemeDialog(
            title: title,
            message: message,
            actions: [
                DialogAction(title: "Cancel", perform: close),
                DialogAction(
                    title: saveTitle, variant: .primary, isDisabled: !draft.canSave || isSaving,
                    perform: submit),
            ],
            close: close
        ) {
            LabeledField(label: "Name") {
                ThemeTextField(label: "Name", text: $draft.name, startsFocused: startsFocused)
            }
            if saveUsage != nil {
                LabeledField(label: "Kind") {
                    ThemeSelect(label: "Kind", value: kindName(draft.kind), entries: kindEntries)
                }
            }
            HStack(alignment: .top, spacing: 12) {
                LabeledField(label: priceLabel) {
                    ThemeTextField(label: priceLabel, text: $draft.amount)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                    if let problem = draft.amountProblem { ProblemText(text: problem) }
                    if draft.isPriceMissing { NotInReceiptText() }
                }
                LabeledField(label: "Currency") {
                    if draft.typesCurrency {
                        ThemeTextField(label: "Currency", text: $draft.currency)
                            .autocorrectionDisabled()
                            #if os(iOS)
                            .textInputAutocapitalization(.characters)
                            #endif
                        if let problem = draft.currencyProblem { ProblemText(text: problem) }
                    } else {
                        ThemeSelect(label: "Currency", value: draft.currency, entries: currencyEntries)
                    }
                }
            }
            if let day = Binding($draft.chargeDay), draft.hasCharge {
                LabeledField(label: "Charged on") {
                    ThemeDayField(label: "Charged on", day: day)
                    if let problem = draft.chargeDayProblem { ProblemText(text: problem) }
                }
            }
            if draft.kind == .usageBased { categoryField } else { renewalFields }
            if let problem { ProblemText(text: problem) }
        }
    }

    private var categoryField: some View {
        LabeledField(label: "Category") {
            ThemeSelect(label: "Category", value: draft.category.name, entries: categoryEntries)
        }
    }

    /// What only a Subscription has, and its Category.
    @ViewBuilder private var renewalFields: some View {
        HStack(alignment: .top, spacing: 12) {
            LabeledField(label: "Renews every") {
                ThemeTextField(label: "Renews every", text: $draft.intervalCount)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                if let problem = draft.intervalProblem { ProblemText(text: problem) }
                if draft.isIntervalMissing { NotInReceiptText() }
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
                    if draft.needsNextRenewal {
                        Button("Choose a day") { draft.chooseNextRenewal() }
                            .buttonStyle(.theme(.outline, fillsWidth: true))
                            .accessibilityLabel("\(label), choose a day")
                        if draft.isRenewalMissing { NotInReceiptText() }
                    } else {
                        ThemeDayField(label: label, day: $draft.nextRenewal)
                        if let problem = draft.nextRenewalProblem { ProblemText(text: problem) }
                    }
                }
            }
            categoryField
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
    }

    private func submit() {
        guard draft.canSave, !isSaving else { return }
        isSaving = true
        Task {
            do {
                if draft.kind == .usageBased, let saveUsage, let usage = draft.usageDetails {
                    try await saveUsage(usage.details, usage.amount, draft.correctedChargeDay)
                } else if let details = draft.details {
                    try await save(details, draft.state, draft.correctedChargeDay)
                }
                close()
            } catch {
                problem = error.localizedDescription
                isSaving = false
            }
        }
    }

    private var priceLabel: String {
        if draft.kind == .usageBased { return "Latest Charge" }
        return draft.state == .trial ? "Regular price" : "Price"
    }

    private var kindEntries: [MenuEntry] {
        [ReceiptItem.Kind.subscription, .usageBased].map { kind in
            .choice(kindName(kind), isSelected: draft.kind == kind) { draft.kind = kind }
        }
    }

    private func kindName(_ kind: ReceiptItem.Kind) -> String {
        kind == .usageBased ? "Usage-based Service" : "Subscription"
    }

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

/// Marks a detail that the owner has to fill in when confirming a Finding.
private struct NotInReceiptText: View {
    var body: some View {
        Text("Not in the Receipt")
            .textStyle(.extraSmall)
            .foregroundStyle(ThemeColor.mutedForeground)
    }
}
