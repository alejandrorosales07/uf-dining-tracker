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
    let meal: MealKind?
    let isEdit: Bool

    init(day: String, venue: String? = nil, menuItem: MenuItem? = nil, period: String? = nil) {
        id = UUID()
        self.day = day
        self.venue = venue
        name = menuItem?.name ?? ""
        portion = menuItem?.portion ?? ""
        servings = 1
        nutrition = menuItem?.nutrition ?? Nutrition()
        qualifiers = menuItem?.qualifiers ?? [:]
        meal = period.flatMap(MealKind.fromPeriod) ?? MealKind.suggested()
        isEdit = false
    }

    init(entry: FoodEntry) {
        self.init(source: entry, day: entry.day, editing: true)
    }

    init(repeating entry: FoodEntry, day: String) {
        self.init(source: entry, day: day, editing: false)
    }

    private init(source: FoodEntry, day: String, editing: Bool) {
        id = editing ? source.id : UUID()
        self.day = day
        venue = source.venue
        name = source.name
        portion = source.portion
        servings = source.servings
        nutrition = source.nutrition
        qualifiers = source.qualifiers
        meal = source.meal
        isEdit = editing
    }
}

struct FoodEditor: View {
    let draft: FoodDraft
    let save: (FoodEntry) -> String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var focus: Focus?
    @State private var name: String
    @State private var portion: String
    @State private var servings: String
    @State private var values: [Nutrient: String]
    @State private var date: Date
    @State private var meal: MealKind?
    @State private var showAdditional: Bool
    @State private var error: String?

    private enum Focus: Hashable { case name, portion, servings, nutrient(Nutrient) }

    init(draft: FoodDraft, save: @escaping (FoodEntry) -> String?) {
        self.draft = draft
        self.save = save
        _name = State(initialValue: draft.name)
        _portion = State(initialValue: draft.portion)
        _servings = State(initialValue: editorText(draft.servings))
        _date = State(initialValue: CampusDay.date(draft.day) ?? .now)
        _meal = State(initialValue: draft.meal)
        _showAdditional = State(initialValue: Nutrient.secondary.contains { draft.nutrition[$0] != nil })
        _values = State(initialValue: Dictionary(uniqueKeysWithValues: Nutrient.allCases.map {
            ($0, draft.nutrition[$0].map(editorText) ?? "")
        }))
    }

    private var quantity: Double? {
        guard let number = FoodInput.nonnegative(servings), number > 0 else { return nil }
        return number
    }

    private var parsedNutrition: Nutrition? {
        var result = Nutrition()
        for field in Nutrient.allCases {
            let text = (values[field] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { continue }
            guard let amount = FoodInput.nonnegative(text), (amount * (quantity ?? 1)).isFinite else { return nil }
            result[field] = amount
        }
        return result
    }

    private var entry: FoodEntry? {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let quantity, let nutrition = parsedNutrition else { return nil }
        return FoodEntry(id: draft.id, day: CampusDay.key(date), name: title, venue: draft.venue,
                         portion: portion.trimmingCharacters(in: .whitespacesAndNewlines),
                         servings: quantity, nutrition: nutrition, qualifiers: qualifiers(nutrition), meal: meal)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Food") {
                    TextField("Food name", text: $name)
                        .textInputAutocapitalization(.sentences)
                        .focused($focus, equals: .name)
                        .accessibilityIdentifier("food-name")
                    if let venue = draft.venue {
                        Label(venue, systemImage: "mappin")
                            .font(.subheadline)
                            .foregroundStyle(DiningStyle.secondary)
                    }
                    TextField("Serving description", text: $portion, prompt: Text("Serving description (optional)"))
                        .focused($focus, equals: .portion)
                }

                Section {
                    LabeledContent("Servings") {
                        TextField("Servings", text: $servings)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                            .focused($focus, equals: .servings)
                            .accessibilityIdentifier("food-servings")
                    }
                    if !typeSize.isAccessibilitySize {
                        servingPresets
                    }
                    if let totalLine {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Total to log").font(.caption.weight(.semibold)).foregroundStyle(DiningStyle.secondary)
                            Text(totalLine)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DiningStyle.blue)
                                .accessibilityIdentifier("serving-total")
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text("Portion")
                } footer: {
                    if quantity == nil { Text("Enter a serving amount greater than zero.") }
                }

                Section("Meal") {
                    DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: [.date])
                        .environment(\.timeZone, CampusDay.timeZone)
                        .accessibilityIdentifier("food-date")
                    Picker("Meal", selection: $meal) {
                        ForEach(MealKind.allCases) { kind in Text(kind.title).tag(Optional(kind)) }
                        Text("Other").tag(MealKind?.none)
                    }
                    .accessibilityIdentifier("food-meal")
                }

                Section {
                    ForEach(Nutrient.macros) { field in amountField(field) }
                    DisclosureGroup("More nutrients", isExpanded: $showAdditional) {
                        ForEach(Nutrient.secondary) { field in amountField(field) }
                    }
                } header: {
                    Text("Nutrition per serving")
                } footer: {
                    Text(parsedNutrition == nil ? "Check the amounts. Use numbers of zero or more." :
                        "Leave unknown amounts blank. You can log food with just a name.")
                }
            }
            .diningList()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(draft.isEdit ? "Edit food" : "Log food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let entry else { return }
                        if let failure = save(entry) { error = failure } else { dismiss() }
                    }
                    .fontWeight(.semibold)
                    .disabled(entry == nil)
                    .accessibilityIdentifier("save-food")
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focus = nil }
                }
            }
            .alert("Couldn’t save", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) { error = nil }
            } message: {
                Text(error ?? "")
            }
        }
    }

    private var servingPresets: some View {
        HStack(spacing: 8) {
            ForEach([0.5, 1.0, 1.5, 2.0], id: \.self) { count in
                Button {
                    servings = editorText(count)
                    focus = nil
                } label: {
                    Text(formatAmount(count))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(DiningStyle.blue.opacity(quantity == count ? 0.17 : 0.06),
                                    in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("\(formatAmount(count)) servings")
                .accessibilityAddTraits(quantity == count ? .isSelected : [])
                .accessibilityIdentifier("serving-\(count)")
            }
        }
    }

    private var totalLine: String? {
        guard let quantity, let nutrition = parsedNutrition, nutrition.hasValues else { return nil }
        return nutritionLine(nutrition.scaled(by: quantity),
                             qualifiers: scaledQualifiers(qualifiers(nutrition), nutrition: nutrition, servings: quantity))
    }

    private func amountField(_ field: Nutrient) -> some View {
        let publishedRange = draft.nutrition[field] == nil ? draft.qualifiers[field.rawValue] : nil
        return LabeledContent("\(field.title) (\(field.unit))") {
            TextField(field.title, text: Binding(get: { values[field] ?? "" }, set: { values[field] = $0 }),
                      prompt: Text(publishedRange ?? "—"))
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .keyboardType(.decimalPad)
                .focused($focus, equals: .nutrient(field))
                .accessibilityIdentifier("nutrition-" + field.rawValue)
        }
    }

    private func qualifiers(_ nutrition: Nutrition) -> [String: String] {
        draft.qualifiers.filter { field, _ in
            guard let nutrient = Nutrient(rawValue: field), let amount = nutrition[nutrient] else { return false }
            return amount == draft.nutrition[nutrient]
        }
    }
}

struct GoalsEditor: View {
    @ObservedObject var model: DiningModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Nutrient?
    @State private var values: [Nutrient: String]
    @State private var error: String?

    init(model: DiningModel) {
        self.model = model
        _values = State(initialValue: Dictionary(uniqueKeysWithValues: Nutrient.macros.map {
            ($0, editorText(model.log.goals[$0]))
        }))
    }

    private var goals: Goals? {
        var result = Goals()
        for field in Nutrient.macros {
            guard let number = FoodInput.nonnegative(values[field] ?? "") else { return nil }
            result[field] = number
        }
        return result.isValid ? result : nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(Nutrient.macros) { field in
                        LabeledContent("\(field.title) (\(field.unit))") {
                            TextField(field.title, text: Binding(
                                get: { values[field] ?? "" }, set: { values[field] = $0 }
                            ))
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                            .keyboardType(.decimalPad)
                            .focused($focus, equals: field)
                            .accessibilityIdentifier("goal-" + field.rawValue)
                        }
                    }
                } footer: {
                    Text("Set calories above zero. Use zero for a macro you don’t want a goal for.")
                }
            }
            .diningList()
            .navigationTitle("Daily goals")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let goals else { return }
                        if model.changeGoals(goals) {
                            dismiss()
                        } else {
                            error = model.saveError ?? "Your goals couldn’t be saved."
                            model.saveError = nil
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(goals == nil)
                    .accessibilityIdentifier("save-goals")
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focus = nil }
                }
            }
            .alert("Couldn’t save", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) { error = nil }
            } message: {
                Text(error ?? "")
            }
        }
    }
}

private func editorText(_ value: Double) -> String {
    let text = String(value)
    let trimmed = text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    return trimmed.replacingOccurrences(of: ".", with: Locale.current.decimalSeparator ?? ".")
}
