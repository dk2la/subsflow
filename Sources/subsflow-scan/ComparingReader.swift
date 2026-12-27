import SubsflowCore

/// Gives every email to two readers and remembers what each made of it, so that one Scan feeds both.
///
/// The core only sees one answer: the first reader's, or the second's if the first has none.
actor ComparingReader: ReceiptReader {
    typealias Named = (name: String, reader: any ReceiptReader)

    private let readers: [Named]
    /// Why a reader isn't used, by its position.
    private var problems: [Comparison.Problem?] = [nil, nil]
    private var failuresInARow = [0, 0]
    private var rows: [Comparison.Row] = []

    init(_ first: Named, _ second: Named) { readers = [first, second] }

    var comparison: Comparison { Comparison(names: readers.map(\.name), problems: problems, rows: rows) }

    /// Ready if at least one reader is. The comparison says when the other isn't.
    func checkReady() async throws {
        for index in readers.indices {
            do {
                try await readers[index].reader.checkReady()
                problems[index] = nil
            } catch let error as ReceiptReaderError {
                problems[index] = .notReady(error.localizedDescription)
            }
            failuresInARow[index] = 0
        }
        try stopIfNoneIsLeft()
    }

    func read(_ email: Email) async throws -> ReadingResult {
        async let first = result(of: 0, for: email)
        async let second = result(of: 1, for: email)
        let results = try await [first, second]

        for (index, result) in results.enumerated() {
            guard case .failed(let reason) = result else {
                failuresInARow[index] = 0
                continue
            }
            // A single failure can be a hiccup.
            failuresInARow[index] += 1
            if failuresInARow[index] == 3 { problems[index] = .stopped(reason) }
        }
        rows.append(Comparison.Row(email: email.header, results: results))
        try stopIfNoneIsLeft()

        for case .read(let result) in results { return result }
        return .couldNotRead(reason: "Neither reader was available.")
    }

    private func result(of index: Int, for email: Email) async throws -> Comparison.Result {
        guard problems[index] == nil else { return .notAsked }
        do {
            return .read(try await readers[index].reader.read(email))
        } catch let error as ReceiptReaderError {
            return .failed(error.localizedDescription)
        }
    }

    private func stopIfNoneIsLeft() throws {
        let reasons = zip(readers, problems).compactMap { reader, problem in
            problem.map { "\(reader.name): \($0.reason)" }
        }
        if reasons.count == readers.count {
            throw ReceiptReaderError.notReady(reasons.joined(separator: " "))
        }
    }
}
