import SubsflowCore
import SwiftUI

/// Asks whether the owner already cancelled with the provider, because the app can't do that for them.
struct CancelledDialog: View {
    let subscriptions: [Subscription]
    let record: () -> Void
    let close: () -> Void

    var body: some View {
        ThemeDialog(
            title: "Did you cancel \(name)?",
            message: "Subsflow doesn't contact the provider. It only records that you cancelled there.",
            actions: [
                DialogAction(title: "Not yet", perform: close),
                DialogAction(title: only == nil ? "Yes, I cancelled them" : "Yes, I cancelled it", variant: .primary) {
                    close()
                    record()
                },
            ],
            close: close
        ) {
            Text(consequence + "You can edit that date afterwards.")
                .textStyle(.small)
                .foregroundStyle(ThemeColor.foreground)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Nil if there are several.
    private var only: SubscriptionDetails? { subscriptions.count == 1 ? subscriptions[0].details : nil }

    private var name: String { only?.name ?? "these \(subscriptions.count) Subscriptions" }

    private var consequence: String {
        only.map { "It stays usable until \($0.renewal.next.text), then becomes Ended. " }
            ?? "Each stays usable until its next renewal date, then becomes Ended. "
    }
}
