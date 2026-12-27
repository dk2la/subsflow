import Foundation

/// A tracked Usage-based Service. What it cost is in its Charges.
public struct UsageBasedService: Hashable, Sendable, Identifiable {
    /// Never changes, and is the same on every device.
    public let id: UUID
    /// What the owner can edit. Anything only the core changes belongs next to it, not in it.
    public var details: UsageBasedServiceDetails
    /// The Findings whose Receipts are for it, starting with the one it was confirmed from. Empty if the owner entered
    /// it by hand.
    public var sources: [ItemSource]

    /// The Finding it was confirmed from.
    public var source: ItemSource? { sources.first }

    public init(id: UUID = UUID(), details: UsageBasedServiceDetails, source: ItemSource? = nil) {
        self.id = id
        self.details = details
        sources = source.map { [$0] } ?? []
    }
}

/// The details of a Usage-based Service that the owner enters and edits.
public struct UsageBasedServiceDetails: Hashable, Sendable {
    public enum Problem: Hashable, Sendable {
        /// The name is blank.
        case name
    }

    public var name: String
    public var category: Category

    public init(name: String, category: Category) {
        self.name = name
        self.category = category
    }

    /// What must change before these details can be saved.
    public var problems: Set<Problem> { trimmedName.isEmpty ? [.name] : [] }

    /// The details as they are saved. Throws if there are problems.
    func checked() throws -> UsageBasedServiceDetails {
        guard problems.isEmpty else { throw UsageBasedServiceError.invalid(problems) }
        return UsageBasedServiceDetails(name: trimmedName, category: category)
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// All tracked Usage-based Services at one moment.
public struct UsageBasedServiceList: Hashable, Sendable {
    /// In name order.
    private let all: [UsageBasedService]

    init(_ all: [UsageBasedService]) {
        self.all = all.sorted { a, b in
            let names = a.details.name.localizedStandardCompare(b.details.name)
            return names == .orderedSame ? a.id.uuidString < b.id.uuidString : names == .orderedAscending
        }
    }

    /// A list with nothing in it.
    public init() { self.init([]) }

    public subscript(id: UsageBasedService.ID) -> UsageBasedService? { all.first { $0.id == id } }

    /// The number in a Category, or in all of them.
    public func count(in category: Category?) -> Int { matching(category: category).count }

    /// Those in a Category, or in all of them, in name order.
    /// - Parameter search: part of a name. Case and accents don't matter.
    public func matching(category: Category? = nil, search: String = "") -> [UsageBasedService] {
        let search = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return all.filter {
            (category == nil || $0.details.category == category)
                && (search.isEmpty || $0.details.name.localizedStandardContains(search))
        }
    }
}

public enum UsageBasedServiceError: Error, Equatable {
    case notFound
    case invalid(Set<UsageBasedServiceDetails.Problem>)
}

extension UsageBasedServiceError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notFound: "This Usage-based Service no longer exists."
        case .invalid: "The name is missing."
        }
    }
}
