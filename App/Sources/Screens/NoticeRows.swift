import SubsflowCore
import SwiftUI

/// What Receipts showed about a Subscription that the owner should see. Nothing if there is no such thing.
struct NoticeRows: View {
    let notices: [Notice]
    let markSeen: (Notice.ID) -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        if !notices.isEmpty {
            RowGroup(title: "Notices") {
                ForEach(notices) { notice in
                    SettingRow(title: notice.kind.text, detail: notice.detail) {
                        HStack(spacing: 8) {
                            Button { openURL(notice.link) } label: { Icon(.externalLink) }
                                .buttonStyle(.theme(.ghostMuted, size: .iconSmall))
                                .accessibilityLabel("Open the Receipt of \(notice.day.text)")
                                .help("Open the Receipt in Gmail")
                            Button("Got it") { markSeen(notice.id) }
                                .buttonStyle(.theme(.outline, size: .small))
                                .accessibilityLabel("Got it: \(notice.kind.text)")
                        }
                        .fixedSize()
                    }
                }
            }
        }
    }
}

extension Notice {
    fileprivate var detail: String {
        switch kind {
        case .priceChange: "Since the Receipt of \(day.text)."
        case .chargeAfterCancelling:
            "On \(day.text). Check with the provider, or mark it as Active if you still use it."
        case .trialAfterEnding: "In the Receipt of \(day.text). Mark it as a Trial if you started it again."
        }
    }
}

extension Notice.Kind {
    fileprivate var text: String {
        switch self {
        case .priceChange(let from, let to):
            // The interval only matters if it changed as well.
            from.interval == to.interval
                ? "Price changed from \(from.price.text) to \(to.price.text)"
                : "Price changed from \(from.text) to \(to.text)"
        case .chargeAfterCancelling(let amount): "Charged \(amount.text) after you cancelled"
        case .trialAfterEnding: "A new Trial started after it Ended"
        }
    }

    /// For a row in the list.
    var shortText: String {
        switch self {
        case .priceChange: "Price changed"
        case .chargeAfterCancelling: "Charged again"
        case .trialAfterEnding: "New Trial"
        }
    }
}

extension Notice.Terms {
    fileprivate var text: String { "\(price.text) \(interval.text.lowercased())" }
}
