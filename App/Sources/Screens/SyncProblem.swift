import SubsflowCore
import SwiftUI

/// Says below the list that changes don't reach the owner's other devices, and why.
struct SyncProblem: View {
    let reason: SyncStatus.Reason

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Icon(.cloudOff)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text("Not syncing")
                    .textStyle(.small, .medium)
                    .foregroundStyle(ThemeColor.sidebarForeground)
                Text(reason.text)
                    .textStyle(.extraSmall)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(ThemeColor.sidebarMutedForeground)
        .padding(.horizontal, Metrics.sidebarInset + Metrics.rowInset)
        .padding(.vertical, 12)
        .overlay(alignment: .top) { Rectangle().fill(ThemeColor.sidebarBorder).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }
}

extension SyncStatus.Reason {
    fileprivate var text: String {
        switch self {
        case .notSetUp: "This copy of the app isn't set up for iCloud. Everything stays on this device."
        case .signedOut: "Sign in to iCloud in Settings to sync, and to get back anything missing here."
        case .restricted: "This device doesn't allow the app to use iCloud."
        case .unavailable: "iCloud can't be used right now. Changes sync later."
        case .offline: "You're offline. Changes sync once you're back online."
        case .failing(let problem): "iCloud reported a problem: \(problem)"
        }
    }
}
