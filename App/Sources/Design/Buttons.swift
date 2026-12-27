import SwiftUI

enum ButtonVariant {
    case primary
    case outline
    case ghost
    case ghostMuted
}

enum ButtonSize {
    case regular
    case small
    case icon
    case iconSmall

    fileprivate func height(compact: Bool) -> CGFloat {
        switch self {
        case .regular, .icon: compact ? 36 : 32
        case .small, .iconSmall: compact ? 32 : 28
        }
    }

    fileprivate var isIcon: Bool { self == .icon || self == .iconSmall }
    fileprivate var horizontalPadding: CGFloat { isIcon ? 0 : self == .small ? 10 : 12 }
    fileprivate var spacing: CGFloat { self == .small ? 6 : 8 }
}

struct ThemeButtonStyle: ButtonStyle {
    let variant: ButtonVariant
    var size: ButtonSize = .regular
    var fillsWidth = false

    func makeBody(configuration: Configuration) -> some View {
        StyledButton(style: self, configuration: configuration)
    }

    private struct StyledButton: View {
        let style: ThemeButtonStyle
        let configuration: Configuration
        @State private var isHovering = false
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.isCompactLayout) private var isCompact

        var body: some View {
            let height = style.size.height(compact: isCompact)
            let shape = RoundedRectangle(cornerRadius: Radius.large)
            HStack(spacing: style.size.spacing) { configuration.label }
                .textStyle(isCompact ? .base : .small, .medium)
                .lineLimit(1)
                .foregroundStyle(textColor)
                .padding(.horizontal, style.size.horizontalPadding)
                .frame(maxWidth: style.fillsWidth ? .infinity : nil)
                .frame(minWidth: style.size.isIcon ? height : nil, minHeight: height)
                .background { background(shape) }
                .contentShape(shape.inset(by: isCompact ? -4 : 0))
                .opacity(isEnabled ? 1 : 0.64)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.easeInOut(duration: 0.15), value: configuration.isPressed)
                .onHover { isHovering = $0 }
        }

        private var isHighlighted: Bool { isEnabled && (isHovering || configuration.isPressed) }

        private var textColor: ThemeColor {
            switch style.variant {
            case .primary: .primaryForeground
            case .outline, .ghost: .foreground
            case .ghostMuted: isHighlighted ? .foreground : .mutedForeground
            }
        }

        @ViewBuilder private func background(_ shape: RoundedRectangle) -> some View {
            switch style.variant {
            case .primary:
                shape.fill(ThemeColor.primary.opacity(isHighlighted ? 0.9 : 1))
                    .overlay {
                        shape.inset(by: 1).stroke(.white.opacity(0.16), lineWidth: 1)
                            .mask(alignment: .top) { Rectangle().frame(height: 2) }
                    }
                    .shadow(color: .black.opacity(0.05), radius: 1, y: 1)
            case .outline:
                shape.fill(ThemeColor.controlSurface)
                    .overlay { if isHighlighted { shape.fill(ThemeColor.controlSurfaceHover) } }
                    .overlay { shape.strokeBorder(ThemeColor.input) }
                    .shadow(color: .black.opacity(0.05), radius: 1, y: 1)
            case .ghost, .ghostMuted:
                if isHighlighted { shape.fill(ThemeColor.accent) }
            }
        }
    }
}

extension ButtonStyle where Self == ThemeButtonStyle {
    static func theme(
        _ variant: ButtonVariant, size: ButtonSize = .regular, fillsWidth: Bool = false
    ) -> ThemeButtonStyle {
        ThemeButtonStyle(variant: variant, size: size, fillsWidth: fillsWidth)
    }
}
