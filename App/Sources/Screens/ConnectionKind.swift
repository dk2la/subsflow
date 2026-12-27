import SubsflowCore
import SwiftUI

/// The two ways to connect a Mailbox, as the owner chooses between them.
enum ConnectionKind: CaseIterable {
    case appPassword
    case composio

    var other: ConnectionKind { self == .appPassword ? .composio : .appPassword }

    var name: String {
        switch self {
        case .appPassword: "App password"
        case .composio: "Composio"
        }
    }

    var holder: String {
        switch self {
        case .appPassword: "Only your devices hold the access."
        case .composio: "Composio's servers hold the access."
        }
    }

    var needs: String {
        switch self {
        case .appPassword:
            "Needs 2-Step Verification and a password that you create in your Google account."
        case .composio:
            "Needs a free Composio account and its API key. Then you sign in with Google. By default this gives "
                + "Composio full access to the Mailbox, and emails pass through its servers, even when they're read on "
                + "your device."
        }
    }

    /// Makes a connection of this kind work again.
    var renewal: String {
        switch self {
        case .appPassword: "New app password…"
        case .composio: "Sign in again…"
        }
    }

    var switching: String {
        switch self {
        case .appPassword: "Switch to an app password…"
        case .composio: "Switch to Composio…"
        }
    }
}

extension ConnectedMailbox {
    var kind: ConnectionKind { connection.kind }
}

extension MailboxConnection {
    var kind: ConnectionKind {
        switch self {
        case .appPassword: .appPassword
        case .composio: .composio
        }
    }
}

enum AccessPages {
    static let appPasswords = URL(string: "https://myaccount.google.com/apppasswords")!
    /// The apps and services that Google lets into the account.
    static let googleConnections = URL(string: "https://myaccount.google.com/connections")!
    static let composio = URL(string: "https://dashboard.composio.dev")!
    static let openRouterKeys = URL(string: "https://openrouter.ai/keys")!
}

/// What each way needs and who holds the access, to choose from.
struct ConnectionChoice: View {
    @Binding var kind: ConnectionKind

    var body: some View {
        VStack(spacing: 8) {
            ForEach(ConnectionKind.allCases, id: \.self) { option in
                OptionCard(
                    title: option.name, detail: option.holder, explanation: option.needs, isSelected: kind == option
                ) { kind = option }
            }
        }
    }
}

/// What happens to the access through a connection that the owner stops using.
struct OldAccessNote: View {
    let connection: MailboxConnection

    var body: some View {
        switch connection {
        case .appPassword:
            VStack(alignment: .leading, spacing: 4) {
                NoteText(
                    text: "Subsflow forgets the app password on all your devices. Google still accepts it until you "
                        + "delete it in your Google account.")
                PageLink(title: "App passwords in your Google account", page: AccessPages.appPasswords)
            }
        case .composio:
            VStack(alignment: .leading, spacing: 4) {
                NoteText(
                    text: "Subsflow deletes the connection from Composio and has it ask Google to end the access. Other "
                        + "things you use Composio for with this Google account may stop too. You can check in your "
                        + "Google account whether Composio is gone.")
                PageLink(title: "Apps with access to your Google account", page: AccessPages.googleConnections)
            }
        }
    }
}

/// Tells about access that is no longer used but couldn't be given up.
struct LeftoverAccessNote: View {
    let leftover: LeftoverAccess
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Old access may remain")
                .textStyle(.small, .medium)
                .foregroundStyle(ThemeColor.warning)
            NoteText(text: leftover.explanation)
            switch leftover {
            case .composio:
                PageLink(title: "Your Composio project", page: AccessPages.composio)
                PageLink(title: "Apps with access to your Google account", page: AccessPages.googleConnections)
            case .appPassword:
                PageLink(title: "App passwords in your Google account", page: AccessPages.appPasswords)
            }
            Button("Dismiss", action: dismiss)
                .buttonStyle(.theme(.outline, size: .small))
                .padding(.top, 4)
        }
    }
}
