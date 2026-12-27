import SwiftUI

/// The screens that take the place of a Subscription in the main area.
enum Screen: Hashable, CaseIterable {
    /// The review list, which `G` `I` opens.
    case review
    case mailboxes

    var name: String {
        switch self {
        case .review: "Review"
        case .mailboxes: "Mailboxes"
        }
    }

    /// The key that opens it after `G`.
    var goToLetter: Character {
        switch self {
        case .review: "i"
        case .mailboxes: "m"
        }
    }

    var icon: IconName {
        switch self {
        case .review: .inbox
        case .mailboxes: .mail
        }
    }

    @ViewBuilder func view(back: (() -> Void)?) -> some View {
        switch self {
        case .review: ReviewView(back: back)
        case .mailboxes: MailboxesView(back: back)
        }
    }

    fileprivate func row(count: Int, isCurrent: Bool, open: @escaping () -> Void) -> some View {
        SidebarNavigationRow(title: name, icon: icon, count: count, isCurrent: isCurrent, action: open)
    }
}

/// The sidebar rows that open the screens.
struct ScreenRows: View {
    @Binding var screen: Screen?
    @Environment(Library.self) private var library

    var body: some View {
        VStack(spacing: 1) {
            ForEach(Screen.allCases, id: \.self) { item in
                item.row(count: count(item), isCurrent: screen == item) { screen = item }
            }
        }
    }

    private func count(_ screen: Screen) -> Int {
        switch screen {
        case .review: library.scans.reviewCount
        case .mailboxes: library.scans.mailboxes.count
        }
    }
}

/// A top bar with the screen's name, and content that scrolls below it.
struct ScreenLayout<Actions: View, Content: View>: View {
    let screen: Screen
    let back: (() -> Void)?
    @ViewBuilder let actions: Actions
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            TopBar(isLeading: back != nil) {
                if let back {
                    Button(action: back) { Icon(.back) }
                        .buttonStyle(.theme(.ghostMuted, size: .iconSmall))
                        .accessibilityLabel("Back")
                }
                Text(screen.name)
                    .textStyle(.small, .medium)
                    .foregroundStyle(ThemeColor.foreground)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                actions
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) { content }
                    .padding(20)
                    .frame(maxWidth: Metrics.contentMaxWidth, alignment: .leading)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

/// A muted explanation.
struct NoteText: View {
    let text: String

    var body: some View {
        Text(text)
            .textStyle(.small)
            .foregroundStyle(ThemeColor.mutedForeground)
            .fixedSize(horizontal: false, vertical: true)
    }
}
