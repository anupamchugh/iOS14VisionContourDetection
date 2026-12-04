import FoundationModels
import Testing
@testable import ContourLabKit

struct PantryChefTests {
    @Test func listsFoodFromThePhotoAndCleansTheList() async throws {
        let model = ScriptedModel([[#"{"items": ["Eggs", "spinach", "eggs", " Feta.", "2 lemons"]}"#]])
        let items = try await PantryChef(model: model).foodItems(in: try ContourCounterTests.coins())

        #expect(items == ["eggs", "spinach", "feta"])
        #expect(model.requests[0].promptTexts == ["List all food items in this photo."])
        #expect(model.requests[0].promptImageCount == 1)
    }

    @Test func dropsRecipeIdeasThatUseUnlistedFood() async throws {
        let ideas = #"""
        {"ideas": [
          {"title": "Spinach omelette", "uses": ["eggs", "Spinach"]},
          {"title": "Chicken salad", "uses": ["chicken", "spinach"]},
          {"title": "Feta scramble", "uses": ["eggs", "feta"]}
        ]}
        """#
        let model = ScriptedModel([[ideas]])

        let kept = try await PantryChef(model: model).recipes(using: ["eggs", "spinach", "feta"])

        #expect(kept.map(\.title) == ["Spinach omelette", "Feta scramble"])
        #expect(model.requests[0].promptImageCount == 0)
    }

    @Test func groundingDropsEmptyUsesAndTitlesWithDigits() {
        let ideas = [
            RecipeIdea(title: "Toast", uses: []),
            RecipeIdea(title: "3-egg omelette", uses: ["eggs"]),
            RecipeIdea(title: "Boiled eggs", uses: ["eggs"])
        ]
        #expect(PantryChef.grounded(ideas, items: ["eggs"]).map(\.title) == ["Boiled eggs"])
    }
}
