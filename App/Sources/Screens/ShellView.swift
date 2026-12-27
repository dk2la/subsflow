import SubsflowCore
import SwiftUI

/// The whole window: the list and the detail side by side, or one at a time when there is room for one column.
struct ShellView: View {
    @Environment(Library.self) private var library
    @Environment(\.scenePhase) private var scenePhase
    /// The id of a Subscription or a Usage-based Service.
    @State private var selection: UUID?
    /// A screen shown instead of either.
    @State private var screen: Screen?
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
        .onChange(of: selection) { if selection != nil { screen = nil } }
        .onChange(of: screen) { if screen != nil { selection = nil } }
        .menuHost()
        .dialogHost()
        .task { await library.reload() }
        .onChange(of: scenePhase) { if scenePhase == .active { Task { await library.reload() } } }
        .onReceive(
            NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)
        ) { _ in Task { await library.reload() } }
        .environment(\.isCompactLayout, width < Metrics.compactBreakpoint)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        #if os(macOS)
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 360, minHeight: 480)
        .background(WindowSetup())
        #endif
    }

    private var twoColumns: some View {
        HStack(spacing: 0) {
            SubscriptionListView(selection: $selection, screen: $screen)
                .frame(width: sidebarWidth)
                .overlay(alignment: .trailing) { SidebarResizeHandle(width: $sidebarWidth) }
                .zIndex(1)
            if let screen {
                screen.view(back: nil)
            } else if hasSelection {
                detail(back: nil).id(selection)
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
            SubscriptionListView(selection: $selection, screen: $screen)
                .accessibilityHidden(hasSelection || screen != nil)
            if hasSelection {
                detail(back: { selection = nil })
                    .background { Rectangle().fill(ThemeColor.background).ignoresSafeArea() }
                    .transition(.move(edge: .trailing))
                    .simultaneousGesture(swipeBack)
            }
            if let screen {
                screen.view(back: { self.screen = nil })
                    .background { Rectangle().fill(ThemeColor.background).ignoresSafeArea() }
                    .transition(.move(edge: .trailing))
                    .simultaneousGesture(swipeBack)
            }
        }
        .animation(.easeOut(duration: 0.2), value: selection)
        .animation(.easeOut(duration: 0.2), value: screen)
    }

    /// Stands in for the system's back gesture, which needs a navigation bar this design doesn't have.
    private var swipeBack: some Gesture {
        DragGesture(minimumDistance: 20).onEnded { drag in
            if drag.startLocation.x < 24, drag.translation.width > 80 { (selection, screen) = (nil, nil) }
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
        selection.flatMap { library.subscriptions[$0] }
    }

    private var service: UsageBasedService? {
        selection.flatMap { library.usageBasedServices[$0] }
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
