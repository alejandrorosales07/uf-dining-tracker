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
    var isValid: Bool {
        Nutrient.allCases.allSatisfy { field in
            self[field].map { $0.isFinite && $0 >= 0 } ?? true
        }
    }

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

    var isValid: Bool {
        calories > 0 && Nutrient.macros.allSatisfy { self[$0].isFinite && self[$0] >= 0 }
    }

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

enum MealKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case breakfast, lunch, dinner, snack

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    static func suggested(at date: Date = .now) -> Self {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = CampusDay.timeZone
        switch calendar.component(.hour, from: date) {
        case 5..<11: return .breakfast
        case 11..<16: return .lunch
        case 16..<22: return .dinner
        default: return .snack
        }
    }

    static func fromPeriod(_ label: String) -> Self? {
        allCases.first { label.localizedCaseInsensitiveContains($0.rawValue) }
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
    var meal: MealKind? = nil

    var total: Nutrition { nutrition.scaled(by: servings) }
}

struct FoodLog: Codable, Equatable, Sendable {
    var goals = Goals()
    var entries: [FoodEntry] = []
    var favoriteVenueIDs: Set<String>? = nil

    func entries(for day: String) -> [FoodEntry] { entries.filter { $0.day == day } }
    var loggedDays: [String] { Set(entries.map(\.day)).sorted(by: >) }
    var favorites: Set<String> { favoriteVenueIDs ?? [] }

    mutating func toggleFavorite(_ id: String) {
        var updated = favorites
        if !updated.insert(id).inserted { updated.remove(id) }
        favoriteVenueIDs = updated
    }

    mutating func save(_ entry: FoodEntry) {
        if let index = entries.firstIndex(where: { $0.id == entry.id }) {
            entries[index] = entry
        } else {
            entries.append(entry)
        }
    }

    mutating func remove(_ id: UUID) { entries.removeAll { $0.id == id } }

    /// A dated backup adds missing entries and favorites while preserving edits made on this device.
    mutating func merge(_ backup: Self) {
        if isEmpty { goals = backup.goals }
        let ids = Set(entries.map(\.id))
        entries.append(contentsOf: backup.entries.filter { !ids.contains($0.id) })
        favoriteVenueIDs = favorites.union(backup.favorites)
    }

    private var isEmpty: Bool { entries.isEmpty && favorites.isEmpty && goals == Goals() }

    static func decodeBackup(_ bytes: Data) throws -> Self {
        let backup = try JSONDecoder().decode(Self.self, from: bytes)
        let uniqueIDs = Set(backup.entries.map(\.id))
        let validDays = Set(backup.entries.map(\.day)).allSatisfy { CampusDay.date($0) != nil }
        let validEntries = backup.entries.allSatisfy { entry in
            !entry.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && entry.servings.isFinite && entry.servings > 0 && entry.nutrition.isValid
                && Nutrient.allCases.allSatisfy { field in
                    entry.nutrition[field].map { ($0 * entry.servings).isFinite } ?? true
                }
        }
        guard backup.goals.isValid, uniqueIDs.count == backup.entries.count, validDays, validEntries else {
            throw BackupError.invalidLog
        }
        return backup
    }

    enum BackupError: Error { case invalidLog }
}

enum FoodInput {
    static func nonnegative(_ text: String, locale: Locale = .current) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let number = Double(cleaned.replacingOccurrences(of: locale.decimalSeparator ?? ".", with: "."))
        guard let number, number.isFinite, number >= 0 else { return nil }
        return number
    }
}
