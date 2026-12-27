import Foundation

/// The visible text of an HTML email, one line per block. Links, images and styles are dropped, which also
/// removes tracking addresses and keeps the text short enough for the on-device model.
func htmlToText(_ html: String) -> String {
    var text = html
    text = text.replacing(pattern: #"<!--.*?-->|<(style|script|head|title)\b.*?</\1\s*>"#, with: " ")
    text = text.replacing(pattern: #"\s+"#, with: " ")
    text = text.replacing(pattern: #"</?(p|div|br|tr|table|ul|ol|li|h[1-6]|hr|section|article|blockquote)\b[^>]*>"#, with: "\n")
    text = text.replacing(pattern: #"</?[a-z!][^>]*>"#, with: " ")
    return tidy(decodeEntities(text))
}

/// Collapses spaces, and drops empty lines and the invisible characters that emails use as padding.
func tidy(_ text: String) -> String {
    let invisible: Set<UInt32> = [0x00AD, 0x034F, 0x200B, 0x200C, 0x200D, 0x2060, 0xFEFF]
    var visible = String.UnicodeScalarView()
    for scalar in text.unicodeScalars where !invisible.contains(scalar.value) { visible.append(scalar) }
    return String(visible).split(whereSeparator: \.isNewline)
        .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        .filter { !$0.isEmpty }
        .joined(separator: "\n")
}

private let entities: [String: String] = [
    "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "euro": "€", "pound": "£",
    "yen": "¥", "cent": "¢", "copy": "©", "reg": "®", "trade": "™", "ndash": "–", "mdash": "—", "hellip": "…",
    "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "bull": "•", "middot": "·", "times": "×",
    "zwnj": "", "shy": "", "eacute": "é", "egrave": "è", "agrave": "à", "ccedil": "ç", "auml": "ä", "ouml": "ö",
    "uuml": "ü", "szlig": "ß", "ntilde": "ñ", "Auml": "Ä", "Ouml": "Ö", "Uuml": "Ü",
]

private func decodeEntities(_ text: String) -> String {
    let regex = try! NSRegularExpression(pattern: "&(?:#([0-9]{1,7})|#[xX]([0-9a-fA-F]{1,6})|([A-Za-z]{2,8}));")
    var result = ""
    var position = text.startIndex
    for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
        guard let range = Range(match.range, in: text) else { continue }
        func group(_ index: Int) -> String? { Range(match.range(at: index), in: text).map { String(text[$0]) } }
        let code = group(1).flatMap { UInt32($0) } ?? group(2).flatMap { UInt32($0, radix: 16) }
        let decoded = code.flatMap(UnicodeScalar.init).map { String(Character($0)) } ?? group(3).flatMap { entities[$0] }
        result += text[position..<range.lowerBound] + (decoded ?? String(text[range]))
        position = range.upperBound
    }
    return result + text[position...]
}

extension String {
    fileprivate func replacing(pattern: String, with template: String) -> String {
        replacingOccurrences(of: "(?is)" + pattern, with: template, options: .regularExpression)
    }
}
