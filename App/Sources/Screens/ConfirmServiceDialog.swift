import SubsflowCore
import SwiftUI

/// Confirms a Finding as a Usage-based Service.
struct ConfirmServiceDialog: View {
    let finding: Finding
    let save: (UsageBasedServiceDetails) async throws -> Void
    let close: () -> Void
    @State private var details: UsageBasedServiceDetails
    @State private var isSaving = false
    @State private var problem: String?

    init(
        finding: Finding, save: @escaping (UsageBasedServiceDetails) async throws -> Void, close: @escaping () -> Void
    ) {
        (self.finding, self.save, self.close) = (finding, save, close)
        _details = State(initialValue: UsageBasedServiceDetails(name: finding.service, category: .work))
    }

    var body: some View {
        ThemeDialog(
            title: "Confirm \(finding.service)",
            message: "Found in \(finding.mailbox). It is charged by usage, so it has no fixed price.",
            actions: [
                DialogAction(title: "Cancel", perform: close),
                DialogAction(
                    title: "Confirm", variant: .primary, isDisabled: !details.problems.isEmpty || isSaving,
                    perform: submit),
            ],
            close: close
        ) {
            LabeledField(label: "Name") { ThemeTextField(label: "Name", text: $details.name) }
            LabeledField(label: "Category") {
                ThemeSelect(
                    label: "Category", value: details.category.name,
                    entries: Category.allCases.map { category in
                        .choice(category.name, isSelected: details.category == category) { details.category = category }
                    })
            }
            NoteText(text: "The amounts in its Receipts are added as Charges.")
            if let problem { ProblemText(text: problem) }
        }
    }

    private func submit() {
        guard !isSaving else { return }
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
