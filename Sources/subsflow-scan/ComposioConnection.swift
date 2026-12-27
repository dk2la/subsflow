import AppKit
import Foundation
import SubsflowAdapters
import SubsflowCore

/// Connects the Mailbox through Composio, opening Google's sign-in in the browser if it is needed.
func connectThroughComposio(address: String, key: Secret) async throws -> ComposioMailbox {
    let mailbox = try await ComposioSignIn(key: key).mailbox(for: address) { link in
        note("Sign in to Google as \(address) in the browser. If it doesn't open, use this link:\n\(link.absoluteString)")
        _ = await MainActor.run { NSWorkspace.shared.open(link) }
    }
    note("Connected through Composio. Gmail allows about 300 emails a minute this way, so a long time range takes a while.")
    return mailbox
}

/// On standard error, so that it stays out of saved results.
private func note(_ text: String) {
    FileHandle.standardError.write(Data((Output.clean(text.replacing("\n", with: " ")) + "\n").utf8))
}
