import SwiftUI

struct FoodDraft: Identifiable {
    let id: UUID
    let day: String
    let venue: String?
    let name: String
    let portion: String
    let servings: Double
    let nutrition: Nutrition
    let qualifiers: [String: String]
    let isEdit: Bool

    init(day: String, venue: String? = nil, menuItem: MenuItem? = nil) {
        id = UUID()
        self.day = day
        self.venue = venue
        name = menuItem?.name ?? ""
        portion = menuItem?.portion ?? ""
        servings = 1
        nutrition = menuItem?.nutrition ?? Nutrition()
        qualifiers = menuItem?.qualifiers ?? [:]
        isEdit = false
    }

    init(entry: FoodEntry) {
        id = entry.id
        day = entry.day
        venue = entry.venue
        name = entry.name
        portion = entry.portion
        servings = entry.servings
        nutrition = entry.nutrition
        qualifiers = entry.qualifiers
        isEdit = true
    }
}

struct FoodEditor: View {
    let draft: FoodDraft
    let save: (FoodEntry) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var portion: String
    @State private var servings: String
    @State private var values: [Nutrient: String]
    @State private var showError = false

    init(draft: FoodDraft, save: @escaping (FoodEntry) -> Bool) {
        self.draft = draft
        self.save = save
        _name = State(initialValue: draft.name)
        _portion = State(initialValue: draft.portion)
        _servings = State(initialValue: editorText(draft.servings))
        _values = State(initialValue: Dictionary(uniqueKeysWithValues: Nutrient.allCases.map {
            ($0, draft.nutrition[$0].map(editorText) ?? "")
        }))
    }

    private var entry: FoodEntry? {
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty, let quantity = FoodInput.nonnegative(servings), quantity > 0 else { return nil }
        var nutrition = Nutrition()
        for nutrient in Nutrient.allCases {
            let field = (values[nutrient] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if field.isEmpty { continue }
            guard let amount = FoodInput.nonnegative(field), (amount * quantity).isFinite else { return nil }
            nutrition[nutrient] = amount
        }
        guard nutrition.hasValues else { return nil }

        let qualifiers = draft.qualifiers.filter { field, _ in
            guard let nutrient = Nutrient(rawValue: field) else { return false }
            return nutrition[nutrient] == draft.nutrition[nutrient]
        }
        return FoodEntry(id: draft.id, day: draft.day, name: label, venue: draft.venue,
                         portion: portion.trimmingCharacters(in: .whitespacesAndNewlines),
                         servings: quantity, nutrition: nutrition, qualifiers: qualifiers)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Food and portion") {
                    TextField("Food name", text: $name)
                        .accessibilityIdentifier("food-name")
                    TextField("Serving description (optional)", text: $portion)
                    TextField("Servings", text: $servings)
                        .keyboardType(.decimalPad)
                        .accessibilityIdentifier("food-servings")
                    if let venue = draft.venue {
                        Text(venue).foregroundStyle(.secondary)
                    }
                }
                Section {
                    ForEach(Nutrient.macros) { field in fieldEditor(field) }
                } header: {
                    Text("Per serving")
                } footer: {
                    Text("Enter at least one value. Leave unknown nutrients blank.")
                }
                Section("Optional nutrients per serving") {
                    ForEach(Nutrient.secondary) { field in fieldEditor(field) }
                }
            }
            .navigationTitle(draft.isEdit ? "Edit food" : "Log food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let entry else { return }
                        if save(entry) { dismiss() } else { showError = true }
                    }
                    .disabled(entry == nil)
                    .accessibilityIdentifier("save-food")
                }
            }
            .alert("Couldn’t save the food log", isPresented: $showError) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    private func fieldEditor(_ field: Nutrient) -> some View {
        TextField("\(field.title) (\(field.unit))", text: Binding(
            get: { values[field] ?? "" },
            set: { values[field] = $0 }
        ))
        .keyboardType(.decimalPad)
        .accessibilityIdentifier("nutrition-" + field.rawValue)
    }
}

struct GoalsEditor: View {
    let save: (Goals) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var values: [Nutrient: String]
    @State private var showError = false

    init(goals: Goals, save: @escaping (Goals) -> Bool) {
        self.save = save
        _values = State(initialValue: Dictionary(uniqueKeysWithValues: Nutrient.macros.map {
            ($0, editorText(goals[$0]))
        }))
    }

    private var goals: Goals? {
        var result = Goals()
        for field in Nutrient.macros {
            guard let number = FoodInput.nonnegative(values[field] ?? ""),
                  field != .calories || number > 0 else { return nil }
            result[field] = number
        }
        return result
    }

    var body: some View {
        NavigationStack {
            Form {
                ForEach(Nutrient.macros) { field in
                    TextField("\(field.title) (\(field.unit))", text: Binding(
                        get: { values[field] ?? "" }, set: { values[field] = $0 }
                    ))
                    .keyboardType(.decimalPad)
                }
            }
            .navigationTitle("Daily Goals")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let goals else { return }
                        if save(goals) { dismiss() } else { showError = true }
                    }
                    .disabled(goals == nil)
                }
            }
            .alert("Couldn’t save your goals", isPresented: $showError) {
                Button("OK", role: .cancel) {}
            }
        }
    }
}

private func editorText(_ value: Double) -> String {
    String(value).replacingOccurrences(of: ".", with: Locale.current.decimalSeparator ?? ".")
}
