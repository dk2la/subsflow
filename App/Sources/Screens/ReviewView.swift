import SubsflowCore
import SwiftUI

/// The review list: Findings waiting for the owner, and Receipts that couldn't be read.
struct ReviewView: View {
    let back: (() -> Void)?
    @Environment(Library.self) private var library
    @State private var confirming: Finding?

    private var scans: Scans { library.scans }

    var body: some View {
        ScreenLayout(screen: .review, back: back) {
        } content: {
            if let problem = library.problem { ProblemText(text: problem) }
            if scans.reviewCount == 0 {
                NoteText(
                    text: scans.mailboxes.isEmpty
                        ? "Nothing to review. Connect a Mailbox in Mailboxes to find Subscriptions in its Receipts."
                        : "Nothing to review.")
            }
            if !scans.findings.isEmpty {
                RowGroup(title: "Findings") {
                    ForEach(scans.findings) { finding in
                        ReviewRow(
                            title: finding.service, summary: summary(finding), mailbox: finding.mailbox,
                            date: finding.latest.date, link: finding.latest.link, confirm: { confirming = finding })
                    }
                }
            }
            if let notice = library.openRouter.notice { NoteText(text: notice) }
            if !scans.unreadable.isEmpty {
                RowGroup(title: "Receipts that couldn't be read") {
                    ForEach(scans.unreadable, id: \.link) { receipt in
                        VStack(alignment: .leading, spacing: 0) {
                            ReviewRow(
                                title: receipt.subject.isEmpty ? "No subject" : receipt.subject,
                                summary: "\(receipt.sender)\n\(receipt.reason)", mailbox: receipt.mailbox,
                                date: receipt.date, link: receipt.link, confirm: nil)
                            SendToOpenRouter(receipt: receipt)
                        }
                    }
                }
            }
        }
        .themeDialog(isPresented: confirming != nil) {
            if let finding = confirming {
                switch finding.kind {
                case .usageBased:
                    UsageBasedServiceDialog(
                        confirming: finding, save: { try await scans.confirm(finding.id, as: $0) },
                        close: { confirming = nil })
                case .subscription, .oneTime:
                    SubscriptionDialog(
                        confirming: finding,
                        draft: SubscriptionDraft(
                            confirming: scans.details(of: finding), category: .entertainment, today: library.today),
                        save: { try await scans.confirm(finding.id, as: $0, state: $1) },
                        close: { confirming = nil })
                }
            }
        }
    }

    private func summary(_ finding: Finding) -> String {
        let details = scans.details(of: finding)
        let price = details.price?.text
        if finding.kind == .usageBased {
            return ["Usage-based", price.map { "last \($0)" } ?? "amount not in the Receipt"].joined(separator: " · ")
        }
        return [
            details.state == .trial ? "Trial" : nil,
            price.map { details.state == .trial ? "then \($0)" : $0 } ?? "Price not in the Receipt",
            details.interval?.text ?? "Interval not in the Receipt",
        ].compactMap(\.self).joined(separator: " · ")
    }
}

private struct ReviewRow: View {
    let title: String
    let summary: String
    let mailbox: String
    let date: Date
    let link: URL
    /// Nil if there is nothing to confirm yet.
    let confirm: (() -> Void)?
    @Environment(\.openURL) private var openURL
    @Environment(\.isCompactLayout) private var isCompact

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .textStyle(.small, .medium)
                    .foregroundStyle(ThemeColor.foreground)
                    .lineLimit(2)
                Text(summary)
                    .textStyle(.extraSmall)
                    .monospacedDigit()
                    .foregroundStyle(ThemeColor.foreground)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(mailbox) · \(date.dayText)")
                    .textStyle(.extraSmall)
                    .foregroundStyle(ThemeColor.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button { openURL(link) } label: { Icon(.externalLink) }
                .buttonStyle(.theme(.ghostMuted, size: .iconSmall))
                .accessibilityLabel("Open the original email of \(title)")
                .help("Open the original email in Gmail")
            if let confirm {
                Button("Confirm…", action: confirm)
                    .buttonStyle(.theme(.outline, size: .small))
                    .accessibilityLabel("Confirm \(title)")
            }
        }
        .padding(.horizontal, isCompact ? 12 : 16)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
    }
}
