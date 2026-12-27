import SubsflowCore
import SwiftUI

/// The review list: Findings waiting for the owner, and Receipts that couldn't be read.
struct ReviewView: View {
    let back: (() -> Void)?
    @Environment(Library.self) private var library
    @State private var confirming: Finding?
    @State private var fillingIn: UnreadableReceipt?
    /// Why the last dismissal failed.
    @State private var problem: String?

    private var scans: Scans { library.scans }

    var body: some View {
        ScreenLayout(screen: .review, back: back) {
        } content: {
            if let problem = problem ?? library.problem { ProblemText(text: problem) }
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
                            confirm: { confirming = finding }, dismiss: { dismiss { try await scans.dismiss(finding) } })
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
                                date: receipt.date, link: receipt.link, confirmTitle: "Fill in…",
                                confirm: { fillingIn = receipt },
                                dismiss: { dismiss { try await scans.dismiss(receipt) } })
                            SendToOpenRouter(receipt: receipt)
                        }
                    }
                }
            }
        }
        .themeDialog(isPresented: confirming != nil || fillingIn != nil) {
            if let finding = confirming {
                SubscriptionDialog(
                    confirming: finding,
                    draft: SubscriptionDraft(
                        confirming: scans.details(of: finding), kind: finding.kind, today: library.today),
                    save: { try await scans.confirm(finding.id, as: $0, state: $1) },
                    saveUsage: { try await scans.confirm(finding.id, as: $0, amount: $1) },
                    close: { confirming = nil })
            } else if let receipt = fillingIn {
                SubscriptionDialog(
                    fillingIn: receipt,
                    draft: SubscriptionDraft(
                        confirming: scans.details(of: receipt), kind: .subscription, today: library.today),
                    save: { try await scans.confirm(receipt, as: $0, state: $1) },
                    saveUsage: { details, amount in
                        // The dialog asks for the amount, because nothing was read.
                        guard let amount else { return }
                        try await scans.confirm(receipt, as: details, amount: amount)
                    },
                    close: { fillingIn = nil })
            }
        }
    }

    private func dismiss(_ work: @escaping () async throws -> Void) {
        Task {
            do {
                try await work()
                problem = nil
            } catch {
                problem = error.localizedDescription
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
    var confirmTitle = "Confirm…"
    let confirm: () -> Void
    let dismiss: () -> Void
    @Environment(\.openURL) private var openURL
    @Environment(\.isCompactLayout) private var isCompact

    var body: some View {
        // The text needs the whole width of a phone, so the controls go below it there.
        let layout =
            isCompact
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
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
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            controls
                .frame(maxWidth: isCompact ? .infinity : nil, alignment: .trailing)
        }
        .padding(.horizontal, isCompact ? 12 : 16)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
    }

    private var controls: some View {
        HStack(spacing: 8) {
            Button { openURL(link) } label: { Icon(.externalLink) }
                .buttonStyle(.theme(.ghostMuted, size: .iconSmall))
                .accessibilityLabel("Open the original email of \(title)")
                .help("Open the original email in Gmail")
            Button(action: dismiss) { Icon(.close) }
                .buttonStyle(.theme(.ghostMuted, size: .iconSmall))
                .accessibilityLabel("Dismiss \(title)")
                .help("Dismiss")
            Button(confirmTitle, action: confirm)
                .buttonStyle(.theme(.outline, size: .small))
                .accessibilityLabel("\(confirmTitle) \(title)")
        }
    }
}
