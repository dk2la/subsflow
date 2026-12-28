import Foundation

/// One response from the server: its text, with any literals taken out of line.
struct IMAPResponse {
    enum Piece {
        case text(Data)
        case literal(Data)
    }

    var pieces: [Piece]

    /// The response up to its first literal.
    var firstLine: String {
        guard case .text(let data)? = pieces.first else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Parses the response into values. Only call it for responses made of data, such as FETCH: status
    /// responses contain free text.
    func values() throws(IMAPParsingError) -> [IMAPValue] {
        var parser = IMAPParser(pieces)
        return try parser.values(depth: 0)
    }
}

enum IMAPValue {
    case atom(String)
    case string(Data)
    case list([IMAPValue])

    /// The text of an atom or string. Nil for a list.
    var text: String? {
        switch self {
        case .atom(let text): text
        case .string(let data): String(decoding: data, as: UTF8.self)
        case .list: nil
        }
    }

    var data: Data? {
        guard case .string(let data) = self else { return nil }
        return data
    }

    var list: [IMAPValue]? {
        guard case .list(let values) = self else { return nil }
        return values
    }
}

struct IMAPParsingError: Error {}

private struct IMAPParser {
    private enum Element {
        case byte(UInt8)
        case literal(Data)
    }

    private var elements: [Element] = []
    private var position = 0

    init(_ pieces: [IMAPResponse.Piece]) {
        for piece in pieces {
            switch piece {
            case .text(let data): elements += data.map(Element.byte)
            case .literal(let data): elements.append(.literal(data))
            }
        }
    }

    /// Values up to the end of the current list, or of the response at depth 0.
    mutating func values(depth: Int) throws(IMAPParsingError) -> [IMAPValue] {
        guard depth < 16 else { throw IMAPParsingError() }
        var values: [IMAPValue] = []
        while position < elements.count {
            switch elements[position] {
            case .literal(let data):
                position += 1
                values.append(.string(data))
            case .byte(UInt8(ascii: " ")):
                position += 1
            case .byte(UInt8(ascii: "(")):
                position += 1
                values.append(.list(try self.values(depth: depth + 1)))
            case .byte(UInt8(ascii: ")")):
                guard depth > 0 else { throw IMAPParsingError() }
                position += 1
                return values
            case .byte(UInt8(ascii: "\"")):
                position += 1
                values.append(.string(try quoted()))
            case .byte:
                values.append(.atom(atom()))
            }
        }
        guard depth == 0 else { throw IMAPParsingError() }
        return values
    }

    private mutating func quoted() throws(IMAPParsingError) -> Data {
        var data = Data()
        while position < elements.count, case .byte(var byte) = elements[position] {
            position += 1
            if byte == UInt8(ascii: "\"") { return data }
            if byte == UInt8(ascii: "\\") {
                guard position < elements.count, case .byte(let escaped) = elements[position] else { break }
                byte = escaped
                position += 1
            }
            data.append(byte)
        }
        throw IMAPParsingError()
    }

    /// An atom, in which brackets can hold spaces and parentheses, as in `BODY[HEADER.FIELDS (FROM)]`.
    private mutating func atom() -> String {
        var bytes: [UInt8] = []
        var isInBrackets = false
        while position < elements.count, case .byte(let byte) = elements[position] {
            if !isInBrackets, " ()".utf8.contains(byte) { break }
            if byte == UInt8(ascii: "[") { isInBrackets = true }
            if byte == UInt8(ascii: "]") { isInBrackets = false }
            bytes.append(byte)
            position += 1
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}
