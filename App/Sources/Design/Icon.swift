import SwiftUI

/// The Lucide icons T3 Code uses. Raw values are Lucide's own names.
enum IconName: String {
    case back = "chevron-left"
    case briefcase
    case check
    case chevronDown = "chevron-down"
    case clapperboard
    case eye
    case filter = "list-filter"
    case keyboard
    case select = "square-check"
    case unselected = "square"
    case state = "circle-dot"
    case undo = "undo-2"
    case close = "x"
    case cloudOff = "cloud-off"
    case externalLink = "external-link"
    case house
    case inbox
    case layers
    case mail
    case merge
    case more = "ellipsis"
    case pencil
    case plus
    case search
    case settings
    case sort = "arrow-up-down"
    case sparkles
}

/// A decorative icon. Controls that show only an icon need their own accessibility label.
struct Icon: View {
    let name: IconName
    var size: CGFloat = 16

    init(_ name: IconName, size: CGFloat = 16) {
        self.name = name
        self.size = size
    }

    var body: some View {
        Image("Icons/\(name.rawValue)")
            .resizable()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
