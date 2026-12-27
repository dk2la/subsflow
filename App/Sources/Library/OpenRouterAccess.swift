import Foundation
import Observation
import SubsflowCore

/// How this device reads Receipts, the OpenRouter key and model, and the Receipts being sent one by one. Part of
/// `Library`. What may be sent is decided in the core.
@Observable
final class OpenRouterAccess {
    private(set) var settings = ReadingSettings()
    private(set) var hasKey = false
    /// Why the last change to the settings failed.
    private(set) var problem: String?
    /// Why the key can't be looked up.
    private(set) var keyProblem: String?
    /// The unreadable Receipts being sent now, by their link.
    private(set) var sending: Set<URL> = []
    /// Why sending each of them failed, by its link.
    private(set) var sendingProblems: [URL: String] = [:]
    /// What became of a Receipt that left the review list without a Finding.
    private(set) var outcomeNote: String?
    /// Loads everything on screen again after a change.
    @ObservationIgnored var changed: () async -> Void = {}
    @ObservationIgnored private var core: Subsflow

    init(core: Subsflow) { self.core = core }

    /// Goes on with another core on the same data.
    func use(_ core: Subsflow) { self.core = core }

    func reload() async {
        settings = await core.readingSettings()
        do {
            (hasKey, keyProblem) = (try await core.hasOpenRouterKey(), nil)
        } catch {
            (hasKey, keyProblem) = (false, error.localizedDescription)
        }
    }

    // MARK: Settings

    func choose(_ reader: ReaderChoice) async { await change { try await self.core.chooseReader(reader) } }

    func sendUnreadable(automatically isOn: Bool) async {
        await change { try await self.core.sendUnreadableToOpenRouter(automatically: isOn) }
    }

    func choose(_ model: OpenRouterModel) async { await change { await self.core.chooseOpenRouterModel(model.id) } }

    /// Throws if OpenRouter refuses the key or it can't be kept.
    func save(_ key: Secret) async throws {
        try await core.saveOpenRouterKey(key)
        await change {}
    }

    func removeKey() async throws {
        // Its settings may have changed even if the key couldn't be removed.
        do { try await core.removeOpenRouterKey() } catch {
            await change {}
            throw error
        }
        await change {}
    }

    func models() async throws -> [OpenRouterModel] { try await core.openRouterModels() }

    private func change(_ work: () async throws -> Void) async {
        problem = nil
        do { try await work() } catch { problem = error.localizedDescription }
        await changed()
    }

    // MARK: One Receipt

    func send(_ receipt: UnreadableReceipt) {
        guard sending.insert(receipt.link).inserted else { return }
        (sendingProblems[receipt.link], outcomeNote) = (nil, nil)
        Task {
            do {
                let outcome = try await core.readWithOpenRouter(receipt.emailID, in: receipt.mailbox)
                switch outcome {
                case .receipts([]): outcomeNote = "“\(receipt.subject)” shows nothing that renews, so it left this list."
                case .receipts: break
                case .unreadable: sendingProblems[receipt.link] = "OpenRouter couldn't read it either."
                }
            } catch {
                sendingProblems[receipt.link] = error.localizedDescription
            }
            await changed()
            sending.remove(receipt.link)
        }
    }
}
