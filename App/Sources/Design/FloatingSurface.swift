import SwiftUI

extension View {
    /// The translucent fill, hairline and shadow of a menu.
    func menuSurface() -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.large)
        return background { shape.fill(.ultraThinMaterial).overlay { shape.fill(ThemeColor.menuSurface) } }
            .clipShape(shape)
            .overlay { shape.strokeBorder(ThemeColor.menuBorder) }
            .background { BoxShadow(shape: shape, color: .menuShadow, y: 16, blur: 40, spread: -18) }
    }

    /// The same for a dialog. It needs no blur of its own: `dialogHost()` already blurs what is behind it. The radius is zero when it sticks to the bottom of a narrow screen.
    func dialogSurface(cornerRadius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        return background(ThemeColor.dialogSurface, in: shape)
            .overlay(alignment: .top) {
                Rectangle().fill(ThemeColor.dialogHighlight).frame(height: 1).padding(.top, 1)
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(ThemeColor.dialogBorder) }
            .background { BoxShadow(shape: shape, color: .dialogShadow, y: 24, blur: 64, spread: -24) }
    }
}

/// A CSS `box-shadow`: it has a spread, and nothing is drawn under the box itself.
private struct BoxShadow: View {
    let shape: RoundedRectangle
    let color: ThemeColor
    let y: CGFloat
    let blur: CGFloat
    let spread: CGFloat

    var body: some View {
        ZStack {
            shape.inset(by: -spread).fill(color).blur(radius: blur / 2).offset(y: y)
            shape.blendMode(.destinationOut)
        }
        .compositingGroup()
        .allowsHitTesting(false)
    }
}
