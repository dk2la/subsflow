import SubsflowCore
import SwiftUI

/// Asks for the owner's OpenRouter key.
struct OpenRouterKeyDialog: View {
    /// Goes on by itself if it succeeds, and what it throws is shown here.
    let save: (Secret) async throws -> Void
    let close: () -> Void
    @State private var key = ""
    @State private var isChecking = false
    @State private var problem: String?

    var body: some View {
        ThemeDialog(
            title: "OpenRouter key", message: "Adding a key sends no email. You choose what OpenRouter may read.",
            actions: [
                DialogAction(title: "Cancel", perform: close),
                DialogAction(
                    title: isChecking ? "Checking…" : "Save", variant: .primary, isDisabled: isChecking || key.isEmpty,
                    perform: submit),
            ],
            close: close
        ) {
            LabeledField(label: "API key") {
                ThemeTextField(label: "API key", text: $key, startsFocused: true, isSecret: true)
            }
            VStack(alignment: .leading, spacing: 4) {
                NoteText(text: "It is kept in the Keychain and synced through iCloud Keychain.")
                Link("Create one at OpenRouter", destination: Self.keys)
                    .textStyle(.small, .medium)
                    .foregroundStyle(ThemeColor.primary)
            }
            if let problem { ProblemText(text: problem) }
        }
    }

    private static let keys = URL(string: "https://openrouter.ai/keys")!

    private func submit() {
        guard !isChecking else { return }
        (isChecking, problem) = (true, nil)
        Task {
            do {
                try await save(Secret(key.trimmingCharacters(in: .whitespacesAndNewlines)))
            } catch {
                problem = error.localizedDescription
            }
            isChecking = false
        }
    }
}

/// Lists the models the owner can choose from, with a search field because there are hundreds.
struct OpenRouterModelDialog: View {
    /// The id of the chosen model.
    let current: OpenRouterModel.ID?
    let load: () async throws -> [OpenRouterModel]
    let choose: (OpenRouterModel) -> Void
    let close: () -> Void
    @State private var models: [OpenRouterModel]?
    @State private var problem: String?
    @State private var search = ""

    private var matches: [OpenRouterModel] {
        let words = search.split(separator: " ")
        return (models ?? []).filter { model in
            words.allSatisfy { "\(model.name) \(model.id)".localizedStandardContains($0) }
        }
    }

    var body: some View {
        ThemeDialog(
            title: "Choose a model",
            message: "Some models are hidden: those that can't give structured answers, and those that the privacy "
                + "settings of your OpenRouter account exclude.",
            actions: [DialogAction(title: "Cancel", perform: close)], close: close
        ) {
            LabeledField(label: "Search models") {
                ThemeTextField(label: "Search models", text: $search, startsFocused: true)
            }
            if let problem {
                ProblemText(text: problem)
            } else if models == nil {
                NoteText(text: "Loading models…")
            } else if matches.isEmpty {
                NoteText(text: "No models match.")
            } else {
                list
            }
            NoteText(
                text: "Subsflow uses only providers that don't store data. If a model has none, reading fails with a "
                    + "message, and you can choose another.")
        }
        .task {
            do { models = try await load() } catch { problem = error.localizedDescription }
        }
    }

    private var list: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.large)
        return ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(matches) { model in
                    ModelRow(model: model, isSelected: model.id == current) {
                        choose(model)
                        close()
                    }
                }
            }
            .padding(4)
        }
        .frame(height: 240)
        .overlay { shape.strokeBorder(ThemeColor.input) }
        .clipShape(shape)
    }
}

private struct ModelRow: View {
    let model: OpenRouterModel
    let isSelected: Bool
    let choose: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(model.name)
                        .textStyle(.small)
                        .foregroundStyle(ThemeColor.foreground)
                    Text(model.id)
                        .textStyle(.extraSmall)
                        .foregroundStyle(ThemeColor.mutedForeground)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if isSelected { Icon(.check, size: 14).foregroundStyle(ThemeColor.foreground) }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background { if isHovering { RoundedRectangle(cornerRadius: Radius.small).fill(ThemeColor.accent) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct RemoveKeyDialog: View {
    let remove: () async throws -> Void
    let close: () -> Void
    @State private var problem: String?

    var body: some View {
        ThemeDialog(
            title: "Remove the OpenRouter key?", message: "Subsflow forgets it on all your devices.",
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
            NoteText(
                text: "This \(deviceName) goes back to reading Receipts on the device. Another device that reads them with "
                    + "OpenRouter can't Scan until you add a key or change its settings.")
            if let problem { ProblemText(text: problem) }
        }
    }
}
