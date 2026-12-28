import Foundation
import SubsflowCore

/// What two readers made of the same emails. Holds no email text.
struct Comparison {
    enum Problem {
        case notReady(String)
        case stopped(String)

        var reason: String {
            switch self {
            case .notReady(let reason), .stopped(let reason): reason
            }
        }
    }

    enum Result {
        case read(ReadingResult)
        case failed(String)
        /// The reader wasn't ready, or had stopped working.
        case notAsked
    }

    struct Row {
        var email: EmailHeader
        /// In the order of the names.
        var results: [Result]
    }

    var names: [String]
    var problems: [Problem?]
    var rows: [Row]

    var warnings: [String] {
        zip(names, problems).compactMap { name, problem in
            switch problem {
            case .notReady(let reason): "WARNING: \(name) was not ready, so there is nothing to compare: \(reason)"
            case .stopped(let reason): "WARNING: \(name) stopped working during the Scan: \(reason)"
            case nil: nil
            }
        }
    }

    /// - Parameter rejected: the emails the filter rejected, or nil if the Scan stopped before it was done.
    func text(mailbox: String, rejected: [EmailHeader]?) -> String {
        var different: [String] = []
        var unread: [String] = []
        var same: [String] = []
        for row in rows {
            var lines = ["  " + Self.heading(row.email), "    " + EmailReference(mailbox, row.email.id).link.absoluteString]
            for (name, result) in zip(names, row.results) { lines += block(name, result) }
            switch row.differences {
            case nil: unread += lines
            case []?: same += lines
            case let differences?:
                different += lines + ["    Differs in: \(differences.joined(separator: ", "))"]
            }
        }
        func count(_ matches: ([String]?) -> Bool) -> Int { rows.count { matches($0.differences) } }

        var lines = warnings.map(Output.clean)
        if !lines.isEmpty { lines.append("") }
        lines += ["Different: \(count { $0?.isEmpty == false })"] + different + [""]
        lines += ["Not read by at least one: \(count { $0 == nil })"] + unread + [""]
        lines += ["Same: \(count { $0?.isEmpty == true })"] + same + [""]
        if let rejected {
            lines.append("Rejected by the filter: \(rejected.count)")
            lines += rejected.map { "  " + Self.heading($0) }
        } else {
            lines.append("Rejected by the filter: unknown, because the Scan stopped early")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func heading(_ email: EmailHeader) -> String {
        "\(day(email.date, .current))  \(Output.clean(email.sender)): \(Output.clean(email.subject))"
    }

    /// The reader's name with one line for each item, aligned with the other reader's.
    private func block(_ name: String, _ result: Result) -> [String] {
        let texts: [String]
        switch result {
        case .read(.items([])): texts = ["not a Receipt"]
        case .read(.items(let items)): texts = items.map(Self.details)
        case .read(.couldNotRead(let reason)), .read(.readerFailed(let reason)): texts = ["COULD NOT READ: \(Output.clean(reason))"]
        case .failed(let reason): texts = ["FAILED: \(Output.clean(reason))"]
        case .notAsked: texts = ["not asked, see the warning at the top"]
        }
        let width = names.map(\.count).max() ?? 0
        return texts.enumerated().map { index, text in
            "    " + (index == 0 ? name : "").padding(toLength: width + 2, withPad: " ", startingAt: 0) + text
        }
    }

    private static func details(of item: ReceiptItem) -> String {
        // The name comes from a model that saw the email, so a long one could be a piece of it.
        let name = Output.clean(item.service)
        var parts = [name.count > 60 ? name.prefix(60) + "…" : name]
        switch item.kind {
        case .subscription: parts.append("Subscription")
        case .usageBased: parts.append("Usage-based Service")
        case .oneTime: parts.append("one-time payment")
        }
        parts.append(item.price.map { "\($0.amount) \(Output.clean($0.currency))" } ?? "no price")
        if item.kind == .subscription {
            parts.append(item.renewal.map { "every \($0.count) \($0.unit.rawValue)" } ?? "no renewal interval")
        }
        if item.isTrial { parts.append("Trial") }
        if let date = item.date { parts.append("on " + day(date, .gmt)) }
        return parts.joined(separator: " | ")
    }

    fileprivate static func day(_ date: Date, _ timeZone: TimeZone) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day())
    }
}

extension Comparison.Row {
    /// Names of the details that differ, or nil if there aren't two results to compare.
    var differences: [String]? {
        guard results.count == 2, case .read(.items(let first)) = results[0], case .read(.items(let second)) = results[1]
        else { return nil }
        guard first.isEmpty == second.isEmpty else { return ["whether it is a Receipt"] }

        var found = Set<String>()
        for (a, b) in Self.pairs(first, second) {
            if !a.isSameService(as: b) { found.insert("service") }
            if a.kind != b.kind { found.insert("kind") }
            if a.price != b.price { found.insert("price") }
            if a.renewal != b.renewal { found.insert("renewal") }
            if a.isTrial != b.isTrial { found.insert("Trial") }
            // Without a date, the core uses that of the email.
            let days = [a, b].map { Comparison.day($0.date ?? email.date, .gmt) }
            if days[0] != days[1] { found.insert("date") }
        }
        if first.count != second.count { found.insert("number of items") }
        return ["number of items", "service", "kind", "price", "renewal", "Trial", "date"].filter(found.contains)
    }

    /// Matches items whatever their order: the same service and kind first, then the same service, then
    /// whatever is left.
    private static func pairs(_ first: [ReceiptItem], _ second: [ReceiptItem]) -> [(ReceiptItem, ReceiptItem)] {
        var first = first
        var second = second
        var pairs: [(ReceiptItem, ReceiptItem)] = []
        let rules: [(ReceiptItem, ReceiptItem) -> Bool] = [
            { $0 == $1 }, { $0.isSameService(as: $1) && $0.kind == $1.kind }, { $0.isSameService(as: $1) }, { _, _ in true },
        ]
        for matches in rules {
            first.removeAll { item in
                guard let index = second.firstIndex(where: { matches(item, $0) }) else { return false }
                pairs.append((item, second.remove(at: index)))
                return true
            }
        }
        return pairs
    }
}
