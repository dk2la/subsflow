import SubsflowCore
import SwiftUI

extension AppAction {
    /// The screens to go to. `G` is followed by the letter Linear uses for its closest screen, if it has one.
    /// Linear's own `G` `I` (inbox) is for the review list and `G` `S` for settings.
    static let goToActions: [AppAction] = Screen.allCases.map { screen in
        AppAction(title: screen.name, group: .goTo, icon: screen.icon, hotkeys: [.go(screen.goToLetter)]) {
            $0.go(to: .screen(screen))
        }
    } + [settings] + [
        AppAction(title: "All Subscriptions", group: .goTo, icon: .layers, hotkeys: [.go("e")]) { $0.go(to: nil) }
    ] + Category.allCases.map { category in
        AppAction(title: category.name, group: .goTo, icon: category.icon, hotkeys: [.go(category.goToLetter)]) {
            $0.go(to: category)
        }
    }

    static let settings = AppAction(
        title: "Settings", group: .goTo, icon: .settings, hotkeys: [.go("s"), .key(",", .command)]
    ) { $0.go(to: .settings) }

    static let viewActions: [AppAction] = [
        AppAction(title: "Filter…", group: .view, icon: .filter, hotkeys: [.key("f")]) { $0.chooseCategory() },
        AppAction(title: "Sort by…", group: .view, icon: .sort, hotkeys: [.key("v", .shift)]) { $0.chooseOrder() },
        AppAction(
            title: "Search", group: .view, icon: .search, hotkeys: [.key("/"), .key("f", .command)]
        ) { $0.search() },
        AppAction(
            title: "Move down", group: .view, hotkeys: [.key("j"), .special(.downArrow)], isInMenus: false, repeats: true
        ) { $0.move(by: 1) },
        AppAction(
            title: "Move up", group: .view, hotkeys: [.key("k"), .special(.upArrow)], isInMenus: false, repeats: true
        ) { $0.move(by: -1) },
        AppAction(
            title: "Select down", group: .view, hotkeys: [.key("j", .shift), .special(.downArrow, .shift)],
            isInMenus: false, repeats: true
        ) { $0.move(by: 1, extending: true) },
        AppAction(
            title: "Select up", group: .view, hotkeys: [.key("k", .shift), .special(.upArrow, .shift)],
            isInMenus: false, repeats: true
        ) { $0.move(by: -1, extending: true) },
        AppAction(
            title: "Back or close", group: .view, icon: .back, hotkeys: [.special(.escape)], isInMenus: false,
            isAvailable: \.canGoBack
        ) { $0.goBack() },
    ]
}

extension Category {
    fileprivate var goToLetter: Character {
        switch self {
        case .entertainment: "n"
        case .work: "w"
        case .aiTools: "t"
        case .home: "h"
        }
    }
}

extension Workspace {
    fileprivate func chooseCategory() {
        choose(
            "Filter by Category…",
            [CommandItem(title: "All", icon: .layers, isSelected: query.category == nil) { [self] in
                query.category = nil
            }] + Category.allCases.map { category in
                CommandItem(title: category.name, icon: category.icon, isSelected: query.category == category) {
                    [self] in query.category = category
                }
            })
    }

    fileprivate func chooseOrder() {
        choose(
            "Sort by…",
            SubscriptionOrder.allCases.map { order in
                CommandItem(title: order.name, isSelected: query.order == order) { [self] in query.order = order }
            })
    }
}
