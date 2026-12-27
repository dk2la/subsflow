import SwiftUI

struct EditSubscriptionDialog: View {
    @State private var draft: SubscriptionItem
    private let save: (SubscriptionItem) -> Void
    private let close: () -> Void

    init(subscription: SubscriptionItem, save: @escaping (SubscriptionItem) -> Void, close: @escaping () -> Void) {
        _draft = State(initialValue: subscription)
        self.save = save
        self.close = close
    }

    var body: some View {
        ThemeDialog(
            title: "Edit Subscription",
            message: "Changes are kept until you quit the app.",
            actions: [
                DialogAction(title: "Cancel", perform: close),
                DialogAction(title: "Save", variant: .primary) {
                    save(draft)
                    close()
                },
            ],
            close: close
        ) {
            LabeledField(label: "Name") { ThemeTextField(label: "Name", text: $draft.name) }
            LabeledField(label: "Category") {
                ThemeMenu(entries: categoryEntries, matchesButtonWidth: true) {
                    Text(draft.category.name)
                    Spacer(minLength: 0)
                    Icon(.chevronDown).foregroundStyle(ThemeColor.mutedForeground)
                }
                .buttonStyle(.theme(.outline, fillsWidth: true))
                .accessibilityLabel("Category, \(draft.category.name)")
            }
        }
    }

    private var categoryEntries: [MenuEntry] {
        CategoryItem.allCases.map { category in
            .choice(category.name, isSelected: draft.category == category) { draft.category = category }
        }
    }
}
