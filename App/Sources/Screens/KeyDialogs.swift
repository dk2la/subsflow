import SubsflowCore
import SwiftUI

/// Asks for the owner's key to a service, and checks it before it is kept.
struct KeyDialog<Field: View>: View {
    let title: String
    let message: String
    /// Closes the dialog or goes on to another one if it succeeds. What it throws is shown here.
    let save: (Secret) async throws -> Void
    let close: () -> Void
    /// The field for the key, with where to find it.
    @ViewBuilder let field: (Binding<String>) -> Field
    @State private var key = ""
    @State private var isChecking = false
    @State private var problem: String?

    var body: some View {
        ThemeDialog(
            title: title, message: message,
            actions: [
                DialogAction(title: "Cancel", perform: close),
                DialogAction(
                    title: isChecking ? "Checking…" : "Save", variant: .primary, isDisabled: isChecking || key.isEmpty,
                    perform: submit),
            ],
            close: close
        ) {
            field($key)
            if let problem { ProblemText(text: problem) }
        }
    }

    private func submit() {
        guard !isChecking else { return }
        (isChecking, problem) = (true, nil)
        Task {
            do { try await save(Secret(key).trimmed) } catch { problem = error.localizedDescription }
            isChecking = false
        }
    }
}

/// Asks before a key is removed.
struct RemoveKeyDialog<Consequences: View>: View {
    let title: String
    let remove: () async throws -> Void
    let close: () -> Void
    @ViewBuilder let consequences: Consequences
    @State private var problem: String?

    var body: some View {
        ThemeDialog(
            title: title, message: "Subsflow forgets it on all your devices.",
            actions: [
                DialogAction(title: "Cancel", perform: close),
                DialogAction(title: "Remove", variant: .primary) {
                    Task {
                        do {
                            try await remove()
                            close()
                        } catch {
                            problem = error.localizedDescription
                        }
                    }
                },
            ],
            close: close
        ) {
            consequences
            if let problem { ProblemText(text: problem) }
        }
    }
}
