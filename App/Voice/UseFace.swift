import AppIntents
import Faces
import Foundation

/// A watch face by its name.
struct FaceEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Watch face"
    static let defaultQuery = FaceQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct FaceQuery: EntityQuery {
    @MainActor
    func entities(for ids: [String]) async throws -> [FaceEntity] {
        try await suggestedEntities().filter { ids.contains($0.id) }
    }

    @MainActor
    func suggestedEntities() async throws -> [FaceEntity] {
        LinkModel.shared.faces.designs.map { FaceEntity(id: $0.id, name: $0.name) }
    }
}

struct UseFace: AppIntent {
    static let title: LocalizedStringResource = "Use watch face"
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Face")
    var face: FaceEntity

    static var parameterSummary: some ParameterSummary { Summary("Use \(\.$face)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        // Not on a watch that shows none, and not on the made-up one.
        guard !Book.shared.isSample, LinkModel.shared.watchID != nil, Book.shared.takesFaces else { throw WatchAway() }
        Book.shared.use(face: face.id)
        await Book.shared.faces.settle()
        let step = Book.shared.faces.step(of: face.id, app: Book.shared.faceApp, now: .now)
        return .result(dialog: "\(words(step))")
    }

    @MainActor
    private func words(_ step: FacesModel.Step) -> String {
        switch step {
        case .onWatch: "\(face.name) is on your watch."
        case .soon: "\(face.name) is on your watch within 5 minutes."
        case .raise: "Raise your wrist to see \(face.name)."
        case .choose: Book.shared.faceHint ?? "Choose it on your watch."
        default: "\(face.name) goes to your watch when it connects."
        }
    }
}
