import Foundation
import TextCatalogKit
import Translation

/// Apple's translation, made on this Mac.
nonisolated enum AppleTranslation {
    enum Status: Sendable { case installed, needsDownload, unsupported }

    static let english = Locale.Language(identifier: "en")

    @concurrent static func status(_ language: String) async -> Status {
        switch await LanguageAvailability(preferredStrategy: .highFidelity).status(from: english, to: Locale.Language(identifier: language)) {
        case .installed: .installed
        case .supported: .needsDownload
        default: .unsupported
        }
    }

    /// The parts the app fills in are marked to be left alone.
    @concurrent static func translate(_ text: String, to language: String) async throws -> String {
        let session = TranslationSession(installedSource: english, target: Locale.Language(identifier: language), preferredStrategy: .highFidelity)
        return try await session.translate(marked(text)).targetText
    }

    static func marked(_ text: String) -> AttributedString {
        var marked = AttributedString()
        for piece in Placeholders.pieces(of: text) {
            var part = AttributedString(piece.text)
            if piece.isPlaceholder { part.translation.skipsTranslation = true }
            marked += part
        }
        return marked
    }
}
