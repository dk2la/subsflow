import Foundation
import SubsflowCore

struct UsageError: LocalizedError {
    var errorDescription: String?
}

/// The command line. There is deliberately no option for a password or key: arguments end up in the shell history
/// and are visible to other processes.
struct Options {
    static let usage = """
        Finds Subscriptions and Usage-based Services in the Receipts of a Gmail Mailbox. Only reads email.

        Usage: subsflow-scan [--address <gmail address>] [--composio]
                             [--days <number> | --from <date> [--to <date>]] [--compare <OpenRouter model>]

          --address   The Gmail address. Asked for if left out.
          --composio  Sign in with Google through Composio instead of using an app password.
          --days      Scan the last so many days. The default is 30.
          --from      Scan from this day, as YYYY-MM-DD.
          --to        Up to and including this day. The default is today.
          --compare   Read every Receipt both on-device and with this OpenRouter model, written as
                      author/model, and show the results together. Emails that look like Receipts are sent to
                      OpenRouter, and its usage is charged to your key.

        The app password, and the OpenRouter API key for --compare, are asked for and not shown or saved.
        Create them at https://myaccount.google.com/apppasswords and https://openrouter.ai/keys

        With --composio, your Composio project API key is asked for in the same way instead of the app password.
        Composio's servers then hold the access to the Mailbox, and emails pass through them.
        """

    var address: String?
    var range = ScanRange.last(days: 30)
    var usesComposio = false
    /// The OpenRouter model to compare with, if any.
    var comparedModel: String?
    var wantsHelp = false

    init(_ arguments: [String]) throws {
        var values: [String: String] = [:]
        var rest = arguments[...]
        while let name = rest.popFirst() {
            if name == "--help" || name == "-h" {
                wantsHelp = true
                return
            }
            if name == "--composio" {
                usesComposio = true
                continue
            }
            guard ["--address", "--days", "--from", "--to", "--compare"].contains(name) else {
                // The argument isn't repeated, in case it is a password.
                throw UsageError(errorDescription: "Unknown argument. See --help.")
            }
            guard let value = rest.popFirst(), values.updateValue(value, forKey: name) == nil else {
                throw UsageError(errorDescription: "\(name) needs one value. See --help.")
            }
        }
        address = values["--address"]
        comparedModel = values["--compare"]
        range = try Self.range(days: values["--days"], from: values["--from"], to: values["--to"])
    }

    private static func range(days: String?, from: String?, to: String?) throws -> ScanRange {
        if let days {
            guard from == nil, to == nil else { throw UsageError(errorDescription: "Use --days or --from, not both.") }
            guard let count = Int(days), (1...36_500).contains(count) else {
                throw UsageError(errorDescription: "--days needs a number of days, such as 90.")
            }
            return .last(days: count)
        }
        guard let from else {
            guard to == nil else { throw UsageError(errorDescription: "--to needs --from.") }
            return .last(days: 30)
        }
        let start = try day(from)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: try to.map(day) ?? Date())!
        guard start < end else { throw UsageError(errorDescription: "--from must not be after --to.") }
        return .between(DateInterval(start: start, end: Calendar.current.startOfDay(for: end)))
    }

    private static func day(_ text: String) throws -> Date {
        let style = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
        guard let date = try? Date(text, strategy: style) else {
            throw UsageError(errorDescription: "Write dates as YYYY-MM-DD, such as 2026-01-31.")
        }
        return date
    }
}
