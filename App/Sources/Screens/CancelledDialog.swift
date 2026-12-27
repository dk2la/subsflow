import SubsflowCore
import SwiftUI

/// Asks whether the owner already cancelled with the provider, because the app can't do that for them.
struct CancelledDialog: View {
    let subscription: Subscription
    let record: () -> Void
    let close: () -> Void

    var body: some View {
        ThemeDialog(
            title: "Did you cancel \(subscription.details.name)?",
            message: "Subsflow doesn't contact the provider. It only records that you cancelled there.",
            actions: [
                DialogAction(title: "Not yet", perform: close),
                DialogAction(title: "Yes, I cancelled it", variant: .primary) {
                    record()
                    close()
                },
            ],
            close: close
        ) {
            Text(
                "It stays usable until \(subscription.details.renewal.next.text), then becomes Ended. "
                    + "You can edit that date afterwards."
            )
            .textStyle(.small)
            .foregroundStyle(ThemeColor.foreground)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}
