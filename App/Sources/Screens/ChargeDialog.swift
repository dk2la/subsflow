import SubsflowCore
import SwiftUI

/// Adds a Charge to a Usage-based Service by hand.
struct ChargeDialog: View {
    private let serviceName: String
    private let today: CalendarDay
    private let currencies: [String]
    private let save: (ChargeDetails) async throws -> Void
    private let close: () -> Void
    @State private var amount = ""
    @State private var currency: String
    @State private var day: CalendarDay
    @State private var isSaving = false
    @State private var problem: String?

    /// - Parameters:
    ///   - latest: the service's latest Charge, whose currency is most likely the right one again.
    ///   - save: closes the dialog if it succeeds, and shows what went wrong if it throws.
    init(
        serviceName: String, latest: Charge?, today: CalendarDay,
        save: @escaping (ChargeDetails) async throws -> Void, close: @escaping () -> Void
    ) {
        self.serviceName = serviceName
        self.today = today
        currencies = Money.currencies(keeping: latest?.amount.currency)
        _currency = State(initialValue: latest?.amount.currency ?? currencies[0])
        _day = State(initialValue: today)
        (self.save, self.close) = (save, close)
    }

    var body: some View {
        ThemeDialog(
            title: "Add Charge",
            message: "Record what \(serviceName) charged you.",
            actions: [
                DialogAction(title: "Cancel", perform: close),
                DialogAction(
                    title: "Add", variant: .primary, isDisabled: problems != [] || isSaving, perform: submit),
            ],
            close: close
        ) {
            HStack(alignment: .top, spacing: 12) {
                LabeledField(label: "Amount") {
                    ThemeTextField(label: "Amount", text: $amount, startsFocused: true)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                    // Nothing to say while the field is still empty: Add is off anyway.
                    if !amount.isEmpty, problems.contains(.amount) {
                        ProblemText(text: "Enter an amount such as 12.99.")
                    }
                }
                LabeledField(label: "Currency") {
                    ThemeSelect(label: "Currency", value: currency, entries: currencyEntries)
                }
            }
            LabeledField(label: "Date") {
                ThemeDayField(label: "Date", day: $day)
                if problems.contains(.day) { ProblemText(text: "This day is still to come.") }
            }
            if let problem { ProblemText(text: problem) }
        }
    }

    /// An amount that can't be read counts as zero, which is refused.
    private var details: ChargeDetails {
        ChargeDetails(amount: Money(Money.amount(typed: amount) ?? 0, currency), day: day)
    }

    private var problems: Set<ChargeDetails.Problem> { details.problems(today: today) }

    private var currencyEntries: [MenuEntry] {
        currencies.map { choice in .choice(choice, isSelected: currency == choice) { currency = choice } }
    }

    private func submit() {
        guard problems.isEmpty, !isSaving else { return }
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
}
