extension Category {
    /// The Category to start from for a service with this name. A name that says nothing gives Entertainment, or Work
    /// for a Usage-based Service. The owner can always choose another one.
    public static func suggested(for name: String, kind: ReceiptItem.Kind) -> Category {
        // With spaces around it, so that only whole words count: "Parenthood" has nothing to do with rent.
        let name = " \(serviceKey(name)) "
        let match = known.first { $0.words.contains { name.contains(" \($0) ") } }
        return match?.category ?? (kind == .usageBased ? .work : .entertainment)
    }

    /// In lower case and without accents, as in `serviceKey`. The first match counts, so names of several words that
    /// would otherwise match another Category belong in an earlier list.
    private static let known: [(category: Category, words: [String])] = [
        (
            .aiTools,
            [
                "ai", "openai", "chatgpt", "gpt", "anthropic", "claude", "copilot", "cursor", "midjourney", "perplexity",
                "openrouter", "gemini", "elevenlabs", "runway", "mistral", "replicate", "hugging face", "huggingface",
                "windsurf", "lovable", "suno",
            ]
        ),
        (
            .entertainment,
            [
                "netflix", "spotify", "youtube", "disney", "disney+", "hbo", "max", "hulu", "twitch", "deezer", "tidal",
                "audible", "kindle", "playstation", "xbox", "nintendo", "steam", "crunchyroll", "prime video",
                "paramount", "paramount+", "apple tv", "apple tv+", "apple music", "apple arcade", "music", "games",
                "cinema",
            ]
        ),
        (
            .home,
            [
                "rent", "mortgage", "landlord", "utilities", "utility", "electricity", "electric", "energy", "gas",
                "water", "heating", "internet", "broadband", "fiber", "fibre", "insurance", "vodafone", "telekom",
                "ikea", "hellofresh", "nest", "cleaning",
            ]
        ),
        (
            .work,
            [
                "github", "gitlab", "google one", "google workspace", "google cloud", "microsoft 365", "office 365",
                "adobe", "creative cloud", "figma", "notion", "slack", "linear", "zoom", "dropbox", "icloud", "1password",
                "linkedin", "canva", "grammarly", "jetbrains", "aws", "amazon web services", "azure", "cloudflare",
                "digitalocean", "hetzner", "vercel", "netlify", "supabase", "sentry", "twilio", "hosting", "domains",
            ]
        ),
    ]
}
