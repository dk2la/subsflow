import SwiftUI

@main
struct SubsflowApp: App {
    @State private var library: Result<Library, any Error>
    @State private var links: LinkOpener

    init() {
        // Before the app finishes launching, or a reminder that launched it would be missed.
        let links = LinkOpener()
        _links = State(initialValue: links)
        _library = State(initialValue: Result { try Library.open(openLink: links.open) })
    }

    var body: some Scene {
        WindowGroup {
            switch library {
            case .success(let library): ShellView().environment(library).environment(library.reminders).environment(links)
            case .failure(let error): CannotOpenView(reason: error.localizedDescription)
            }
        }
        #if os(macOS)
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1100, height: 720)
        .windowResizability(.contentMinSize)
        #endif
        .commands { SettingsCommand() }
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
