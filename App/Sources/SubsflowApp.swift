import SwiftUI

@main
struct SubsflowApp: App {
    @State private var library = SampleLibrary()

    var body: some Scene {
        WindowGroup {
            ShellView()
                .environment(library)
        }
        #if os(macOS)
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1100, height: 720)
        .windowResizability(.contentMinSize)
        #endif
    }
}
