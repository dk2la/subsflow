import CoreFoundation
import Foundation

/// An email's source, reduced to its headers and readable text. It copes with malformed and cut-off emails.
struct MIMEMessage {
    /// How much of an email's source to read: enough for the text of any Receipt. Attachments, which come
    /// after it, are cut off. Every Mailbox uses it, so that both connections give the same text.
    static let maximumBytes = 1_000_000

    private static let maximumDepth = 10

    private var headers: [String: String] = [:]
    private var body: Data
    private let depth: Int

    init(_ source: Data) { self.init(source, depth: 0) }

    private init(_ source: Data, depth: Int) {
        self.depth = depth
        var rest = source[...]
        var lines: [String] = []
        while !rest.isEmpty {
            let line = Self.takeLine(from: &rest)
            if line.isEmpty { break }
            let text = String(data: line, encoding: .utf8) ?? String(data: line, encoding: .isoLatin1) ?? ""
            if let first = text.first, first == " " || first == "\t", !lines.isEmpty {
                lines[lines.count - 1] += " " + text.trimmingCharacters(in: .whitespaces)
            } else {
                lines.append(text)
            }
        }
        body = Data(rest)
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].lowercased()
            if headers[name] == nil {
                headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
        }
    }

    /// A header with its encoded words decoded, by its lowercase name.
    func header(_ name: String) -> String? { headers[name].map(Self.decodeWords) }

    /// The text a person would see, one line per block, without markup. HTML is preferred because the plain
    /// version of a Receipt is often missing or incomplete. Attachments are left out.
    var readableText: String {
        var html: [String] = []
        var plain: [String] = []
        collect(html: &html, plain: &plain)
        let fromHTML = html.map(htmlToText).filter { !$0.isEmpty }.joined(separator: "\n")
        return fromHTML.isEmpty ? tidy(plain.joined(separator: "\n")) : fromHTML
    }

    private func collect(html: inout [String], plain: inout [String]) {
        if headers["content-disposition"]?.lowercased().hasPrefix("attachment") == true { return }
        let contentType = headers["content-type"] ?? "text/plain"
        let type = contentType.prefix { $0 != ";" }.trimmingCharacters(in: .whitespaces).lowercased()
        if type.hasPrefix("multipart/") {
            guard depth < Self.maximumDepth, let boundary = Self.parameter("boundary", of: contentType) else { return }
            for part in parts(boundary: boundary) {
                MIMEMessage(part, depth: depth + 1).collect(html: &html, plain: &plain)
            }
        } else if type == "text/html" || type == "text/plain" {
            let text = Self.string(decodedBody, charset: Self.parameter("charset", of: contentType))
            if type == "text/html" { html.append(text) } else { plain.append(text) }
        }
    }

    // MARK: Structure

    private static func takeLine(from data: inout Data) -> Data {
        guard let end = data.firstIndex(of: 0x0A) else {
            defer { data = Data() }
            return Data(data)
        }
        var line = data[..<end]
        data = data[data.index(after: end)...]
        if line.last == 0x0D { line = line.dropLast() }
        return Data(line)
    }

    private func parts(boundary: String) -> [Data] {
        let marker = Data("--\(boundary)".utf8)
        var parts: [Data] = []
        var current: Data?
        var rest = body[...]
        while !rest.isEmpty {
            let line = Self.takeLine(from: &rest)
            if line.starts(with: marker) {
                let ending = String(decoding: line.dropFirst(marker.count), as: UTF8.self)
                    .trimmingCharacters(in: .whitespaces)
                if ending.isEmpty || ending == "--" {
                    if let current { parts.append(current) }
                    if ending == "--" { return parts }
                    current = Data()
                    continue
                }
            }
            current?.append(line)
            current?.append(contentsOf: [0x0D, 0x0A])
        }
        if let current { parts.append(current) }
        return parts
    }

    /// A parameter such as `charset` in `text/html; charset="utf-8"`.
    private static func parameter(_ name: String, of header: String) -> String? {
        let pattern = #";\s*\#(name)\s*=\s*(?:"([^"]+)"|([^\s;"]+))"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
            let match = regex.firstMatch(in: header, range: NSRange(header.startIndex..., in: header)),
            let range = Range(match.range(at: 1), in: header) ?? Range(match.range(at: 2), in: header)
        else { return nil }
        return String(header[range])
    }

    // MARK: Encodings

    private var decodedBody: Data {
        switch headers["content-transfer-encoding"]?.lowercased() {
        case "base64": Self.base64(body)
        case "quoted-printable": Self.quotedPrintable(body)
        default: body
        }
    }

    private static func base64(_ data: Data) -> Data {
        // A cut-off email can end in the middle of a group of four.
        let digits = data.filter {
            (0x30...0x39).contains($0) || (0x41...0x5A).contains($0) || (0x61...0x7A).contains($0) || $0 == 0x2B
                || $0 == 0x2F
        }
        let usable = digits.count % 4 == 1 ? digits.dropLast() : digits[...]
        let padding = Data(repeating: 0x3D, count: (4 - usable.count % 4) % 4)
        return Data(base64Encoded: usable + padding) ?? Data()
    }

    private static func quotedPrintable(_ data: Data) -> Data {
        let bytes = [UInt8](data)
        var result = Data(capacity: bytes.count)
        var index = 0
        while index < bytes.count {
            guard bytes[index] == UInt8(ascii: "=") else {
                result.append(bytes[index])
                index += 1
                continue
            }
            if index + 2 < bytes.count, bytes[index + 1] == 0x0D, bytes[index + 2] == 0x0A {
                index += 3
            } else if index + 1 < bytes.count, bytes[index + 1] == 0x0A {
                index += 2
            } else if index + 2 < bytes.count, let high = hexDigit(bytes[index + 1]), let low = hexDigit(bytes[index + 2]) {
                result.append(high << 4 | low)
                index += 3
            } else {
                result.append(bytes[index])
                index += 1
            }
        }
        return result
    }

    private static func hexDigit(_ byte: UInt8) -> UInt8? {
        Character(UnicodeScalar(byte)).hexDigitValue.map(UInt8.init)
    }

    private static func string(_ data: Data, charset: String?) -> String {
        if let charset {
            let encoding = CFStringConvertIANACharSetNameToEncoding(charset as CFString)
            if encoding != kCFStringEncodingInvalidId {
                let native = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(encoding))
                if native != .utf8, let text = String(data: data, encoding: native) { return text }
            }
        }
        // Replaces invalid bytes, such as a character cut in half at the end.
        return String(decoding: data, as: UTF8.self)
    }

    /// Decodes words such as `=?UTF-8?B?0KfQtdC6?=`. Neighbouring words are joined before decoding, because
    /// some senders split them in the middle of a character.
    private static func decodeWords(_ text: String) -> String {
        let regex = try! NSRegularExpression(pattern: #"=\?([^?\s]+)\?([BbQq])\?([^?\s]*)\?="#)
        var result = ""
        var pending: (charset: String, data: Data)?
        var position = text.startIndex
        func flush() {
            if let word = pending { result += string(word.data, charset: word.charset) }
            pending = nil
        }
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text), let charset = Range(match.range(at: 1), in: text),
                let encoding = Range(match.range(at: 2), in: text), let content = Range(match.range(at: 3), in: text)
            else { continue }
            let between = text[position..<range.lowerBound]
            if pending == nil || !between.allSatisfy(\.isWhitespace) {
                flush()
                result += between
            }
            let raw = Data(text[content].utf8)
            let data =
                text[encoding].uppercased() == "B"
                ? base64(raw) : quotedPrintable(Data(raw.map { $0 == UInt8(ascii: "_") ? 0x20 : $0 }))
            let name = text[charset].lowercased()
            if pending?.charset == name {
                pending?.data.append(data)
            } else {
                flush()
                pending = (name, data)
            }
            position = range.upperBound
        }
        flush()
        return result + text[position...]
    }
}
