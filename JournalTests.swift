import XCTest
@testable import SolaceCore

final class JournalTests: XCTestCase {
    func testSuggestedGoals() {
        XCTAssertEqual(Focus.suggested(for: "I want more fiber and protein"), [.protein, .fiber])
        XCTAssertTrue(Focus.suggested(for: "More consistent meals").isEmpty)
    }
    func testEstimateUsesQuantities() throws {
        let result = try XCTUnwrap(MealEstimator.estimate("Two eggs and one tortilla"))
        XCTAssertEqual(try XCTUnwrap(result.calories), 282.5, accuracy: 0.1)
    }
    func testGrams() throws {
        let result = try XCTUnwrap(MealEstimator.estimate("100g rice"))
        XCTAssertEqual(try XCTUnwrap(result.calories), 130, accuracy: 0.01)
    }
    func testFractionalMilkEstimates() throws {
        let half = try XCTUnwrap(MealEstimator.estimate("half a cup of whole milk")?.calories)
        let quarter = try XCTUnwrap(MealEstimator.estimate("1/4 cup of whole milk")?.calories)
        XCTAssertEqual(half, 74.42, accuracy: 0.01)
        XCTAssertEqual(quarter, 37.21, accuracy: 0.01)
    }
    func testExplicitMealPeriodOverridesTime() {
        let meal = Meal(description: "For breakfast I had two eggs", nutrition: Nutrition())
        XCTAssertEqual(meal.mealPeriod, "Breakfast")
        let lunch = Meal(description: "Lunch was soup", nutrition: Nutrition())
        XCTAssertEqual(lunch.mealPeriod, "Lunch")
    }
    func testExplicitPeriodWinsOverLoggingTime() {
        let evening = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 19))!
        let period = MealPeriod.explicit(in: "For breakfast I had eggs and toast")
        let meal = Meal(date: evening, description: "Eggs and toast", nutrition: Nutrition(), period: period ?? .at(evening))
        XCTAssertEqual(meal.mealPeriod, "Breakfast")
        XCTAssertEqual(MealPeriod.explicit(in: "I had soup for lunch"), .lunch)
        XCTAssertEqual(MealPeriod.explicit(in: "Dinner was rice"), .dinner)
        XCTAssertNil(MealPeriod.explicit(in: "I had eggs and toast"))
        XCTAssertEqual(MealPeriod.at(evening), .dinner)
    }
    func testCoachRequestsAreNotMeals() {
        XCTAssertEqual(CoachIntent.classify("Yeah can you give me some portion guidance"), .portions)
        XCTAssertEqual(CoachIntent.classify("Yes", awaitingPortions: true), .portions)
        XCTAssertEqual(CoachIntent.classify("How am I doing today?"), .summary)
        XCTAssertEqual(CoachIntent.classify("What should I have for dinner?"), .clarify)
        XCTAssertEqual(CoachIntent.classify("I had two eggs and a tortilla"), .meal)
    }
    func testMealAdviceAndFollowUp() {
        XCTAssertTrue(CoachIdeas.isRequest("Can you give me some advice on what I should have for dinner", continuing: false))
        XCTAssertTrue(CoachIdeas.isRequest("Just ideas that would fit in with my goals", continuing: true))
        XCTAssertFalse(CoachIdeas.isRequest("I had two eggs", continuing: true))
        let reply = CoachIdeas.reply(text: "Something vegan and quick", recentUserMessages: ["What should I have for dinner?"],
                                     previousReply: nil, focuses: [.protein, .fiber], totals: Nutrition(), targets: Nutrition())
        XCTAssertTrue(reply.contains("Bean and vegetable tacos"))
        XCTAssertFalse(reply.contains("Salmon"))
    }
    func testUnknownRemainsUnknown() {
        XCTAssertNil(MealEstimator.estimate("a mysterious dish"))
        XCTAssertNil(Nutrition.total([Nutrition()]).protein)
    }
    func testCorrectMilkPortionPreservesOtherFoodsAndIdentity() throws {
        let meal = Meal(description: "Coffee with half a cup of whole milk and collagen",
                        nutrition: Nutrition(calories: 150, protein: 12, fiber: 0, saturatedFat: 3))
        let updated = try XCTUnwrap(MealEstimator.correctedMeal(
            "Actually I had 1/4 cup of milk", meals: [meal]))
        XCTAssertEqual(updated.id, meal.id)
        XCTAssertEqual(updated.date, meal.date)
        XCTAssertEqual(updated.description, "Coffee with 1/4 cup of whole milk and collagen")
        XCTAssertEqual(try XCTUnwrap(updated.nutrition.calories), 150 - 61 * 0.61, accuracy: 0.01)
        XCTAssertTrue(updated.estimated)
    }
    func testAmbiguousCorrectionsDoNotChangeMeals() {
        let meals = ["Coffee with half a cup of milk", "Oats with half a cup of milk"].map {
            Meal(description: $0, nutrition: Nutrition(calories: 100))
        }
        XCTAssertNil(MealEstimator.correctedMeal("Actually 1/4 cup of milk", meals: meals))
        XCTAssertNil(MealEstimator.correctedMeal("Should I have 1/4 cup of milk?", meals: [meals[0]]))
    }
    func testCorrectionPreservesUnknownNutrition() throws {
        let meal = Meal(description: "Coffee with 1/2 cup milk", nutrition: Nutrition(calories: 80))
        let updated = try XCTUnwrap(MealEstimator.correctedMeal("Change milk to a quarter cup", meals: [meal]))
        XCTAssertNil(updated.nutrition.protein)
        XCTAssertEqual(try XCTUnwrap(updated.nutrition.calories), 80 - 61 * 0.61, accuracy: 0.01)
    }
}
