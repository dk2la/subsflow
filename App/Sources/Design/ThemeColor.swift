import SwiftUI

/// A colour with a light and a dark value that follows the system setting.
///
/// Values are written as T3 Code's stylesheet writes them (OKLCH or hex), so they can be compared directly.
/// See `App/DESIGN.md` for where each one comes from.
nonisolated struct ThemeColor: ShapeStyle {
    let light: ColorValue
    let dark: ColorValue

    init(light: ColorValue, dark: ColorValue) {
        self.light = light
        self.dark = dark
    }

    init(_ value: ColorValue) {
        self.init(light: value, dark: value)
    }

    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        (environment.colorScheme == .dark ? dark : light).resolved
    }
}

nonisolated enum ColorValue: Sendable {
    case oklch(Double, Double, Double)
    case hex(UInt32)
    indirect case alpha(ColorValue, Double)

    var resolved: Color.Resolved {
        switch self {
        case let .oklch(lightness, chroma, hue):
            // OKLab to linear sRGB. Results outside 0...1 are kept: they are wide-gamut colours.
            let radians = hue * .pi / 180
            let a = chroma * cos(radians)
            let b = chroma * sin(radians)
            let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
            let m = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
            let s = pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3)
            return Color.Resolved(
                colorSpace: .sRGBLinear,
                red: Float(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
                green: Float(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
                blue: Float(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)
            )
        case let .hex(rgb):
            return Color.Resolved(
                colorSpace: .sRGB,
                red: Float((rgb >> 16) & 0xFF) / 255,
                green: Float((rgb >> 8) & 0xFF) / 255,
                blue: Float(rgb & 0xFF) / 255
            )
        case let .alpha(value, opacity):
            var color = value.resolved
            color.opacity *= Float(opacity)
            return color
        }
    }

    static let white = hex(0xFFFFFF)
    static let black = hex(0x000000)
    static let zinc25 = oklch(0.992, 0, 0)
    static let zinc50 = oklch(0.985, 0, 0)
    static let zinc100 = oklch(0.967, 0.001, 286.375)
    static let zinc200 = oklch(0.92, 0.004, 286.32)
    static let zinc300 = oklch(0.871, 0.006, 286.286)
    static let zinc500 = oklch(0.552, 0.016, 285.938)
    static let zinc900 = oklch(0.21, 0.006, 285.885)
    static let neutral100 = oklch(0.97, 0, 0)
    static let neutral400 = oklch(0.708, 0, 0)
    static let red400 = oklch(0.704, 0.191, 22.216)
    static let red700 = oklch(0.505, 0.213, 27.518)
    static let blue400 = oklch(0.707, 0.165, 254.624)
    static let blue700 = oklch(0.488, 0.243, 264.376)
    static let emerald400 = oklch(0.765, 0.177, 163.223)
    static let emerald700 = oklch(0.508, 0.118, 165.612)
    static let amber400 = oklch(0.828, 0.189, 84.429)
    static let amber700 = oklch(0.555, 0.163, 48.998)
}

nonisolated extension ThemeColor {
    // Main area
    static let background = ThemeColor(light: .zinc25, dark: .black)
    static let card = ThemeColor(light: .white, dark: .hex(0x111111))
    static let popover = card
    static let foreground = ThemeColor(light: .zinc900, dark: .neutral100)
    static let mutedForeground = ThemeColor(light: .zinc500, dark: .neutral400)
    static let muted = ThemeColor(light: .zinc50, dark: .alpha(.white, 0.03))
    static let accent = ThemeColor(light: .zinc100, dark: .alpha(.white, 0.04))
    static let border = ThemeColor(light: .zinc200, dark: .alpha(.white, 0.08))
    static let input = ThemeColor(light: .zinc300, dark: .alpha(.white, 0.11))
    static let primary = ThemeColor(light: .oklch(0.488, 0.217, 264), dark: .oklch(0.571, 0.21, 264))
    static let primaryForeground = ThemeColor(.white)
    static let destructive = ThemeColor(light: .red700, dark: .red400)
    static let info = ThemeColor(light: .blue700, dark: .blue400)
    static let success = ThemeColor(light: .emerald700, dark: .emerald400)
    static let warning = ThemeColor(light: .amber700, dark: .amber400)

    // The command menu, over its surface
    static let commandHighlight = ThemeColor(light: .alpha(.zinc900, 0.09), dark: .alpha(.neutral100, 0.09))
    static let commandFooter = ThemeColor(light: .alpha(.zinc900, 0.025), dark: .alpha(.neutral100, 0.025))

    /// The ring around what the keyboard is on.
    static let focusRing = ThemeColor(light: .alpha(.oklch(0.488, 0.217, 264), 0.7), dark: .alpha(.oklch(0.571, 0.21, 264), 0.7))

    // Sidebar
    static let sidebar = ThemeColor(light: .zinc50, dark: .black)
    static let sidebarForeground = ThemeColor(light: .zinc900, dark: .hex(0xF1F3F7))
    static let sidebarMutedForeground = ThemeColor(light: .zinc500, dark: .hex(0xA3A3A3))
    static let sidebarSecondaryLabel = ThemeColor(light: .zinc500, dark: .hex(0x8F8F8F))
    static let sidebarBorder = border
    static let rowHover = ThemeColor(light: .zinc25, dark: .alpha(.hex(0xF1F3F7), 0.08))
    static let rowActive = ThemeColor(light: .white, dark: .alpha(.hex(0xF1F3F7), 0.11))
    /// The hairline around an active or selected row, which T3 Code draws only in light.
    static let rowRing = ThemeColor(light: .alpha(.zinc200, 0.7), dark: .alpha(.white, 0))

    // Floating surfaces
    static let menuSurface = ThemeColor(light: .alpha(.white, 0.836), dark: .alpha(.hex(0x111111), 0.836))
    static let menuBorder = ThemeColor(light: .alpha(.zinc900, 0.1), dark: .alpha(.neutral100, 0.1))
    static let menuShadow = ThemeColor(light: .alpha(.black, 0.55), dark: .alpha(.black, 0.8))
    static let dialogSurface = ThemeColor(light: .alpha(.zinc25, 0.8), dark: .alpha(.black, 0.8))
    static let dialogBorder = ThemeColor(light: .alpha(.zinc900, 0.1), dark: .alpha(.white, 0.08))
    static let dialogShadow = ThemeColor(light: .alpha(.black, 0.65), dark: .alpha(.black, 0.9))
    static let dialogHighlight = ThemeColor(light: .alpha(.white, 0), dark: .alpha(.white, 0.04))
    static let dialogBackdrop = ThemeColor(light: .alpha(.zinc25, 0.6), dark: .alpha(.black, 0.64))

    // Controls
    static let controlSurface = ThemeColor(light: .white, dark: .alpha(.white, 0.11 * 0.32))
    static let controlSurfaceHover = ThemeColor(light: .alpha(.zinc100, 0.5), dark: .alpha(.white, 0.11 * 0.64))
    /// The background of one key of a hotkey.
    static let keyCap = ThemeColor(light: .alpha(.zinc900, 0.07), dark: .alpha(.neutral100, 0.07))
    static let fieldSurface = ThemeColor(light: .zinc25, dark: .alpha(.white, 0.11 * 0.32))
    static let switchThumbOff = ThemeColor(light: .zinc25, dark: .neutral400)
}
