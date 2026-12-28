import SwiftUI

@main
struct SubsflowApp: App {
    @State private var data: OwnerData
    @State private var links: LinkOpener

    init() {
        // Before the app finishes launching, or a reminder that launched it would be missed.
        let links = LinkOpener()
        _links = State(initialValue: links)
        _data = State(initialValue: OwnerData(reminders: .forThisDevice(openLink: links.open)))
    }

    var body: some Scene {
        WindowGroup {
            WindowContent()
                .environment(data)
                .environment(links)
                .task { await data.open() }
        }
        .commands { ActionCommands() }
        #if os(macOS)
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1100, height: 720)
        .windowResizability(.contentMinSize)
        #else
        // When the time is up, the system cancels these, and the Scans stop.
        .backgroundTask(.appRefresh(BackgroundTime.refreshID)) { await data.scanInBackground() }
        .backgroundTask(.processingTask(BackgroundTime.scanID)) { await data.scanInBackground() }
        #endif
    }
}

/// One window. It takes links from the start, although the data may take a moment to open.
private struct WindowContent: View {
    @Environment(OwnerData.self) private var data
    @Environment(LinkOpener.self) private var links
    @Environment(\.scenePhase) private var scenePhase
    @State private var navigation = Navigation()

    var body: some View {
        Group {
            switch data.library {
            case .success(let library):
                ShellView(library: library, navigation: navigation)
                    .environment(library).environment(library.reminders)
            case .failure(let error): CannotOpenView(reason: error.localizedDescription)
            case nil: Rectangle().fill(ThemeColor.background).ignoresSafeArea()
            }
        }
        .environment(navigation)
        // Tries again if the data couldn't be opened, such as in the background.
        .onChange(of: scenePhase) { if scenePhase == .active { Task { await data.open() } } }
        .onOpenURL(perform: navigation.open)
        .onChange(of: links.pending, initial: true) { if let url = links.take() { navigation.open(url) } }
        #if os(macOS)
        // A link opens in a window that is already there, not in a new one.
        .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        #endif
    }
}

/// Shown instead of an empty list when the stored data can't be opened, so nothing looks lost.
private struct CannotOpenView: View {
    let reason: String

    var body: some View {
        VStack(spacing: 8) {
            Text("Your Subscriptions couldn't be opened")
                .textStyle(.base, .medium)
                .foregroundStyle(ThemeColor.foreground)
            Text(reason)
                .textStyle(.small)
                .foregroundStyle(ThemeColor.mutedForeground)
                .multilineTextAlignment(.center)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Rectangle().fill(ThemeColor.background).ignoresSafeArea() }
    }
}
