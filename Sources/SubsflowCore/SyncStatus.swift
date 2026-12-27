/// Whether changes reach the owner's other devices.
public enum SyncStatus: Hashable, Sendable {
    case on
    case off(Reason)

    public enum Reason: Hashable, Sendable {
        /// This build of the app has no iCloud container, such as an unsigned one.
        case notSetUp
        case signedOut
        /// The device doesn't allow the app to use iCloud, such as through Screen Time.
        case restricted
        /// The account exists but can't be used right now.
        case unavailable
        case offline
        /// iCloud's own description of what went wrong.
        case failing(String)
    }
}

/// What is known about syncing, from which its status follows.
public struct SyncHealth: Sendable {
    public enum Account: Hashable, Sendable {
        case available, signedOut, restricted, unavailable
    }

    public enum Step: Hashable, Sendable, CaseIterable {
        case settingUp, receiving, sending
    }

    /// Nil until it is known.
    public var account: Account?
    public var isOnline = true
    private var problems: [Step: String] = [:]

    public init() {}

    /// Records how a step ended. A problem lasts until the same step succeeds.
    public mutating func finished(_ step: Step, problem: String?) { problems[step] = problem }

    public var status: SyncStatus {
        switch account {
        case .signedOut: .off(.signedOut)
        case .restricted: .off(.restricted)
        case .unavailable: .off(.unavailable)
        case .available, nil:
            if !isOnline {
                .off(.offline)
            } else if let problem = Step.allCases.lazy.compactMap({ problems[$0] }).first {
                .off(.failing(problem))
            } else {
                .on
            }
        }
    }
}
