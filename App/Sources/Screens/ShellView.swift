import SubsflowCore
import SwiftUI

/// The whole window: the list and the detail side by side, or one at a time when there is room for one column.
struct ShellView: View {
    @Environment(Library.self) private var library
    @Environment(\.scenePhase) private var scenePhase
    @Environment(Navigation.self) private var navigation
    @State private var workspace: Workspace
    @State private var sidebarWidth = Metrics.sidebarWidth
    @State private var width: CGFloat = 0
    @State private var height: CGFloat = 0

    init(library: Library, navigation: Navigation) {
        _workspace = State(initialValue: Workspace(library: library, navigation: navigation))
    }

    private var isOneColumn: Bool {
        #if os(iOS)
        true
        #else
        width < Metrics.oneColumnBreakpoint
        #endif
    }

    var body: some View {
        Group {
            if isOneColumn { oneColumn } else { twoColumns }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: isOneColumn ? .bottom : .trailing) { peek }
        .background { HotkeyCatcher(workspace: workspace) }
        // Beside the content and not around it, where it would hide the dialogs that a screen opens itself.
        .background {
            let dialog = workspace.dialog
            Color.clear.themeDialog(isPresented: dialog != nil, placement: dialog?.placement ?? .center) {
                if let dialog { dialog.content().id(dialog.id) }
            }
        }
        .menuHost()
        .dialogHost()
        .environment(workspace)
        .focusedSceneValue(workspace)
        .onChange(of: isOneColumn, initial: true) { workspace.isOneColumn = isOneColumn }
        .onChange(of: navigation.page, initial: true) { workspace.pageChanged() }
        .task { await library.reload() }
        .onChange(of: scenePhase, initial: true) { if scenePhase == .active { Task { await library.opened() } } }
        .onReceive(
            NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)
        ) { _ in Task { await library.reload() } }
        .environment(\.isCompactLayout, width < Metrics.compactBreakpoint)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
        #if os(macOS)
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 360, minHeight: 480)
        .background(WindowSetup())
        #endif
    }

    private var twoColumns: some View {
        HStack(spacing: 0) {
            SubscriptionListView()
                .frame(width: sidebarWidth)
                .overlay(alignment: .trailing) { SidebarResizeHandle(width: $sidebarWidth) }
                .zIndex(1)
            if navigation.page == .settings {
                SettingsView(back: nil)
            } else if let screen = navigation.screen {
                screen.view(back: nil)
            } else if workspace.isShowingPage {
                detail(of: navigation.itemID, back: nil).id(navigation.itemID)
            } else {
                Text("Select a Subscription or Usage-based Service")
                    .textStyle(.small)
                    .foregroundStyle(ThemeColor.mutedForeground)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var oneColumn: some View {
        ZStack {
            SubscriptionListView()
                .accessibilityHidden(workspace.isShowingPage)
            if navigation.page == .settings {
                pushed(SettingsView(back: back))
            } else if let screen = navigation.screen {
                pushed(screen.view(back: back))
            } else if workspace.isShowingPage {
                // The id keeps an open menu from carrying over to another item.
                pushed(detail(of: navigation.itemID, back: back)).id(navigation.itemID)
            }
        }
        .animation(.easeOut(duration: 0.2), value: navigation.page)
    }

    /// A page on top of the list.
    private func pushed(_ page: some View) -> some View {
        page
            .background { Rectangle().fill(ThemeColor.background).ignoresSafeArea() }
            .transition(.move(edge: .trailing))
            .simultaneousGesture(swipeBack)
    }

    private func back() { navigation.page = nil }

    /// Stands in for the system's back gesture, which needs a navigation bar this design doesn't have.
    private var swipeBack: some Gesture {
        DragGesture(minimumDistance: 20).onEnded { drag in
            if drag.startLocation.x < 24, drag.translation.width > 80 { back() }
        }
    }

    @ViewBuilder private func detail(of id: UUID?, back: (() -> Void)?) -> some View {
        if let subscription = id.flatMap({ library.subscriptions[$0] }) {
            SubscriptionDetailView(subscription: subscription, back: back)
        } else if let service = id.flatMap({ library.usageBasedServices[$0] }) {
            UsageBasedServiceDetailView(service: service, back: back)
        }
    }

    /// Shows what the keyboard is on over the window, while the list keeps the keyboard.
    @ViewBuilder private var peek: some View {
        if let peeked = workspace.peeked {
            detail(of: peeked, back: nil)
                .id(peeked)
                .background(ThemeColor.popover)
                .menuSurface()
                .frame(maxWidth: isOneColumn ? .infinity : 480, maxHeight: isOneColumn ? height * 0.6 : 560)
                .padding(isOneColumn ? 8 : 16)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Peek")
        }
    }
}

/// The hairline between the columns, with a wider invisible area to drag.
private struct SidebarResizeHandle: View {
    @Binding var width: CGFloat
    @State private var startWidth: CGFloat?

    var body: some View {
        Rectangle().fill(ThemeColor.sidebarBorder)
            .frame(width: 1)
            .overlay {
                Color.clear
                    .frame(width: 16)
                    .contentShape(Rectangle())
                    #if os(macOS)
                    .pointerStyle(.columnResize)
                    #endif
                    .gesture(
                        DragGesture(coordinateSpace: .global)
                            .onChanged { drag in
                                let start = startWidth ?? width
                                startWidth = start
                                width = min(max(start + drag.translation.width, Metrics.sidebarWidth), 480)
                            }
                            .onEnded { _ in startWidth = nil })
            }
            .accessibilityHidden(true)
    }
}
