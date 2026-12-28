import Foundation

enum CSVCell {
    /// Anything that could come from outside, such as a name from an email. It can't act as a formula.
    case text(String)
    /// Written as it is, so that a negative amount stays a number.
    case number(String)
}

/// A CSV file as RFC 4180 describes it. It starts with a byte order mark, without which Excel misreads letters
/// outside the Latin alphabet.
func csv(header: [String], rows: [[CSVCell]]) -> Data {
    let lines = ([header.map(CSVCell.text)] + rows).map { $0.map(\.written).joined(separator: ",") + "\r\n" }
    return Data(("\u{FEFF}" + lines.joined()).utf8)
}

extension CSVCell {
    fileprivate var written: String {
        switch self {
        case .number(let text): text
        case .text(let text): quoted(withoutFormulas(onOneLine(text)))
        }
    }
}

private func quoted(_ text: String) -> String {
    // Scalars, because a quote followed by a combining mark is a different character.
    guard text.unicodeScalars.contains(where: { ",;\"".unicodeScalars.contains($0) }) else { return text }
    return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"", options: .literal) + "\""
}

/// Line breaks and tabs become spaces, because some spreadsheet apps start a new cell there even inside quotes.
private func onOneLine(_ text: String) -> String {
    text.unicodeScalars.split(whereSeparator: \.breaksLine).map(String.init).joined(separator: " ")
}

/// Puts an apostrophe before text that a spreadsheet app would run as a formula. Where the decimal sign is a comma,
/// those apps start a new cell at each semicolon, so the text after one is checked too.
private func withoutFormulas(_ text: String) -> String {
    text.unicodeScalars.split(separator: ";", omittingEmptySubsequences: false).map { part in
        let first = part.first { !$0.properties.isWhitespace && !$0.isFormat }
        return (first.map(formulaStarts.contains) == true ? "'" : "") + String(part)
    }.joined(separator: ";")
}

/// Including the full-width forms, which some apps treat the same.
private let formulaStarts = Set("=+-@＝＋－＠".unicodeScalars)

extension Unicode.Scalar {
    /// Invisible, such as a zero-width space. Emoji and some scripts need these.
    fileprivate var isFormat: Bool { properties.generalCategory == .format }

    fileprivate var breaksLine: Bool {
        [.control, .lineSeparator, .paragraphSeparator].contains(properties.generalCategory)
    }
}
