import SubsflowCore
import SwiftUI

/// The review list: Findings waiting for the owner, and Receipts that couldn't be read.
struct ReviewView: View {
    let back: (() -> Void)?
    @Environment(Library.self) private var library
    @Environment(Workspace.self) private var workspace

    private var scans: Scans { library.scans }

    var body: some View {
        ScrollViewReader { scroll in
            screen
                .onChange(of: workspace.focusedEntry) { _, entry in if let entry { scroll.scrollTo(entry) } }
        }
        .onChange(of: workspace.reviewRows) { old, _ in workspace.reviewRowsChanged(from: old) }
    }

    private var screen: some View {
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
                            date: finding.latest.date, link: finding.latest.link,
                            isFocused: workspace.focusedEntry == finding.reviewID,
                            confirm: { workspace.confirm(finding) })
                            .id(finding.reviewID)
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
                                date: receipt.date, link: receipt.link,
                                isFocused: workspace.focusedEntry == receipt.reviewID, confirm: nil)
                            SendToOpenRouter(receipt: receipt)
                        }
                        .id(receipt.reviewID)
                    }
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
    /// Whether the keyboard is on this row.
    let isFocused: Bool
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
        .overlay {
            if isFocused {
                RoundedRectangle(cornerRadius: Radius.medium).strokeBorder(ThemeColor.primary.opacity(0.7)).padding(3)
            }
        }
    }
}
