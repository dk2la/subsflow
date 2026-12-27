import Darwin
import Foundation
import SubsflowAdapters
import SubsflowCore

/// Scans one Mailbox and prints what it finds. Everything is kept in memory and forgotten at the end.
@main
struct ScanTool {
    static func main() async {
        do {
            let options = try Options(Array(CommandLine.arguments.dropFirst()))
            if options.wantsHelp {
                print(Options.usage)
            } else {
                try await scan(options)
            }
        } catch {
            fail(error)
        }
    }

    private static func scan(_ options: Options) async throws {
        let reader = OnDeviceReceiptReader()
        // Checked first so that nobody types a password for nothing.
        try await reader.checkReady()

        let address = try options.address ?? ask("Gmail address: ", isSecret: false)
        let mailbox: any Mailbox
        var close: () async -> Void = {}
        if options.usesComposio {
            let key = ComposioKey(try ask("Composio API key (not shown): ", isSecret: true))
            mailbox = try await connectThroughComposio(address: address, key: key)
        } else {
            let password = AppPassword(try ask("App password (not shown): ", isSecret: true))
            let gmail = IMAPMailbox(address: address, password: password)
            mailbox = gmail
            close = { await gmail.close() }
        }
        let core = Subsflow(reader: reader, storage: InMemoryStorage())

        let result: Result<ScanReport, any Error>
        do {
            result = .success(try await core.scan(mailbox, options.range, onProgress: showProgress))
        } catch {
            result = .failure(error)
        }
        await close()
        clearProgress()

        // If the Scan stopped half-way, what it had read by then is still worth showing.
        print(Output.text(findings: try await core.findings(), unreadable: try await core.unreadableReceipts()))
        print(Output.summary(try result.get()))
    }

    private static func fail(_ error: any Error) -> Never {
        FileHandle.standardError.write(Data("Error: \(Output.clean(error.localizedDescription))\n".utf8))
        exit(1)
    }

    /// Reads an answer from the terminal itself, never from a pipe or argument.
    private static func ask(_ question: String, isSecret: Bool) throws -> String {
        var buffer = [CChar](repeating: 0, count: 1024)
        defer { memset_s(&buffer, buffer.count, 0, buffer.count) }
        let flags = RPP_REQUIRE_TTY | (isSecret ? RPP_ECHO_OFF : RPP_ECHO_ON)
        guard readpassphrase(question, &buffer, buffer.count, flags) != nil else {
            throw UsageError(errorDescription: "Run this in a terminal, so that it can ask for the password or API key.")
        }
        let answer = String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answer.isEmpty else { throw UsageError(errorDescription: "Nothing was entered.") }
        return answer
    }

    // MARK: Progress, on standard error so that it stays out of saved results

    @Sendable private static func showProgress(_ progress: ScanProgress) {
        guard isatty(STDERR_FILENO) == 1 else { return }
        FileHandle.standardError.write(Data("\r\u{1B}[KScanning: \(progress.done) of \(progress.total) emails".utf8))
    }

    private static func clearProgress() {
        guard isatty(STDERR_FILENO) == 1 else { return }
        FileHandle.standardError.write(Data("\r\u{1B}[K".utf8))
    }
}
