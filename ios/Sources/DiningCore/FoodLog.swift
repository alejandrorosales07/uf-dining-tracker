import Foundation

enum Nutrient: String, CaseIterable, Identifiable, Sendable {
    case calories, protein, carbs, fat, fiber, sugar, sodium, cholesterol

    static let macros: [Self] = [.calories, .protein, .carbs, .fat]
    static let secondary: [Self] = [.fiber, .sugar, .sodium, .cholesterol]
    var id: String { rawValue }

    var title: String {
        switch self {
        case .carbs: return "Carbs"
        default: return rawValue.capitalized
        }
    }

    var unit: String {
        switch self {
        case .calories: return "kcal"
        case .sodium, .cholesterol: return "mg"
        default: return "g"
        }
    }

    var valuePath: WritableKeyPath<Nutrition, Double?> {
        switch self {
        case .calories: return \.calories
        case .protein: return \.protein
        case .carbs: return \.carbs
        case .fat: return \.fat
        case .fiber: return \.fiber
        case .sugar: return \.sugar
        case .sodium: return \.sodium
        case .cholesterol: return \.cholesterol
        }
    }
}

struct Nutrition: Codable, Equatable, Sendable {
    var calories: Double?
    var protein: Double?
    var carbs: Double?
    var fat: Double?
    var fiber: Double?
    var sugar: Double?
    var sodium: Double?
    var cholesterol: Double?

    subscript(_ field: Nutrient) -> Double? {
        get { self[keyPath: field.valuePath] }
        set { self[keyPath: field.valuePath] = newValue }
    }

    var hasValues: Bool { Nutrient.allCases.contains { self[$0] != nil } }
    var hasFullMacros: Bool { Nutrient.macros.allSatisfy { self[$0] != nil } }

    func scaled(by servings: Double) -> Self {
        var result = Self()
        for field in Nutrient.allCases {
            if let value = self[field], (value * servings).isFinite {
                result[field] = value * servings
            }
        }
        return result
    }

    static func total(_ entries: [FoodEntry]) -> Self {
        var total = Self()
        for entry in entries {
            let values = entry.nutrition.scaled(by: entry.servings)
            for field in Nutrient.allCases {
                if let value = values[field] {
                    let sum = (total[field] ?? 0) + value
                    if sum.isFinite { total[field] = sum }
                }
            }
        }
        return total
    }
}

struct Goals: Codable, Equatable, Sendable {
    var calories = 2000.0
    var protein = 150.0
    var carbs = 250.0
    var fat = 70.0

    subscript(_ nutrient: Nutrient) -> Double {
        get {
            switch nutrient {
            case .calories: return calories
            case .protein: return protein
            case .carbs: return carbs
            case .fat: return fat
            default: return 0
            }
        }
        set {
            switch nutrient {
            case .calories: calories = newValue
            case .protein: protein = newValue
            case .carbs: carbs = newValue
            case .fat: fat = newValue
            default: break
            }
        }
    }
}

struct FoodEntry: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let day: String
    let name: String
    let venue: String?
    let portion: String
    let servings: Double
    let nutrition: Nutrition
    let qualifiers: [String: String]
}

struct FoodLog: Codable, Equatable, Sendable {
    var goals = Goals()
    var entries: [FoodEntry] = []

    func entries(for day: String) -> [FoodEntry] { entries.filter { $0.day == day } }
    var loggedDays: [String] { Set(entries.map(\.day)).sorted(by: >) }

    mutating func save(_ entry: FoodEntry) {
        if let index = entries.firstIndex(where: { $0.id == entry.id }) {
            entries[index] = entry
        } else {
            entries.append(entry)
        }
    }

    mutating func remove(_ id: UUID) { entries.removeAll { $0.id == id } }
}

enum FoodInput {
    static func nonnegative(_ text: String, locale: Locale = .current) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let number = Double(cleaned.replacingOccurrences(of: locale.decimalSeparator ?? ".", with: "."))
        guard let number, number.isFinite, number >= 0 else { return nil }
        return number
    }
}
