import Foundation

/// Which cancellation link a Subscription has.
public enum CancellationLink: Hashable, Sendable {
    /// The one the app knows for a service with this name, if it knows one.
    case known
    /// One the owner entered.
    case own(WebLink)
    /// The owner removed the link.
    case removed

    /// From what the owner typed for a Subscription with this name. Nil if it isn't a web address. Empty text
    /// means no link.
    public init?(typed text: String, for name: String) {
        let known = Self.knownPage(for: name)
        if text.allSatisfy(\.isWhitespace) {
            self = known == nil ? .known : .removed
        } else if let link = WebLink(text) {
            self = link == known ? .known : .own(link)
        } else {
            return nil
        }
    }

    /// The page this link opens for a Subscription with the given name.
    public func page(for name: String) -> WebLink? {
        switch self {
        case .known: Self.knownPage(for: name)
        case .own(let link): link
        case .removed: nil
        }
    }
}

extension SubscriptionDetails {
    /// Where the owner cancels with the provider. Opening it changes nothing in the app.
    public var cancellationPage: WebLink? { cancellationLink.page(for: name) }
}

/// The address of a web page, and nothing else that a device could open.
public struct WebLink: Hashable, Sendable {
    public let url: URL

    /// Reads an address such as `https://streamly.example/cancel` or `streamly.example/cancel`. Nil if it isn't one,
    /// or if it contains a user name or password.
    public init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasScheme = text.contains("://")
        guard !text.contains(where: \.isWhitespace),
            let url = URL(string: hasScheme ? text : "https://" + text),
            ["http", "https"].contains(url.scheme?.lowercased()), url.user() == nil, url.password() == nil,
            let host = url.host(), host.wholeMatch(of: /[^.]+(\.[^.]+)+\.?/) != nil
        else { return nil }
        self.url = url
    }

    public var text: String { url.absoluteString }
}
