extension CancellationLink {
    /// The page to cancel a well-known service. Only the whole name counts, because a wrong link is worse than none.
    static func knownPage(for name: String) -> WebLink? { pages[serviceKey(name)].flatMap(WebLink.init) }

    /// By `serviceKey`. Each page was checked against the provider's own help pages on 27 December 2026. Leave out
    /// any that can't be checked. Where the provider links to no page of its own for this, it is the help article
    /// with the steps.
    private static let pages: [String: String] = {
        let services: [(names: [String], page: String)] = [
            (["adobe", "adobe creative cloud", "creative cloud"], "https://account.adobe.com/plans"),
            (["amazon prime", "prime"], "https://www.amazon.com/mm/pipeline/cancellation"),
            (
                ["apple music", "apple tv", "apple tv+", "apple one", "apple arcade"],
                "https://account.apple.com/account/manage/section/subscriptions"
            ),
            (
                ["chatgpt", "chatgpt plus", "chatgpt pro"],
                "https://help.openai.com/en/articles/7232927-canceling-your-chatgpt-subscription"
            ),
            (["claude", "claude pro", "claude max"], "https://claude.ai/settings/billing"),
            (["dropbox", "dropbox plus"], "https://www.dropbox.com/account/billing"),
            (["google one"], "https://support.google.com/googleone/answer/9056360"),
            (["linkedin premium"], "https://www.linkedin.com/help/linkedin/answer/a545578"),
            (["microsoft 365"], "https://account.microsoft.com/services/microsoft365"),
            (["netflix"], "https://www.netflix.com/cancelplan"),
            (["spotify", "spotify premium"], "https://www.spotify.com/account/subscription/manage/"),
            (["youtube premium", "youtube music", "youtube music premium"], "https://www.youtube.com/paid_memberships"),
        ]
        return Dictionary(uniqueKeysWithValues: services.flatMap { service in service.names.map { ($0, service.page) } })
    }()
}
