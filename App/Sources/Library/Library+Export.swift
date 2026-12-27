import Foundation
import SubsflowCore

extension Library {
    /// A CSV file, ready to be saved.
    func export(_ export: Export) async throws -> Data { try await core.export(export) }
}
