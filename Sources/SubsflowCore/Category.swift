/// The area of life something paid for belongs to. The raw values are stored, so they never change.
public enum Category: String, Hashable, Sendable, CaseIterable {
    case entertainment, work, aiTools, home

    /// As it is written everywhere, such as `AI Tools`.
    public var name: String {
        switch self {
        case .entertainment: "Entertainment"
        case .work: "Work"
        case .aiTools: "AI Tools"
        case .home: "Home"
        }
    }
}
