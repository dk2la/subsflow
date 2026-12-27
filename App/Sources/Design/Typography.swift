import SwiftUI

/// T3 Code's type scale, set in Inter.
enum TextSize {
    /// 11 px on a 16 px line.
    case extraExtraSmall
    /// 12 px on a 16 px line.
    case extraSmall
    /// 14 px on a 20 px line.
    case small
    /// 16 px on a 24 px line.
    case base
    /// 20 px on a 27.5 px line, used for dialog and page titles.
    case title

    fileprivate var points: CGFloat {
        switch self {
        case .extraExtraSmall: 11
        case .extraSmall: 12
        case .small: 14
        case .base: 16
        case .title: 20
        }
    }

    fileprivate var lineHeight: CGFloat {
        switch self {
        case .extraExtraSmall, .extraSmall: 16
        case .small: 20
        case .base: 24
        case .title: 27.5
        }
    }

    fileprivate var systemStyle: Font.TextStyle {
        switch self {
        case .extraExtraSmall: .caption2
        case .extraSmall: .caption
        case .small: .subheadline
        case .base: .body
        case .title: .title3
        }
    }
}

enum TextWeight: String {
    case regular = "Inter-Regular"
    case medium = "Inter-Medium"
    case semibold = "Inter-SemiBold"
}

extension View {
    func textStyle(_ size: TextSize, _ weight: TextWeight = .regular) -> some View {
        modifier(TextStyle(size: size, weight: weight))
    }
}

/// The app's name at the top of the sidebar, which T3 Code sets tighter than other text.
struct AppNameText: View {
    var body: some View {
        Text("Subsflow")
            .textStyle(.small, .medium)
            .kerning(-0.35)
            .foregroundStyle(ThemeColor.sidebarForeground)
    }
}

/// Sets the font, and spreads the rest of the line height evenly above and below each line, as CSS does.
private struct TextStyle: ViewModifier {
    let size: TextSize
    let weight: TextWeight
    @ScaledMetric private var leading: CGFloat

    /// Inter's own line height, as a multiple of the font size.
    private static let naturalLineHeight = 1.21

    init(size: TextSize, weight: TextWeight) {
        self.size = size
        self.weight = weight
        _leading = ScaledMetric(
            wrappedValue: size.lineHeight - size.points * Self.naturalLineHeight, relativeTo: size.systemStyle)
    }

    func body(content: Content) -> some View {
        content
            .font(.custom(weight.rawValue, size: size.points, relativeTo: size.systemStyle))
            .lineSpacing(leading)
            .padding(.vertical, leading / 2)
    }
}
