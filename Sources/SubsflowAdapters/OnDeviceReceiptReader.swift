import Foundation
import FoundationModels
import NaturalLanguage
import SubsflowCore

/// Reads Receipts with Apple's on-device model. Nothing leaves the device.
public struct OnDeviceReceiptReader: ReceiptReader {
    private var model: SystemLanguageModel { .default }

    public init() {}

    public func checkReady() async throws {
        guard case .unavailable(let reason) = model.availability else { return }
        let message =
            switch reason {
            case .appleIntelligenceNotEnabled:
                "Apple Intelligence is off. Turn it on in Settings > Apple Intelligence & Siri."
            case .modelNotReady:
                "Apple Intelligence isn't ready: its model is still downloading or being prepared. Keep this device on power and Wi-Fi, and try again later."
            case .deviceNotEligible:
                "This device doesn't support Apple Intelligence."
            @unknown default:
                "Apple Intelligence isn't available at the moment."
            }
        throw ReceiptReaderError.notReady(message)
    }

    public func read(_ email: Email) async throws -> ReadingResult {
        guard !email.text.isEmpty else {
            return .couldNotRead(reason: "The email has no text. The details may be in an attachment or an image.")
        }
        if isInUnsupportedScript(email.header.subject + "\n" + email.text) { return Self.unsupportedLanguage }

        // Receipts are short once markup is removed. For a longer one, the beginning matters most.
        var length = 8_000
        while true {
            do {
                let session = LanguageModelSession(model: model, instructions: ExtractedReceipt.instructions)
                let response = try await session.respond(
                    to: ExtractedReceipt.prompt(for: email, maximumLength: length), generating: ExtractedReceipt.self,
                    options: GenerationOptions(samplingMode: .greedy))
                return response.content.result(receivedOn: email.header.date)
            } catch LanguageModelError.contextSizeExceeded where length > 1_000 {
                length /= 2
            } catch {
                return try Self.result(of: error)
            }
        }
    }

    private static let unsupportedLanguage = ReadingResult.couldNotRead(
        reason: "Apple's model doesn't support this language.")

    /// Tells an email the model can't read from a model that can't be used.
    private static func result(of error: any Error) throws -> ReadingResult {
        if error is CancellationError || Task.isCancelled { throw CancellationError() }
        switch error {
        case SystemLanguageModel.Error.assetsUnavailable:
            throw ReceiptReaderError.notReady("Apple Intelligence stopped being available. Try again later.")
        case LanguageModelError.rateLimited:
            throw ReceiptReaderError.notReady("Apple Intelligence is busy. Try again later.")
        case LanguageModelError.unsupportedLanguageOrLocale:
            return unsupportedLanguage
        case LanguageModelError.guardrailViolation, LanguageModelError.refusal:
            return .couldNotRead(reason: "Apple's model declined to read this email.")
        case LanguageModelError.contextSizeExceeded:
            return .couldNotRead(reason: "The email is too long for Apple's model.")
        default:
            // Also what the system does to an app in the background, which it doesn't always say.
            // The error's own text could quote the email.
            return .readerFailed(reason: "Apple's model failed on this email (\(type(of: error))).")
        }
    }

    /// Whether the email is mostly in an alphabet of a language the model doesn't support, such as Thai or
    /// Russian. Languages in the Latin alphabet are left to the model, because names and amounts make short
    /// Receipts easy to mistake for another language.
    private func isInUnsupportedScript(_ text: String) -> Bool {
        let letters = text.unicodeScalars.filter(\.properties.isAlphabetic)
        let latin = letters.count { $0.value < 0x0250 || (0x1E00...0x1EFF).contains($0.value) }
        guard letters.count > 2 * latin, let language = NLLanguageRecognizer.dominantLanguage(for: text) else {
            return false
        }
        let code = Locale.Language(identifier: language.rawValue).languageCode
        return !model.supportedLanguages.contains { $0.languageCode == code }
    }
}
