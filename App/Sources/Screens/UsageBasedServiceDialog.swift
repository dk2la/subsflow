import SubsflowCore
import SwiftUI

/// Adds a Usage-based Service by hand, or edits one.
struct UsageBasedServiceDialog: View {
    private let title: String
    private let message: String
    private let saveTitle: String
    private let startsFocused: Bool
    private let save: (UsageBasedServiceDetails) async throws -> Void
    private let close: () -> Void
    @State private var details: UsageBasedServiceDetails
    @State private var isSaving = false
    @State private var problem: String?

    /// - Parameter save: closes the dialog if it succeeds, and shows what went wrong if it throws.
    init(
        addingIn category: Category, save: @escaping (UsageBasedServiceDetails) async throws -> Void,
        close: @escaping () -> Void
    ) {
        (title, saveTitle, startsFocused) = ("Add Usage-based Service", "Add", true)
        message = "Track something charged by consumption, such as an API. You add its Charges afterwards."
        _details = State(initialValue: UsageBasedServiceDetails(name: "", category: category))
        (self.save, self.close) = (save, close)
    }

    init(
        editing service: UsageBasedService, save: @escaping (UsageBasedServiceDetails) async throws -> Void,
        close: @escaping () -> Void
    ) {
        (title, saveTitle, startsFocused) = ("Edit Usage-based Service", "Save", false)
        message = "Correct any of its details."
        _details = State(initialValue: service.details)
        (self.save, self.close) = (save, close)
    }

    init(
        confirming finding: Finding, save: @escaping (UsageBasedServiceDetails) async throws -> Void,
        close: @escaping () -> Void
    ) {
        (title, saveTitle, startsFocused) = ("Confirm \(finding.service)", "Confirm", false)
        message = "Found in \(finding.mailbox). It is charged by consumption. The amounts in its Receipts become Charges."
        _details = State(initialValue: UsageBasedServiceDetails(name: finding.service, category: .work))
        (self.save, self.close) = (save, close)
    }

    var body: some View {
        ThemeDialog(
            title: title,
            message: message,
            actions: [
                DialogAction(title: "Cancel", perform: close),
                DialogAction(
                    title: saveTitle, variant: .primary,
                    isDisabled: !details.problems.isEmpty || isSaving, perform: submit),
            ],
            close: close
        ) {
            LabeledField(label: "Name") {
                ThemeTextField(label: "Name", text: $details.name, startsFocused: startsFocused)
            }
            LabeledField(label: "Category") {
                ThemeSelect(label: "Category", value: details.category.name, entries: categoryEntries)
            }
            if let problem { ProblemText(text: problem) }
        }
    }

    private var categoryEntries: [MenuEntry] {
        Category.allCases.map { category in
            .choice(category.name, isSelected: details.category == category) { details.category = category }
        }
    }

    private func submit() {
        guard details.problems.isEmpty, !isSaving else { return }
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
