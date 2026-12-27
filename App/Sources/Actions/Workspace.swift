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
    /// The Subscription shown in the detail.
    private(set) var opened: Subscription.ID?
    /// The row the keyboard is on.
    private(set) var focused: Subscription.ID?
    /// Whether to show which row that is. Not needed after a click.
    private(set) var showsFocus = false
    /// Whether the focused Subscription is previewed.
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

    /// The rows of the list, in order.
    var visible: [Subscription] { library.subscriptions.matching(query) }

    /// The rows the owner selected, in order.
    var selected: [Subscription] { visible.filter { marked.contains($0.id) } }

    /// What an action applies to: the selection, or else the row the keyboard is on, or else what is open.
    var targets: [Subscription] {
        if isListHidden { return subscription(opened) }
        let selected = selected
        if !selected.isEmpty { return selected }
        let focused = subscription(focused)
        return focused.isEmpty ? subscription(opened) : focused
    }

    /// Such as "Rent" or "3 Subscriptions".
    var targetName: String? {
        let targets = targets
        return targets.count > 1 ? "\(targets.count) Subscriptions" : targets.first?.details.name
    }

    var peeked: Subscription? { isPeeking ? subscription(focused).first : nil }

    private var isListHidden: Bool { isOneColumn && opened != nil }

    private func subscription(_ id: Subscription.ID?) -> [Subscription] {
        id.flatMap { library.subscriptions[$0] }.map { [$0] } ?? []
    }

    // MARK: Moving around

    func open(_ id: Subscription.ID, showsFocus: Bool = false) {
        endTextEditing()
        (opened, focused, isPeeking) = (id, id, false)
        self.showsFocus = showsFocus
    }

    func closeDetail() { opened = nil }

    /// Moves to another row. `extending` also selects the rows passed, or deselects them on the way back.
    func move(by step: Int, extending: Bool = false) {
        endTextEditing()
        let rows = visible.map(\.id)
        let current = isListHidden ? opened : focused
        guard let index = current.flatMap(rows.firstIndex) else {
            focused = step > 0 ? rows.first : rows.last
            showsFocus = true
            return
        }
        let next = rows[min(max(index + step, 0), rows.count - 1)]
        if extending, !isListHidden {
            if marked.contains(next), next != rows[index] { marked.remove(rows[index]) } else { marked.insert(rows[index]) }
            marked.insert(next)
        }
        (focused, showsFocus) = (next, true)
        if isListHidden { opened = next }
    }

    func toggleSelected() {
        guard let focused, !isListHidden else { return }
        marked.formSymmetricDifference([focused])
    }

    func selectAll() { marked = Set(visible.map(\.id)) }

    func clearSelection() { marked = [] }

    func setPeeking(_ peeking: Bool) { isPeeking = peeking && focused != nil && !isListHidden }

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
        let rows = Set(visible.map(\.id))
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
