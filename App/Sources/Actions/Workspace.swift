import Observation
import SubsflowCore
import SwiftUI

/// What one window shows and what the owner is pointing at in it. Actions work on this.
@Observable
final class Workspace {
    let library: Library
    let navigation: Navigation
    var query = SubscriptionQuery()
    /// True when the list and the detail take turns.
    var isOneColumn = false
    /// True while a menu or dialog is open, which then has the keyboard to itself.
    var isPaused = false
    /// The row the keyboard is on.
    private(set) var focused: UUID?
    /// Whether to show which row that is. Not needed after a click.
    private(set) var showsFocus = false
    /// Whether what the keyboard is on is previewed.
    private(set) var isPeeking = false
    private(set) var dialog: PresentedDialog?
    /// Set to ask where to save this export.
    var export: Export?
    /// Changes each time the search field should take the keyboard.
    private(set) var searchRequest = 0
    /// The entry of the review list the keyboard is on, by its `reviewID`.
    private(set) var focusedEntry: String?
    private var marked: Set<Subscription.ID> = []
    /// Whether a click or tap on a Subscription selects it and doesn't open it.
    private(set) var isSelecting = false

    struct PresentedDialog {
        let id = UUID()
        let placement: DialogPlacement
        let content: () -> AnyView
    }

    init(library: Library, navigation: Navigation) { (self.library, self.navigation) = (library, navigation) }

    // MARK: What actions work on

    /// The Subscription or Usage-based Service shown in the detail.
    var opened: UUID? {
        // A link may lead to one that was merged into another.
        navigation.itemID.map { library.subscriptions[$0]?.id ?? $0 }
    }

    /// Whether anything is shown beside the list, or on top of it in one column. An item may be gone by now.
    var isShowingPage: Bool {
        guard case .item(let id) = navigation.page else { return navigation.page != nil }
        return library.subscriptions[id] != nil || library.usageBasedServices[id] != nil
    }

    /// Whether the keyboard moves through the review list and not through the list of Subscriptions.
    var isReviewing: Bool { navigation.screen == .review }

    /// Whether the keyboard moves through the list of Subscriptions.
    var isListInUse: Bool { !isListHidden && !isReviewing }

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
        let selected = isListInUse ? selected : []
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
    var isOnRow: Bool { focused != nil && isListInUse }

    /// The row to mark as the one the keyboard is on.
    var highlighted: UUID? { showsFocus && isListInUse ? focused : nil }

    /// Whether that row is a Subscription, which can be selected.
    var isOnSubscription: Bool { isOnRow && focused.flatMap { library.subscriptions[$0] } != nil }

    /// True when something covers the list.
    var isListHidden: Bool { isOneColumn && isShowingPage }

    private var pointedAt: UUID? { isListInUse ? focused ?? opened : opened }

    // MARK: Moving around

    /// What a click or tap on a row does.
    func choose(_ id: UUID) {
        guard isSelecting, library.subscriptions[id] != nil else { return open(id) }
        endTextEditing()
        (focused, showsFocus) = (id, false)
        toggleSelected()
    }

    func startSelecting() { isSelecting = true }

    func open(_ id: UUID, showsFocus: Bool = false) {
        endTextEditing()
        (navigation.itemID, focused, isPeeking) = (id, id, false)
        self.showsFocus = showsFocus
    }

    /// Follows a page that was opened in any way, such as from a link or the sidebar.
    func pageChanged() {
        isPeeking = false
        if let opened, focused != opened { (focused, showsFocus) = (opened, false) }
        if isReviewing { (marked, isSelecting, focusedEntry) = ([], false, nil) }
    }

    /// Moves to another row. `extending` also selects the Subscriptions passed, or deselects them on the way back.
    func move(by step: Int, extending: Bool = false) {
        endTextEditing()
        if isReviewing { return moveInReview(by: step) }
        let rows = rows
        guard let current = isListHidden ? opened : focused, let index = rows.firstIndex(of: current) else {
            if isListHidden { return }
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
        if isListHidden { navigation.itemID = next }
    }

    /// Goes from the search field to the first row it found.
    func focusFirst() {
        if isReviewing { navigation.page = nil }
        (focused, showsFocus) = (rows.first, true)
    }

    private func mark(_ id: UUID) {
        if library.subscriptions[id] != nil { marked.insert(id) }
    }

    func toggleSelected() {
        guard let focused else { return }
        if marked.contains(focused) { marked.remove(focused) } else { mark(focused) }
    }

    func selectAll() { marked = Set(visibleSubscriptions.map(\.id)) }

    func clearSelection() { (marked, isSelecting) = ([], false) }

    func setPeeking(_ peeking: Bool) { isPeeking = peeking && isOnRow }

    var canGoBack: Bool { isPeeking || !marked.isEmpty || isSelecting || isShowingPage || !query.search.isEmpty }

    /// Leaves one thing at a time, the most temporary first.
    func goBack() {
        if isPeeking {
            isPeeking = false
        } else if isListHidden {
            navigation.page = nil
        } else if !marked.isEmpty || isSelecting {
            clearSelection()
        } else if isShowingPage {
            navigation.page = nil
        } else {
            query.search = ""
        }
    }

    /// Shows the list of one Category, or of all.
    func go(to category: Category?) {
        endTextEditing()
        (query.category, query.search) = (category, "")
        isPeeking = false
        if isOneColumn || opened == nil { navigation.page = nil }
    }

    func go(to page: Navigation.Page) {
        endTextEditing()
        navigation.page = page
    }

    func search() {
        isPeeking = false
        if isOneColumn { navigation.page = nil }
        searchRequest += 1
    }

    /// Forgets rows that are no longer listed, so that nothing happens to what the owner can't see.
    func forgetHiddenRows() {
        let rows = Set(rows)
        marked.formIntersection(rows)
        if let focused, !rows.contains(focused) { (self.focused, isPeeking) = (nil, false) }
    }

    // MARK: The review list

    /// Everything in the review list, in order: the Findings, then the Receipts that couldn't be read.
    var reviewRows: [String] {
        library.scans.findings.map(\.reviewID) + library.scans.unreadable.map(\.reviewID)
    }

    /// The Finding the keyboard is on, if it is on one.
    var focusedFinding: Finding? {
        isReviewing ? library.scans.findings.first { $0.reviewID == focusedEntry } : nil
    }

    /// The Receipt that couldn't be read that the keyboard is on, if it is on one.
    var focusedUnreadable: UnreadableReceipt? {
        isReviewing ? library.scans.unreadable.first { $0.reviewID == focusedEntry } : nil
    }

    private func moveInReview(by step: Int) {
        let rows = reviewRows
        let index = focusedEntry.flatMap(rows.firstIndex)
        focusedEntry = index.map { rows[min(max($0 + step, 0), rows.count - 1)] } ?? (step > 0 ? rows.first : rows.last)
    }

    /// Goes to the next entry once the one the keyboard is on has been dealt with.
    func reviewRowsChanged(from old: [String]) {
        let rows = reviewRows
        guard let focusedEntry, !rows.contains(focusedEntry) else { return }
        let index = old.firstIndex(of: focusedEntry) ?? 0
        self.focusedEntry = rows.isEmpty ? nil : rows[min(index, rows.count - 1)]
    }

    // MARK: Dialogs and other apps

    func openInBrowser(_ url: URL) {
        #if os(macOS)
        NSWorkspace.shared.open(url)
        #else
        UIApplication.shared.open(url)
        #endif
    }

    /// Shows a dialog over the window, in place of any other.
    func present(_ placement: DialogPlacement = .center, @ViewBuilder _ content: @escaping () -> some View) {
        #if os(macOS)
        // The menu bar still works while the system asks where to save an export.
        if NSApp.mainWindow?.attachedSheet != nil { return }
        #endif
        dialog = PresentedDialog(placement: placement) { AnyView(content()) }
    }

    func dismiss() { dialog = nil }

    /// Does something that can fail, and says so if it does.
    func attempt(_ action: @escaping () async throws -> Void) {
        Task {
            do {
                try await action()
            } catch {
                show(problem: error.localizedDescription)
            }
        }
    }

    func show(problem: String) { present { ProblemDialog(problem: problem, close: self.dismiss) } }
}

extension Finding {
    var reviewID: String { "finding \(id)" }
}

extension UnreadableReceipt {
    var reviewID: String { "unreadable \(link)" }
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
