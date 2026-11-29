import Foundation
import FoundationModels

/// Apple's on-device model picks a category from a link's title (canvas: AI category suggestion).
/// The answer is held to the person's category names or "none", so it can't invent one. Runs on
/// the iPhone only; when Apple Intelligence isn't available (older iPhone, turned off, still
/// downloading) it answers nothing and the habit or last used category stays.
nonisolated struct AppleIntelligenceCategoryModel: CategoryModel {
    private static let none = "none"

    func pick(title: String, site: String, from names: [String]) async -> String? {
        guard SystemLanguageModel.default.isAvailable, !names.isEmpty else { return nil }
        do {
            let schema = try GenerationSchema(
                root: DynamicGenerationSchema(name: "Category", anyOf: names + [Self.none]),
                dependencies: []
            )
            let session = LanguageModelSession(instructions: """
                You sort saved web links into the person's own categories. \
                Answer with exactly one category name from the list. \
                Answer \(Self.none) when no category clearly fits.
                """)
            let prompt = """
                Link title: \(title)
                Website: \(site)
                Categories: \(names.joined(separator: ", "))
                """
            let response = try await session.respond(
                to: prompt, schema: schema, options: GenerationOptions(sampling: .greedy)
            )
            let answer = try response.content.value(String.self)
            return answer == Self.none ? nil : answer
        } catch {
            return nil
        }
    }
}
