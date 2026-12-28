import SubsflowCore

extension AppAction {
    static let noticeActions: [AppAction] = [
        AppAction(
            title: "Mark Notices as seen", group: .subscription, icon: .check,
            isAvailable: { !$0.targetNotices.isEmpty }
        ) { workspace in
            let ids = workspace.targetNotices.map(\.id)
            workspace.attempt { try await workspace.library.markSeen(ids) }
        }
    ]
}

extension Workspace {
    fileprivate var targetNotices: [Notice] { targets.flatMap { library.notices(of: $0.id) } }
}
