import Observation
import SubsflowCore
import SwiftUI

/// What one window shows and what the owner is pointing at in it. Actions work on this.
@Observable
final class Workspace {
    let library: Library
    var query = SubscriptionQuery()
    /// True when the list and the detail take turns.
    var isOneColumn = false
    /// True while a menu or dialog is open, which then has the keyboard to itself.
    var isPaused = false
    /// The Subscription or Usage-based Service shown in the detail.
    private(set) var opened: UUID?
    /// The row the keyboard is on.
    private(set) var focused: UUID?
    /// Whether to show which row that is. Not needed after a click.
    private(set) var showsFocus = false
    /// Whether what the keyboard is on is previewed.
    private(set) var isPeeking = false
    private(set) var dialog: PresentedDialog?
    /// Changes each time the search field should take the keyboard.
    private(set) var searchRequest = 0
    private var marked: Set<Subscription.ID> = []

    struct PresentedDialog {
        let id = UUID()
        let placement: DialogPlacement
        let content: () -> AnyView
    }

    init(library: Library) { self.library = library }

    // MARK: What actions work on

    var visibleSubscriptions: [Subscription] { library.subscriptions.matching(query) }

    var visibleServices: [UsageBasedService] {
        library.usageBasedServices.matching(category: query.category, search: query.search)
    }

    /// Everything in the list, in order.
    var rows: [UUID] { visibleSubscriptions.map(\.id) + visibleServices.map(\.id) }

    /// The Subscriptions the owner selected, in order.
    var selected: [Subscription] { visibleSubscriptions.filter { marked.contains($0.id) } }

    /// The Subscriptions an action applies to: the selection, or else the one the keyboard is on, or else the one that
    /// is open.
    var targets: [Subscription] {
        let selected = isListHidden ? [] : selected
        return selected.isEmpty ? pointedAt.flatMap { library.subscriptions[$0] }.map { [$0] } ?? [] : selected
    }

    /// The Usage-based Service an action applies to. They can't be selected.
    var targetService: UsageBasedService? {
        targets.isEmpty ? pointedAt.flatMap { library.usageBasedServices[$0] } : nil
    }

    /// Such as "Rent" or "3 Subscriptions".
    var targetName: String? {
        let targets = targets
        return targets.count > 1
            ? "\(targets.count) Subscriptions" : targets.first?.details.name ?? targetService?.details.name
    }

    var peeked: UUID? { isPeeking ? focused : nil }

    /// Whether there is a list with a row in it that the keyboard is on.
    var isOnRow: Bool { focused != nil && !isListHidden }

    /// Whether that row is a Subscription, which can be selected.
    var isOnSubscription: Bool { isOnRow && focused.flatMap { library.subscriptions[$0] } != nil }

    /// True when the detail covers the list.
    var isListHidden: Bool { isOneColumn && opened != nil }

    private var pointedAt: UUID? { isListHidden ? opened : focused ?? opened }

    // MARK: Moving around

    func open(_ id: UUID, showsFocus: Bool = false) {
        endTextEditing()
        (opened, focused, isPeeking) = (id, id, false)
        self.showsFocus = showsFocus
    }

    func closeDetail() { opened = nil }

    /// Moves to another row. `extending` also selects the Subscriptions passed, or deselects them on the way back.
    func move(by step: Int, extending: Bool = false) {
        endTextEditing()
        let rows = rows
        guard let current = isListHidden ? opened : focused, let index = rows.firstIndex(of: current) else {
            focused = step > 0 ? rows.first : rows.last
            showsFocus = true
            return
        }
        let next = rows[min(max(index + step, 0), rows.count - 1)]
        if extending, !isListHidden {
            if marked.contains(next), next != current { marked.remove(current) } else { mark(current) }
            mark(next)
        }
        (focused, showsFocus) = (next, true)
        if isListHidden { opened = next }
    }

    /// Goes from the search field to the first row it found.
    func focusFirst() { (focused, showsFocus) = (rows.first, true) }

    private func mark(_ id: UUID) {
        if library.subscriptions[id] != nil { marked.insert(id) }
    }

    func toggleSelected() {
        guard let focused else { return }
        if marked.contains(focused) { marked.remove(focused) } else { mark(focused) }
    }

    func selectAll() { marked = Set(visibleSubscriptions.map(\.id)) }

    func clearSelection() { marked = [] }

    func setPeeking(_ peeking: Bool) { isPeeking = peeking && isOnRow }

    var canGoBack: Bool { isPeeking || !marked.isEmpty || opened != nil || !query.search.isEmpty }

    /// Leaves one thing at a time, the most temporary first.
    func goBack() {
        if isPeeking {
            isPeeking = false
        } else if isListHidden {
            opened = nil
        } else if !marked.isEmpty {
            marked = []
        } else if opened != nil {
            opened = nil
        } else {
            query.search = ""
        }
    }

    /// Shows the list of one Category, or of all.
    func go(to category: Category?) {
        endTextEditing()
        (query.category, query.search) = (category, "")
        isPeeking = false
        if isOneColumn { opened = nil }
    }

    func search() {
        isPeeking = false
        if isOneColumn { opened = nil }
        searchRequest += 1
    }

    /// Forgets rows that are no longer listed, so that nothing happens to what the owner can't see.
    func forgetHiddenRows() {
        let rows = Set(rows)
        marked.formIntersection(rows)
        if let focused, !rows.contains(focused) { (self.focused, isPeeking) = (nil, false) }
    }

    // MARK: Dialogs

    /// Shows a dialog over the window, in place of any other.
    func present(_ placement: DialogPlacement = .center, @ViewBuilder _ content: @escaping () -> some View) {
        dialog = PresentedDialog(placement: placement) { AnyView(content()) }
    }

    func dismiss() { dialog = nil }

    /// Does something that can fail, and says so if it does.
    func attempt(_ action: @escaping () async throws -> Void) {
        Task {
            do {
                try await action()
            } catch {
                let problem = error.localizedDescription
                present { ProblemDialog(problem: problem, close: self.dismiss) }
            }
        }
    }
}

private struct ProblemDialog: View {
    let problem: String
    let close: () -> Void

    var body: some View {
        ThemeDialog(
            title: "That didn't work", message: problem,
            actions: [DialogAction(title: "OK", variant: .primary, perform: close)], close: close
        ) {}
    }
}

/// Gives the keyboard back to the window, so that hotkeys work again.
func endTextEditing() {
    #if os(macOS)
    if isEditingText { NSApp.keyWindow?.makeFirstResponder(nil) }
    #else
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    #endif
}

#if os(macOS)
/// While a text field is in use, its window's shared text view has the keyboard.
var isEditingText: Bool { NSApp.keyWindow?.firstResponder is NSText }
#endif
