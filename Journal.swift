import Foundation

enum Focus: String, Codable, CaseIterable, Identifiable {
    case calories, protein, fiber, saturatedFat, portions
    var id: String { rawValue }
    var title: String {
        switch self {
        case .calories: return "Calories"
        case .protein: return "Protein"
        case .fiber: return "Fiber"
        case .saturatedFat: return "Saturated fat"
        case .portions: return "Portion awareness"
        }
    }
    var unit: String { self == .calories ? "kcal" : "g" }
    static func suggested(for text: String) -> [Focus] {
        let words = text.lowercased()
        let terms: [(Focus, [String])] = [
            (.calories, ["calorie", "weight loss", "lose weight", "deficit", "maintenance"]),
            (.protein, ["protein"]), (.fiber, ["fiber", "fibre"]),
            (.saturatedFat, ["saturated fat", "cholesterol"]),
            (.portions, ["portion", "serving", "plate"])
        ]
        return terms.filter { $0.1.contains(where: words.contains) }.map(\.0)
    }
}

struct Nutrition: Codable, Equatable {
    var calories: Double? = nil
    var protein: Double? = nil
    var fiber: Double? = nil
    var saturatedFat: Double? = nil
    subscript(_ focus: Focus) -> Double? {
        get {
            switch focus {
            case .calories: return calories
            case .protein: return protein
            case .fiber: return fiber
            case .saturatedFat: return saturatedFat
            case .portions: return nil
            }
        }
        set {
            switch focus {
            case .calories: calories = newValue
            case .protein: protein = newValue
            case .fiber: fiber = newValue
            case .saturatedFat: saturatedFat = newValue
            case .portions: break
            }
        }
    }
    static func total(_ values: [Nutrition]) -> Nutrition {
        var result = Nutrition()
        for focus in Focus.allCases where focus != .portions {
            let known = values.compactMap { $0[focus] }
            result[focus] = known.isEmpty ? nil : known.reduce(0, +)
        }
        return result
    }
}

enum MealPeriod: String, Codable, CaseIterable, Identifiable {
    case breakfast = "Breakfast", brunch = "Brunch", lunch = "Lunch", dinner = "Dinner", snack = "Snack"
    var id: String { rawValue }

    static func explicit(in text: String) -> MealPeriod? {
        let lower = text.lowercased()
        let names = "breakfast|brunch|lunch|dinner|supper|snack"
        let patterns = [
            #"\b(?:for|as|my)\s+(?:an?\s+)?("# + names + #")\b"#,
            #"\b("# + names + #")\s*(?:was\b|is\b|:)"#,
            #"\b(?:was|as)\s+(?:my\s+)?("# + names + #")\s*[.!]?$"#
        ]
        for pattern in patterns {
            if let match = (try? NSRegularExpression(pattern: pattern))?.firstMatch(
                in: lower, range: NSRange(lower.startIndex..., in: lower)) {
                let name = (lower as NSString).substring(with: match.range(at: 1))
                return name == "supper" ? .dinner : MealPeriod(rawValue: name.capitalized)
            }
        }
        return nil
    }
    static func at(_ date: Date) -> MealPeriod {
        let hour = Calendar.current.component(.hour, from: date)
        return hour < 11 ? .breakfast : hour < 16 ? .lunch : .dinner
    }
}

struct Meal: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    var description: String
    var nutrition: Nutrition
    var estimated = true
    var period: MealPeriod? = nil

    var mealPeriod: String {
        (period ?? MealPeriod.explicit(in: description) ?? .at(date)).rawValue
    }
}

enum CoachTopic: String, Codable {
    case ideas
}

struct CoachMessage: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    var isCoach: Bool
    var text: String
    var mealID: UUID? = nil
    var topic: CoachTopic? = nil
}

struct CheckIn: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    var energy: String
    var hunger: String
    var notes: String
    var weight: Double?
}

struct Journal: Codable {
    var focuses: [Focus] = [.calories, .protein, .fiber, .saturatedFat]
    var targets = Nutrition(calories: 1600, protein: 90, fiber: 28, saturatedFat: 12)
    var coachingNote = ""
    var meals: [Meal] = []
    // Optional for compatibility with journals saved before conversations were added.
    var coachMessages: [CoachMessage]? = nil
    var checkIns: [CheckIn] = []
    var offerPortions = true
    var adaptivePrompts = true
    var progressStyle = "Bars"
    var completedSetup = false
}

// Routes common conversational requests before attempting to log food.
enum CoachIntent: Equatable {
    case portions, summary, edit, greeting, clarify, meal

    static func classify(_ text: String, awaitingPortions: Bool = false) -> CoachIntent {
        let lower = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let words = Set(lower.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty })
        if awaitingPortions && ["yes", "yeah", "sure", "please", "yep"].contains(lower.trimmingCharacters(in: .punctuationCharacters)) {
            return .portions
        }
        if words.contains("portion") || words.contains("portions") ||
            lower.contains("how much should") || lower.contains("serving size") {
            return .portions
        }
        if ["summary", "totals", "today", "daily totals"].contains(lower) ||
            lower.contains("my totals") || lower.contains("how am i doing") {
            return .summary
        }
        if ["edit", "correct", "actually"].contains(words.first ?? "") { return .edit }
        if ["hi", "hey", "hello", "thanks", "thank you", "thank you!"].contains(lower) { return .greeting }
        let question = lower.contains("?") || ["what", "how", "why", "can", "could", "should", "would"].contains(words.first ?? "")
        if question { return .clarify }
        if MealEstimator.estimate(lower) != nil ||
            lower.contains("i had ") || lower.contains("i ate ") || lower.contains("for breakfast") ||
            lower.contains("for lunch") || lower.contains("for dinner") {
            return .meal
        }
        return .clarify
    }
}

// Local suggestions use the selected goals and the current conversation.
enum CoachIdeas {
    static func isRequest(_ text: String, continuing: Bool) -> Bool {
        let lower = text.lowercased()
        if lower.contains("i had ") || lower.contains("i ate ") || lower.hasPrefix("log ") { return false }
        let cues = ["meal ideas", "food ideas", "some ideas", "just ideas", "suggest a meal",
                    "suggestions for", "what should i eat", "what should i have", "what to eat",
                    "what to have", "what i should have", "what i should eat", "recommend",
                    "advice on what", "ideas for", "ideas that", "meal suggestion"]
        if cues.contains(where: lower.contains) { return true }
        if continuing {
            return ["yes", "yeah", "sure", "please", "something", "instead", "another", "more",
                    "quick", "easy", "vegetarian", "vegan", "gluten", "dairy", "no ", "what about",
                    "for dinner", "for lunch", "for breakfast", "my goals"].contains(where: lower.contains)
        }
        return false
    }

    private struct Option {
        let name: String
        let detail: String
        let periods: Set<String>
        let plant: Bool
        let glutenFree: Bool
        let dairyFree: Bool
        let quick: Bool
        let protein: Bool
        let fiber: Bool
    }
    private static let options = [
        Option(name: "Salmon rice bowl", detail: "Salmon, rice, edamame and cucumber with lemon or gluten-free tamari", periods: ["lunch", "dinner"], plant: false, glutenFree: true, dairyFree: true, quick: true, protein: true, fiber: true),
        Option(name: "Lentil and tofu skillet", detail: "Lentils, tofu, peppers and spinach with a squeeze of lemon", periods: ["lunch", "dinner"], plant: true, glutenFree: true, dairyFree: true, quick: false, protein: true, fiber: true),
        Option(name: "Chicken and chickpea salad", detail: "Chicken, chickpeas, greens and tomatoes with a lemon vinaigrette", periods: ["lunch", "dinner"], plant: false, glutenFree: true, dairyFree: true, quick: true, protein: true, fiber: true),
        Option(name: "Bean and vegetable tacos", detail: "Black beans, peppers, salsa and avocado in corn tortillas", periods: ["lunch", "dinner"], plant: true, glutenFree: true, dairyFree: true, quick: true, protein: true, fiber: true),
        Option(name: "Turkey pasta", detail: "Lean turkey, tomato sauce, spinach and whole-wheat pasta", periods: ["dinner"], plant: false, glutenFree: false, dairyFree: true, quick: false, protein: true, fiber: true),
        Option(name: "Greek yogurt bowl", detail: "Greek yogurt, berries, oats and chia seeds", periods: ["breakfast", "lunch"], plant: false, glutenFree: true, dairyFree: false, quick: true, protein: true, fiber: true),
        Option(name: "Tofu breakfast scramble", detail: "Tofu, spinach and peppers with a side of fruit", periods: ["breakfast"], plant: true, glutenFree: true, dairyFree: true, quick: true, protein: true, fiber: true),
        Option(name: "Eggs and avocado toast", detail: "Eggs on whole-grain toast with avocado and tomato", periods: ["breakfast", "lunch"], plant: false, glutenFree: false, dairyFree: true, quick: true, protein: true, fiber: true)
    ]

    static func reply(text: String, recentUserMessages: [String], previousReply: String?,
                      focuses: [Focus], totals: Nutrition, targets: Nutrition) -> String {
        let context = (recentUserMessages.suffix(6) + [text]).joined(separator: " ").lowercased()
        let lower = text.lowercased()
        let periods = ["breakfast", "lunch", "dinner"]
        let period = periods.first(where: lower.contains)
            ?? recentUserMessages.reversed().compactMap { message in
                periods.first(where: message.lowercased().contains)
            }.first ?? "dinner"
        let plant = context.contains("vegan") || context.contains("vegetarian") || context.contains("no meat")
        let glutenFree = context.contains("gluten free") || context.contains("gluten-free") || context.contains("no gluten")
        let dairyFree = context.contains("dairy free") || context.contains("dairy-free") || context.contains("no dairy")
        let quick = context.contains("quick") || context.contains("easy") || context.contains("fast")
        let noFish = context.contains("no fish") || context.contains("no salmon") || plant
        let noChicken = context.contains("no chicken")
        let noSoy = context.contains("no soy") || context.contains("no tofu")
        let alternatives = lower.contains("another") || lower.contains("more ideas") || lower.contains("instead") ||
            lower.contains("something else")
        var choices = options.filter {
            $0.periods.contains(period) && (!plant || $0.plant) &&
            (!glutenFree || $0.glutenFree) && (!dairyFree || $0.dairyFree) &&
            (!noFish || !$0.name.lowercased().contains("salmon")) &&
            (!noChicken || !$0.name.lowercased().contains("chicken")) &&
            (!noSoy || !$0.detail.lowercased().contains("tofu") && !$0.detail.lowercased().contains("edamame"))
        }
        if choices.isEmpty {
            return "I don’t have a matching idea in my offline suggestions for those preferences. What ingredients do you have available?"
        }
        func score(_ option: Option) -> Int {
            var result = 0
            if focuses.contains(.protein) && option.protein { result += 2 }
            if focuses.contains(.fiber) && option.fiber { result += 2 }
            if quick && option.quick { result += 3 }
            if alternatives, let previousReply, previousReply.contains(option.name) { result -= 5 }
            return result
        }
        choices = choices.enumerated().sorted {
            score($0.element) == score($1.element) ? $0.offset < $1.offset : score($0.element) > score($1.element)
        }.map(\.element)
        if alternatives, let previousReply {
            let fresh = choices.filter { !previousReply.contains($0.name) }
            if !fresh.isEmpty { choices = fresh }
        }
        let selected = Array(choices.prefix(2))
        let intro = alternatives ? "Here are some other options." : "Here are some \(period) ideas that fit your preferences."
        let ideas = selected.map { "\($0.name) — \($0.detail)." }.joined(separator: "\n\n")
        let focusNote = focuses.contains(.fiber) && focuses.contains(.protein)
            ? " These pair protein sources with fiber-rich ingredients." : focuses.contains(.fiber) ? " These include fiber-rich ingredients." : focuses.contains(.protein) ? " These include protein sources." : ""
        var progressNote = ""
        if focuses.contains(.fiber), let value = totals.fiber, let target = targets.fiber, value < target {
            let remaining = Int((target - value).rounded())
            progressNote = " You have about \(remaining) g of fiber left toward your daily target, based on your logged estimates."
        }
        return intro + "\n\n" + ideas + focusNote + progressNote + " Want help choosing a portion?"
    }
}

// Small offline reference. All quantities and values are estimates.
enum MealEstimator {
    private struct Food {
        let names: [String]
        let gramsPerUnit: Double
        let per100: Nutrition
    }
    private static let foods: [Food] = [
        Food(names: ["beef and broccoli", "broccoli beef"], gramsPerUnit: 180, per100: Nutrition(calories: 170, protein: 13, fiber: 2, saturatedFat: 3)),
        Food(names: ["white rice", "jasmine rice", "rice"], gramsPerUnit: 158, per100: Nutrition(calories: 130, protein: 2.7, fiber: 0.4, saturatedFat: 0.1)),
        Food(names: ["egg", "eggs"], gramsPerUnit: 50, per100: Nutrition(calories: 143, protein: 12.6, fiber: 0, saturatedFat: 3.1)),
        Food(names: ["tortilla", "tortillas"], gramsPerUnit: 45, per100: Nutrition(calories: 310, protein: 8, fiber: 4, saturatedFat: 2)),
        Food(names: ["broccoli"], gramsPerUnit: 90, per100: Nutrition(calories: 35, protein: 2.4, fiber: 3.3, saturatedFat: 0.1)),
        Food(names: ["chicken breast", "chicken"], gramsPerUnit: 120, per100: Nutrition(calories: 165, protein: 31, fiber: 0, saturatedFat: 1)),
        Food(names: ["ground beef", "beef"], gramsPerUnit: 115, per100: Nutrition(calories: 200, protein: 26, fiber: 0, saturatedFat: 3.8)),
        Food(names: ["salmon"], gramsPerUnit: 120, per100: Nutrition(calories: 208, protein: 20, fiber: 0, saturatedFat: 3.1)),
        Food(names: ["pasta"], gramsPerUnit: 140, per100: Nutrition(calories: 158, protein: 5.8, fiber: 1.8, saturatedFat: 0.2)),
        Food(names: ["apple"], gramsPerUnit: 182, per100: Nutrition(calories: 52, protein: 0.3, fiber: 2.4, saturatedFat: 0)),
        Food(names: ["banana"], gramsPerUnit: 118, per100: Nutrition(calories: 89, protein: 1.1, fiber: 2.6, saturatedFat: 0.1)),
        Food(names: ["toast", "bread", "sourdough"], gramsPerUnit: 38, per100: Nutrition(calories: 265, protein: 9, fiber: 2.7, saturatedFat: 0.7)),
        Food(names: ["greek yogurt", "yogurt"], gramsPerUnit: 170, per100: Nutrition(calories: 73, protein: 10, fiber: 0, saturatedFat: 1.3)),
        Food(names: ["peanut butter"], gramsPerUnit: 16, per100: Nutrition(calories: 588, protein: 25, fiber: 6, saturatedFat: 10)),
        Food(names: ["olive oil", "oil"], gramsPerUnit: 13.5, per100: Nutrition(calories: 884, protein: 0, fiber: 0, saturatedFat: 14)),
        Food(names: ["whole milk", "milk"], gramsPerUnit: 244, per100: Nutrition(calories: 61, protein: 3.2, fiber: 0, saturatedFat: 1.9))
    ]
    static func isCorrection(_ text: String) -> Bool {
        let lower = text.lowercased()
        return ["actually", "correct", "change", "edit", "meant", "only had", "should be", "was really"].contains(where: lower.contains)
    }
    // Apply an explicit portion correction to an existing meal, preserving its other foods.
    static func correctedMeal(_ text: String, meals: [Meal]) -> Meal? {
        let lower = text.lowercased()
        guard isCorrection(text) else { return nil }
        let quantity = #"(?:\d+\s*/\s*\d+|\d+(?:\.\d+)?|half|quarter|one|two|three|four|a|an)"#
        let unit = #"(?:cups?|tablespoons?|tbsp|teaspoons?|tsp|grams?|g|slices?)"#
        let pattern = #"\b("# + quantity + #")\s*(?:of\s+)?(?:a\s+)?("# + unit + #")\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        func matches(_ value: String) -> [NSTextCheckingResult] {
            regex.matches(in: value, range: NSRange(value.startIndex..., in: value))
        }
        // Ignore the old amount in phrases such as "a quarter cup instead of half a cup".
        let newText = lower.components(separatedBy: "instead of").first!
            .components(separatedBy: "rather than").first!
        guard let replacement = matches(newText).last else { return nil }
        func amount(_ match: NSTextCheckingResult, in value: String) -> Double? {
            let raw = (value as NSString).substring(with: match.range(at: 1)).replacingOccurrences(of: " ", with: "")
            if raw.contains("/") {
                let parts = raw.split(separator: "/").compactMap { Double($0) }
                return parts.count == 2 && parts[1] != 0 ? parts[0] / parts[1] : nil
            }
            return Double(raw) ?? ["half": 0.5, "quarter": 0.25, "one": 1, "two": 2, "three": 3, "four": 4, "a": 1, "an": 1][raw]
        }
        func grams(_ match: NSTextCheckingResult, in value: String, food: Food) -> Double? {
            guard let count = amount(match, in: value), count > 0 else { return nil }
            let u = (value as NSString).substring(with: match.range(at: 2))
            let name = food.names[0]
            let cupWeights = ["whole milk": 244.0, "white rice": 158, "greek yogurt": 245, "pasta": 140, "broccoli": 90]
            let spoonWeights = ["whole milk": 15.25, "peanut butter": 16, "olive oil": 13.5, "greek yogurt": 15]
            let multiplier: Double?
            if u == "g" || u.hasPrefix("gram") { multiplier = 1 }
            else if u.hasPrefix("cup") { multiplier = cupWeights[name] }
            else if u == "tbsp" || u.hasPrefix("tablespoon") { multiplier = spoonWeights[name] }
            else if u == "tsp" || u.hasPrefix("teaspoon") { multiplier = spoonWeights[name].map { $0 / 3 } }
            else if u.hasPrefix("slice") && name == "toast" { multiplier = food.gramsPerUnit }
            else { multiplier = nil }
            guard let multiplier else { return nil }
            return count * multiplier
        }
        func containsName(_ name: String, in value: String) -> Bool {
            let p = #"\b"# + NSRegularExpression.escapedPattern(for: name) + #"\b"#
            return (try? NSRegularExpression(pattern: p))?.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) != nil
        }
        let namedFoods = foods.filter { food in food.names.contains { containsName($0, in: newText) } }
        var candidates: [(Meal, Food, NSTextCheckingResult, Double, Double)] = []
        for meal in meals {
            let description = meal.description.lowercased()
            for food in foods where namedFoods.isEmpty || namedFoods.contains(where: { $0.names == food.names }) {
                for match in matches(description) {
                    let tail = (description as NSString).substring(from: NSMaxRange(match.range))
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    let foodTail = tail.hasPrefix("of ") ? String(tail.dropFirst(3)).trimmingCharacters(in: .whitespaces) : tail
                    guard food.names.contains(where: { foodTail == $0 || foodTail.hasPrefix($0 + " ") || foodTail.hasPrefix($0 + ",") }),
                          let oldGrams = grams(match, in: description, food: food),
                          let newGrams = grams(replacement, in: newText, food: food),
                          oldGrams > 0, newGrams <= 5000 else { continue }
                    candidates.append((meal, food, match, oldGrams, newGrams))
                }
            }
        }
        guard candidates.count == 1, let (meal, food, match, oldGrams, newGrams) = candidates.first else { return nil }
        var updated = meal
        if let period = MealPeriod.explicit(in: text) { updated.period = period }
        let original = meal.description as NSString
        let replacementText = (newText as NSString).substring(with: replacement.range)
        // Match ranges are from lowercased text. Reject unusual Unicode length changes.
        guard original.length == (meal.description.lowercased() as NSString).length else { return nil }
        updated.description = original.replacingCharacters(in: match.range, with: replacementText)
        for focus in Focus.allCases where focus != .portions {
            if let total = meal.nutrition[focus], let per100 = food.per100[focus] {
                updated.nutrition[focus] = max(0, total + (newGrams - oldGrams) * per100 / 100)
            }
        }
        updated.estimated = true
        return updated
    }
    static func estimate(_ text: String) -> Nutrition? {
        let lower = text.lowercased() as NSString
        var ranges: [NSRange] = []
        var items: [Nutrition] = []
        for food in foods {
            let candidates = food.names.compactMap { name -> NSRange? in
                let pattern = "\\b" + NSRegularExpression.escapedPattern(for: name) + "\\b"
                return (try? NSRegularExpression(pattern: pattern))?.firstMatch(in: lower as String, range: NSRange(location: 0, length: lower.length))?.range
            }
            guard let match = candidates.max(by: { $0.length < $1.length }),
                  !ranges.contains(where: { NSIntersectionRange($0, match).length > 0 }) else { continue }
            ranges.append(match)
            let prefix = lower.substring(to: match.location)
            let pattern = #"(\d+\s*/\s*\d+|\d+(?:\.\d+)?|one|two|three|four|half|quarter|a|an)\s*(?:of\s+)?(?:a\s+)?(g|grams?|cups?|tbsp|tsp|tablespoons?|teaspoons?|large|slices?)?\s*(?:of\s+)?$"#
            var amount = 1.0
            var multiplier = food.gramsPerUnit
            if let regex = try? NSRegularExpression(pattern: pattern),
               let m = regex.firstMatch(in: prefix, range: NSRange(location: 0, length: (prefix as NSString).length)) {
                let ns = prefix as NSString
                let quantity = ns.substring(with: m.range(at: 1))
                let fraction = quantity.split(separator: "/").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                if fraction.count == 2, fraction[1] != 0 { amount = fraction[0] / fraction[1] }
                else { amount = Double(quantity) ?? ["one":1, "two":2, "three":3, "four":4, "half":0.5, "quarter":0.25, "a":1, "an":1][quantity] ?? 1 }
                let unit = m.range(at: 2).location == NSNotFound ? "" : ns.substring(with: m.range(at: 2))
                if unit == "g" || unit.hasPrefix("gram") { multiplier = 1 }
                else if unit == "tbsp" || unit.hasPrefix("tablespoon") { multiplier = 16 }
                else if unit == "tsp" || unit.hasPrefix("teaspoon") { multiplier = 5 }
            }
            let factor = amount * multiplier / 100
            guard factor > 0, factor <= 50 else { return nil }
            var value = Nutrition()
            for focus in Focus.allCases where focus != .portions {
                value[focus] = food.per100[focus].map { $0 * factor }
            }
            items.append(value)
        }
        return items.isEmpty ? nil : Nutrition.total(items)
    }
}
