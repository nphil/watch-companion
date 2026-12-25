import AppCore
import Foundation
import FoundationModels

/// Asks the iPhone's own language model what a notification is about, where that is not plain. Nothing leaves the iPhone.
struct NoticeJudge: Sendable {
    struct Finding: Sendable {
        /// Nil when nobody could tell.
        var kind: NoticeKind?
        /// How it was found, for the journal.
        var way: String
    }

    private static let patience = Duration.seconds(8)
    /// It sorts what others wrote, so it may read things it would not write.
    private let model = SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)

    /// Without it only clear cases and well-known apps are sorted.
    var hasModel: Bool { model.isAvailable }

    func kind(of notice: PhoneNotice, _ corrections: [NoticeBoard.Entry]) async -> Finding {
        if let kind = NoticeSorter.known(notice) { return Finding(kind: kind, way: "plain") }
        let guess = NoticeSorter.guess(notice)
        guard hasModel else { return Finding(kind: guess, way: "guess, no model") }
        do {
            let answer = try await ask(NoticePrompt.question(notice), NoticePrompt.instructions(corrections))
            if let kind = NoticePrompt.kind(in: answer) { return Finding(kind: kind, way: "model") }
            return Finding(kind: guess, way: "guess, the model named no kind")
        } catch {
            let code = error as NSError
            return Finding(kind: guess, way: "guess, \(code.domain) \(code.code)")
        }
    }

    /// A conversation of its own for each: what one says must not lead the next.
    private func ask(_ question: String, _ instructions: String) async throws -> String {
        let model = model
        return try await withThrowingTaskGroup(of: String.self) { group in
            group.addTask {
                let session = LanguageModelSession(model: model, instructions: instructions)
                let options = GenerationOptions(temperature: 0, maximumResponseTokens: 12)
                return try await session.respond(to: question, options: options).content
            }
            group.addTask {
                try await Task.sleep(for: Self.patience)
                throw CancellationError()
            }
            defer { group.cancelAll() }
            return try await group.next() ?? ""
        }
    }
}
