import SwiftUI

/// T3 Code's corner radii. All derive from the 8 px base.
enum Radius {
    static let base: CGFloat = 8
    static let small = base - 4
    static let medium = base - 2
    static let large = base
    static let extraLarge = base + 4
    static let doubleExtraLarge = base + 8
}

/// Sizes shared by more than one screen. One CSS pixel is one point.
enum Metrics {
    static let topBarHeight: CGFloat = 52
    static let sidebarInset: CGFloat = 8
    static let rowInset: CGFloat = 10
    static let sidebarWidth: CGFloat = 256
    static let contentMaxWidth: CGFloat = 736
    static let dialogMaxWidth: CGFloat = 512
    static let commandMenuMaxWidth: CGFloat = 576
    static let commandMenuMaxHeight: CGFloat = 420
    static let menuMinWidth: CGFloat = 160
    /// Below this width T3 Code hides its sidebar. Here the app becomes one column.
    static let oneColumnBreakpoint: CGFloat = 768
    /// Below this width T3 Code enlarges controls and sticks dialogs to the bottom.
    static let compactBreakpoint: CGFloat = 640
}

extension EnvironmentValues {
    /// True on narrow layouts, where text in controls is 16 px and controls are taller.
    @Entry var isCompactLayout = false
}
