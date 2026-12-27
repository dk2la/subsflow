import SubsflowCore
import SwiftUI

/// Shows a Subscription over the window while the list keeps the keyboard.
struct PeekPanel: View {
    let subscription: Subscription

    var body: some View {
        SubscriptionDetailView(subscription: subscription, back: nil)
            .id(subscription.id)
            .background(ThemeColor.popover)
            .menuSurface()
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Peek")
    }
}
