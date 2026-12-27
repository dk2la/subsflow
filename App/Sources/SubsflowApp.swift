import SwiftUI

@main
struct SubsflowApp: App {
    @State private var data = OwnerData()

    var body: some Scene {
        WindowGroup {
            Group {
                switch data.library {
                case .success(let library): ShellView(library: library).environment(library)
                case .failure(let error): CannotOpenView(reason: error.localizedDescription)
                case nil: Rectangle().fill(ThemeColor.background).ignoresSafeArea()
                }
            }
            .task { await data.open() }
        }
        .commands { ActionCommands() }
        #if os(macOS)
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1100, height: 720)
        .windowResizability(.contentMinSize)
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
