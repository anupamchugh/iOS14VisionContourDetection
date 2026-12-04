import CoreGraphics
import Foundation
import FoundationModels

/// The food the model saw in a fridge or pantry photo.
@Generable
public struct FoodItems: Equatable {
    @Guide(description: "Each different food item visible in the photo, as a short lowercase name such as eggs or spinach. No quantities.")
    public var items: [String]
}

/// One recipe idea and the listed food it needs.
@Generable
public struct RecipeIdea: Equatable, Sendable {
    @Guide(description: "A short recipe name with no numbers.")
    public var title: String
    @Guide(description: "The food items this recipe uses, each copied exactly from the list given.")
    public var uses: [String]
}

@Generable
struct RecipeIdeas {
    @Guide(.count(3))
    var ideas: [RecipeIdea]
}

/// Photo of a fridge or pantry in, recipe ideas out. The model lists the food it sees; code keeps that list;
/// the model then suggests recipes, and code drops any idea that needs food the list doesn't have.
public struct PantryChef: Sendable {
    private let model: any LanguageModel

    /// Nil when Apple Intelligence isn't available.
    public init?() {
        guard case .available = SystemLanguageModel.default.availability else { return nil }
        self.init(model: SystemLanguageModel.default)
    }

    init(model: some LanguageModel) {
        self.model = model
    }

    /// The food items in `image`, lowercased, without repeats or anything holding a digit.
    public func foodItems(in image: CGImage) async throws -> [String] {
        // One-shot: each photo is read on its own; nothing carries over to the next one.
        let session = LanguageModelSession(model: model)
        let response = try await session.respond(generating: FoodItems.self, options: GenerationOptions(samplingMode: .greedy)) {
            "List all food items in this photo."
            Attachment(image)
        }
        return Self.cleaned(response.content.items)
    }

    /// Up to three recipe ideas that use only `items`.
    public func recipes(using items: [String]) async throws -> [RecipeIdea] {
        guard !items.isEmpty else { return [] }
        // One-shot: the list is the whole input; the photo is not sent again.
        let session = LanguageModelSession(model: model, instructions: """
            Suggest recipe ideas that use only the food items listed. Pantry staples such as salt, pepper, oil \
            and water are not listed and must not be named. In uses, copy each item exactly as it is written in the list.
            """)
        let response = try await session.respond(generating: RecipeIdeas.self) {
            "Food items: \(items.joined(separator: ", "))"
            "Suggest three recipe ideas."
        }
        return Self.grounded(response.content.ideas, items: items)
    }

    /// Keeps only ideas whose every item is on the list, with a title free of digits.
    static func grounded(_ ideas: [RecipeIdea], items: [String]) -> [RecipeIdea] {
        let listed = Set(items.map(normalized))
        return ideas.filter { idea in
            !idea.uses.isEmpty
                && idea.uses.allSatisfy { listed.contains(normalized($0)) }
                && ModelText.withoutNumbers(idea.title) != nil
        }
    }

    static func cleaned(_ items: [String]) -> [String] {
        var seen = Set<String>()
        return items.map(normalized).filter { !$0.isEmpty && $0.rangeOfCharacter(from: .decimalDigits) == nil && seen.insert($0).inserted }
    }

    private static func normalized(_ item: String) -> String {
        item.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)).lowercased()
    }
}
