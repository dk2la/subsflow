import Foundation
import SubsflowCore

enum Output {
    static func text(findings: [Finding], unreadable: [UnreadableReceipt]) -> String {
        var lines: [String] = []
        for (title, kind) in [("Subscriptions", ReceiptItem.Kind.subscription), ("Usage-based Services", .usageBased)] {
            let matching = findings.filter { $0.kind == kind }
            lines.append("\(title): \(matching.count)")
            for finding in matching {
                lines.append("  \(clean(finding.service))")
                lines += finding.receipts.map { "    " + details(of: $0) }
            }
            lines.append("")
        }
        lines.append("Could not read: \(unreadable.count)")
        for receipt in unreadable {
            lines.append("  \(day(receipt.date))  \(clean(receipt.sender)): \(clean(receipt.subject))")
            lines.append("    \(clean(receipt.reason)) \(receipt.link.absoluteString)")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func summary(_ report: ScanReport) -> String {
        """
        Emails in the time range: \(report.emails)
        Didn't look like Receipts: \(report.rejected.count)
        Turned out not to be Receipts: \(report.notReceipts.count)
        One-time payments ignored: \(report.oneTimePayments)
        """
    }

    private static func details(of receipt: Receipt) -> String {
        let item = receipt.item
        var parts = [day(receipt.date)]
        parts.append(item.price.map { "\($0.amount) \(clean($0.currency))" } ?? "no price")
        if let renewal = item.renewal {
            parts.append("every \(renewal.count == 1 ? "" : "\(renewal.count) ")\(renewal.unit.rawValue)\(renewal.count == 1 ? "" : "s")")
        } else if item.kind == .subscription {
            parts.append("no renewal interval")
        }
        if item.isTrial { parts.append("Trial") }
        parts.append(receipt.link.absoluteString)
        return parts.joined(separator: "  ")
    }

    private static func day(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
    }

    /// Emails are written by strangers: without control characters they can't steer the terminal.
    static func clean(_ text: String) -> String {
        String(
            String.UnicodeScalarView(
                text.unicodeScalars.filter { ![.control, .format, .lineSeparator].contains($0.properties.generalCategory) }))
    }
}
