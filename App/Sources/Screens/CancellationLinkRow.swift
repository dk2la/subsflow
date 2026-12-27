import SubsflowCore
import SwiftUI

/// The provider's cancellation page inside a `RowGroup`. Opening it changes nothing in the app.
struct CancellationLinkRow: View {
    let page: WebLink
    let open: () -> Void
    @Environment(\.isCompactLayout) private var isCompact

    var body: some View {
        HStack(spacing: 12) {
            Text("Cancellation link")
                .textStyle(.small)
                .foregroundStyle(ThemeColor.mutedForeground)
                .fixedSize()
            Spacer(minLength: 0)
            Text(page.url.host() ?? page.text)
                .textStyle(.small, .medium)
                .foregroundStyle(ThemeColor.foreground)
                .lineLimit(1)
                .truncationMode(.middle)
            Button("Open", action: open)
                .buttonStyle(.theme(.outline, size: .small))
                .fixedSize()
                .accessibilityLabel("Open cancellation page")
        }
        .padding(.horizontal, isCompact ? 12 : 16)
        .padding(.vertical, 8)
    }
}
