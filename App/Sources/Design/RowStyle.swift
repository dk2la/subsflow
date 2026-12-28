import SwiftUI

extension View {
    /// The space around the content of a row in a `RowGroup`.
    func rowPadding(vertical: CGFloat = 12) -> some View { modifier(RowPadding(vertical: vertical)) }

    /// Marks a row in a `RowGroup` as the one the keyboard is on.
    func rowFocus(_ isFocused: Bool) -> some View {
        overlay {
            if isFocused { RoundedRectangle(cornerRadius: Radius.medium).strokeBorder(ThemeColor.focusRing).padding(3) }
        }
    }
}

private struct RowPadding: ViewModifier {
    let vertical: CGFloat
    @Environment(\.isCompactLayout) private var isCompact

    func body(content: Content) -> some View {
        content.padding(.horizontal, isCompact ? 12 : 16).padding(.vertical, vertical)
    }
}
