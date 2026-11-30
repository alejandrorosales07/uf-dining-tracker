import SwiftUI

struct TodayLogView: View {
    @ObservedObject var model: DiningModel
    @State private var editor: FoodDraft?
    @State private var editingGoals = false

    private var entries: [FoodEntry] { model.log.entries(for: model.today) }
    private var totals: Nutrition { Nutrition.total(entries) }

    var body: some View {
        NavigationStack {
            List {
                Section(CampusDay.label(model.today)) {
                    ForEach(Nutrient.macros) { field in
                        let total = totals[field] ?? 0
                        let goal = model.log.goals[field]
                        let fraction = goal > 0 ? min(total / goal, 1) : (total == 0 ? 0.0 : 1.0)
                        VStack(alignment: .leading, spacing: 7) {
                            HStack {
                                Text(field.title)
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Text("\(formatAmount(total)) / \(formatAmount(goal)) \(field.unit)")
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            ProgressView(value: fraction)
                                .accessibilityLabel(field.title)
                        }
                        .padding(.vertical, 4)
                    }
                    if entries.contains(where: { !$0.nutrition.hasFullMacros || !$0.qualifiers.isEmpty }) {
                        Text("Totals use the values you logged and may include estimates.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                if Nutrient.secondary.contains(where: { totals[$0] != nil }) {
                    Section("Additional nutrients") {
                        ForEach(Nutrient.secondary) { field in
                            if let total = totals[field] {
                                LabeledContent(field.title, value: "\(formatAmount(total)) \(field.unit)")
                            }
                        }
                    }
                }

                FoodLogSection(entries: entries, edit: { editor = FoodDraft(entry: $0) }, remove: model.remove)
            }
            .navigationTitle("My Day")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Goals") { editingGoals = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        editor = FoodDraft(day: model.today)
                    } label: {
                        Label("Log food manually", systemImage: "plus")
                    }
                    .accessibilityIdentifier("log-food")
                }
            }
            .sheet(item: $editor) { draft in
                FoodEditor(draft: draft, save: model.save)
            }
            .sheet(isPresented: $editingGoals) {
                GoalsEditor(goals: model.log.goals, save: model.changeGoals)
            }
            .modifier(LogSaveAlert(model: model))
        }
    }
}

struct HistoryView: View {
    @ObservedObject var model: DiningModel

    var body: some View {
        NavigationStack {
            List(model.log.loggedDays, id: \.self) { day in
                let entries = model.log.entries(for: day)
                NavigationLink {
                    HistoryDayView(model: model, day: day)
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(CampusDay.label(day, includeYear: true))
                            .font(.headline)
                        Text(nutritionLine(Nutrition.total(entries)))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 3)
                }
            }
            .overlay {
                if model.log.loggedDays.isEmpty {
                    ContentUnavailableView(
                        "No food logged yet",
                        systemImage: "clock",
                        description: Text("Your meals will appear here after you log them.")
                    )
                }
            }
            .navigationTitle("History")
        }
    }
}

private struct HistoryDayView: View {
    @ObservedObject var model: DiningModel
    let day: String
    @State private var editor: FoodDraft?

    var body: some View {
        let entries = model.log.entries(for: day)
        List {
            Section("Daily totals") {
                Text(nutritionLine(Nutrition.total(entries)))
            }
            FoodLogSection(entries: entries, edit: { editor = FoodDraft(entry: $0) }, remove: model.remove)
        }
        .navigationTitle(CampusDay.label(day))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editor) { draft in
            FoodEditor(draft: draft, save: model.save)
        }
        .modifier(LogSaveAlert(model: model))
    }
}

private struct FoodLogSection: View {
    let entries: [FoodEntry]
    let edit: (FoodEntry) -> Void
    let remove: (FoodEntry) -> Void

    var body: some View {
        Section("Logged food") {
            if entries.isEmpty {
                Text("No food logged for this date.")
                    .foregroundStyle(.secondary)
            }
            ForEach(entries) { entry in
                Button { edit(entry) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.name)
                            .font(.headline)
                        Text(components(entry))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text(nutritionLine(entry.nutrition.scaled(by: entry.servings)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 3)
                }
                .buttonStyle(.plain)
                .swipeActions(allowsFullSwipe: false) {
                    Button(role: .destructive) { remove(entry) } label: {
                        Label("Remove", systemImage: "trash")
                    }
                }
            }
        }
    }

    private func components(_ entry: FoodEntry) -> String {
        let servingLabel = entry.servings == 1 ? "serving" : "servings"
        return [entry.venue, "\(formatAmount(entry.servings)) \(servingLabel)"]
            .compactMap { $0 }
            .joined(separator: " · ")
    }
}

private struct LogSaveAlert: ViewModifier {
    @ObservedObject var model: DiningModel

    func body(content: Content) -> some View {
        content.alert("Food log", isPresented: Binding(
            get: { model.saveError != nil },
            set: { if !$0 { model.saveError = nil } }
        )) {
            Button("OK") { model.saveError = nil }
        } message: {
            Text(model.saveError ?? "")
        }
    }
}
