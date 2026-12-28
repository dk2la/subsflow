import SubsflowCore

extension AppAction {
    static let mergeActions: [AppAction] = [merge]

    /// Only Subscriptions can be selected, so nothing else can be merged.
    static let merge = AppAction(
        title: "Merge Subscriptions…", group: .subscription, icon: .merge,
        isAvailable: { $0.isListInUse && $0.selected.count == 2 }
    ) { $0.mergeSelected() }
}

extension Workspace {
    fileprivate func mergeSelected() {
        let ids = selected.map(\.id)
        guard ids.count == 2 else { return }
        attempt { [self] in
            let merge = try await library.merge(of: ids[0], ids[1])
            present { [self] in
                MergeDialog(
                    merge, library: library,
                    merged: { id in
                        self.clearSelection()
                        self.open(id)
                    }, close: dismiss)
            }
        }
    }
}
