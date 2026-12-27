/// The area of life something paid for belongs to. The raw values are stored, so they never change.
public enum Category: String, Hashable, Sendable, CaseIterable {
    case entertainment, work, aiTools, home
}
