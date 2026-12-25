// The iPhone's own language model: only what the app uses.
public final class SystemLanguageModel: Sendable {
    public struct UseCase: Sendable { public static let general = UseCase() }
    public struct Guardrails: Sendable { public static let permissiveContentTransformations = Guardrails() }
    public init(useCase: UseCase = .general, guardrails: Guardrails) {}
    public var isAvailable: Bool { false }
}

public struct GenerationOptions: Sendable {
    public init(temperature: Double? = nil, maximumResponseTokens: Int? = nil) {}
}

public final class LanguageModelSession: Sendable {
    public struct Response<Content> { public let content: Content }
    public init(model: SystemLanguageModel, instructions: String? = nil) {}
    public nonisolated(nonsending) func respond(to prompt: String, options: GenerationOptions = GenerationOptions()) async throws
        -> Response<String> { Response(content: "") }
}
