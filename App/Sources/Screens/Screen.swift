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
