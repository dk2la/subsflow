import SubsflowCore
import SwiftUI

/// The whole window: the list and the detail side by side, or one at a time when there is room for one column.
struct ShellView: View {
    @Environment(Library.self) private var library
    @Environment(\.scenePhase) private var scenePhase
    @Environment(LinkOpener.self) private var links
    @State private var navigation = Navigation()
    @State private var sidebarWidth = Metrics.sidebarWidth
    @State private var width: CGFloat = 0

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
        .menuHost()
        .dialogHost()
        .task { await library.reload() }
        .onChange(of: scenePhase) { if scenePhase == .active { Task { await library.reload() } } }
        .onReceive(
            NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)
        ) { _ in Task { await library.reload() } }
        .onOpenURL(perform: navigation.open)
        .onChange(of: links.pending, initial: true) { if let url = links.take() { navigation.open(url) } }
        .environment(navigation)
        .focusedSceneValue(navigation)
        .environment(\.isCompactLayout, width < Metrics.compactBreakpoint)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        #if os(macOS)
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 360, minHeight: 480)
        .background(WindowSetup())
        // A link opens in a window that is already there, not in a new one.
        .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        #endif
    }

    private var twoColumns: some View {
        HStack(spacing: 0) {
            SubscriptionListView(selection: $navigation.itemID)
                .frame(width: sidebarWidth)
                .overlay(alignment: .trailing) { SidebarResizeHandle(width: $sidebarWidth) }
                .zIndex(1)
            if navigation.page == .settings {
                SettingsView(back: nil)
            } else if hasSelection {
                detail(back: nil).id(navigation.itemID)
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
            SubscriptionListView(selection: $navigation.itemID)
                .accessibilityHidden(navigation.page == .settings || hasSelection)
            if navigation.page == .settings {
                pushed(SettingsView(back: back))
            } else if hasSelection {
                // The id keeps an open dialog from carrying over to another item.
                pushed(detail(back: back)).id(navigation.itemID)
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

    @ViewBuilder private func detail(back: (() -> Void)?) -> some View {
        if let subscription {
            SubscriptionDetailView(subscription: subscription, back: back)
        } else if let service {
            UsageBasedServiceDetailView(service: service, back: back)
        }
    }

    private var hasSelection: Bool { subscription != nil || service != nil }

    private var subscription: Subscription? {
        navigation.itemID.flatMap { library.subscriptions[$0] }
    }

    private var service: UsageBasedService? {
        navigation.itemID.flatMap { library.usageBasedServices[$0] }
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
