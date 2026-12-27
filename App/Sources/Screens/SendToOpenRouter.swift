import SubsflowCore
import SwiftUI

/// The part of an unreadable Receipt's row that sends it to OpenRouter, and says why that failed.
struct SendToOpenRouter: View {
    let receipt: UnreadableReceipt
    @Environment(Library.self) private var library
    @Environment(\.isCompactLayout) private var isCompact

    var body: some View {
        let isSending = library.openRouter.sending.contains(receipt.link)
        VStack(alignment: .leading, spacing: 8) {
            if let problem = library.openRouter.sendingProblems[receipt.link] { ProblemText(text: problem) }
            Button(isSending ? "Sending…" : "Send to OpenRouter") { library.openRouter.send(receipt) }
                .buttonStyle(.theme(.outline, size: .small))
                .disabled(isSending)
                .accessibilityLabel("Send \(receipt.subject) to OpenRouter")
                .help("Sends only this email")
        }
        .padding(.horizontal, isCompact ? 12 : 16)
        .padding(.bottom, 12)
    }
}
