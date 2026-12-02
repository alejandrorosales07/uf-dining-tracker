import Charts
import SwiftUI

struct TodayLogView: View {
    @ObservedObject var model: DiningModel
    let browse: () -> Void
    let edit: (FoodDraft) -> Void
    @State private var editingGoals = false
    @State private var showAdditional = false

    private var entries: [FoodEntry] { model.log.entries(for: model.today) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Label(CampusDay.label(model.today), systemImage: "calendar")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DiningStyle.secondary)
                    DailyNutrition(entries: entries, goals: model.log.goals)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) { primaryActions }
                        VStack(spacing: 9) { primaryActions }
                    }
                    DiaryView(model: model, day: model.today, edit: edit)
                    if Nutrition.total(entries).hasValues {
                        additionalNutrition
                    }
                }
                .padding(.vertical, 12)
                .padding(.bottom, 16)
                .diningWidth()
            }
            .background(DiningStyle.canvas)
            .navigationTitle("Today")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        editingGoals = true
                    } label: {
                        Label("Goals", systemImage: "target")
                    }
                    .accessibilityIdentifier("edit-goals")
                }
            }
            .sheet(isPresented: $editingGoals) {
                GoalsEditor(model: model)
            }
        }
    }

    @ViewBuilder
    private var primaryActions: some View {
        Button(action: browse) {
            Label("Browse menus", systemImage: "fork.knife")
        }
        .buttonStyle(DiningButton())
        .accessibilityIdentifier("browse-menus")

        Button {
            edit(FoodDraft(day: model.today))
        } label: {
            Label("Log food", systemImage: "plus")
        }
        .buttonStyle(DiningButton(filled: false))
        .accessibilityIdentifier("log-food")
    }

    @ViewBuilder
    private var additionalNutrition: some View {
        let totals = Nutrition.total(entries)
        let fields = Nutrient.secondary.filter { totals[$0] != nil }
        if !fields.isEmpty {
            DisclosureGroup("Additional nutrients", isExpanded: $showAdditional) {
                VStack(spacing: 10) {
                    ForEach(fields) { field in
                        if let total = totals[field] {
                            LabeledContent(field.title, value: "\(formatAmount(total)) \(field.unit)")
                        }
                    }
                }
                .font(.subheadline)
                .padding(.top, 10)
            }
            .font(.subheadline.weight(.medium))
            .padding(14)
            .diningPanel(radius: 16)
        }
    }
}

private struct DailyNutrition: View {
    let entries: [FoodEntry]
    let goals: Goals
    @Environment(\.dynamicTypeSize) private var typeSize

    private var totals: Nutrition { Nutrition.total(entries) }

    var body: some View {
        let nutrition = totals
        let macroLayout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        VStack(alignment: .leading, spacing: 9) {
            EnergyCard(amount: displayed(.calories, nutrition), goal: goals.calories)
            macroLayout {
                ForEach([Nutrient.protein, .carbs, .fat]) { nutrient in
                    MacroCard(nutrient: nutrient, amount: displayed(nutrient, nutrition), goal: goals[nutrient])
                }
            }
            if entries.contains(where: { !$0.nutrition.hasFullMacros || !$0.qualifiers.isEmpty }) {
                Label("Totals use the amounts you entered and may include estimates.", systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(DiningStyle.secondary)
                    .padding(.top, 2)
            }
        }
    }

    private func displayed(_ field: Nutrient, _ nutrition: Nutrition) -> Double? {
        entries.isEmpty ? 0 : nutrition[field]
    }
}

private struct EnergyCard: View {
    let amount: Double?
    let goal: Double
    @Environment(\.dynamicTypeSize) private var typeSize

    private var remaining: String {
        guard let amount else { return "Calories haven’t been logged" }
        if amount == goal { return "Calorie goal reached" }
        return "\(formatAmount(abs(goal - amount))) kcal \(amount < goal ? "left" : "over goal")"
    }

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 15))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
        layout {
            VStack(alignment: .leading, spacing: 5) {
                Text("Calories")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.82))
                Text(amount.map(formatAmount) ?? "—")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .accessibilityIdentifier("calories-total")
                Text("of \(formatAmount(goal)) kcal")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.82))
                Text(remaining)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(DiningStyle.heroHighlight)
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ZStack {
                Circle().strokeBorder(.white.opacity(0.18), lineWidth: 7)
                Circle()
                    .inset(by: 3.5)
                    .trim(from: 0, to: progress(amount, goal))
                    .stroke(DiningStyle.heroHighlight, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: "flame.fill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(DiningStyle.heroHighlight)
            }
            .frame(width: 72, height: 72)
            .accessibilityHidden(true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 23)
                .fill(LinearGradient(colors: [DiningStyle.heroStart, DiningStyle.heroEnd],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .accessibilityElement(children: .contain)
    }
}

private struct MacroCard: View {
    let nutrient: Nutrient
    let amount: Double?
    let goal: Double

    var body: some View {
        let tint = DiningStyle.nutrient(nutrient)
        VStack(alignment: .leading, spacing: 6) {
            Text(nutrient.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
            Text(amount.map { "\(formatAmount($0)) \(nutrient.unit)" } ?? "—")
                .font(.system(.headline, design: .rounded, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(DiningStyle.primary)
            if goal > 0 {
                Text("of \(formatAmount(goal)) \(nutrient.unit)")
                    .font(.caption)
                    .foregroundStyle(DiningStyle.secondary)
                ProgressView(value: progress(amount, goal))
                    .tint(tint)
                    .accessibilityHidden(true)
            } else {
                Text("No goal").font(.caption).foregroundStyle(DiningStyle.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .diningPanel(radius: 15)
        .accessibilityElement(children: .combine)
    }
}

private func progress(_ amount: Double?, _ goal: Double) -> Double {
    guard let amount, goal > 0 else { return 0 }
    return min(max(amount / goal, 0), 1)
}

struct HistoryView: View {
    @ObservedObject var model: DiningModel
    let edit: (FoodDraft) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if model.log.loggedDays.isEmpty {
                        DiningEmpty(title: "No days logged", symbol: "calendar",
                                    message: "Your food log will appear here after you add a meal.")
                    } else {
                        WeeklyCaloriesChart(log: model.log, today: model.today)
                        SectionTitle(title: "Logged days")
                        ForEach(model.log.loggedDays, id: \.self) { day in
                            NavigationLink {
                                HistoryDayView(model: model, day: day, edit: edit)
                            } label: {
                                HistoryRow(day: day, entries: model.log.entries(for: day))
                            }
                            .buttonStyle(DiningRowButton())
                            .accessibilityIdentifier("history-" + day)
                        }
                    }
                }
                .padding(.vertical, 12)
                .padding(.bottom, 16)
                .diningWidth()
            }
            .background(DiningStyle.canvas)
            .navigationTitle("History")
        }
    }
}

private struct HistoryRow: View {
    let day: String
    let entries: [FoodEntry]

    var body: some View {
        HStack(spacing: 12) {
            DiningSymbol(name: "calendar", size: 40)
            VStack(alignment: .leading, spacing: 5) {
                Text(CampusDay.label(day, includeYear: true))
                    .font(.headline).foregroundStyle(DiningStyle.primary)
                Text(nutritionLine(Nutrition.total(entries)))
                    .font(.subheadline).foregroundStyle(DiningStyle.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(DiningStyle.secondary)
                .accessibilityHidden(true)
        }
        .padding(12)
        .diningPanel(radius: 16)
        .accessibilityElement(children: .combine)
    }
}

private struct WeeklyCaloriesChart: View {
    let log: FoodLog
    let today: String

    private struct Sample: Identifiable {
        let day: String
        let weekday: String
        let calories: Double?
        var id: String { day }
    }

    private var samples: [Sample] {
        guard let date = CampusDay.date(today) else { return [] }
        let formatter = DateFormatter()
        formatter.timeZone = CampusDay.timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEE")
        return (-6...0).map { offset in
            let key = CampusDay.key(date, offset: offset)
            let weekday = CampusDay.date(key).map(formatter.string(from:)) ?? key
            return Sample(day: key, weekday: weekday, calories: Nutrition.total(log.entries(for: key)).calories)
        }
    }

    var body: some View {
        let week = samples
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: "Calories logged", detail: "Last 7 days")
            if week.contains(where: { $0.calories != nil }) {
                Chart(week) { sample in
                    BarMark(x: .value("Day", sample.weekday), y: .value("Calories", sample.calories ?? 0))
                        .foregroundStyle(sample.day == today ? DiningStyle.blue : DiningStyle.blue.opacity(0.46))
                        .cornerRadius(3)
                        .accessibilityLabel(CampusDay.label(sample.day))
                        .accessibilityValue(sample.calories.map { "\(formatAmount($0)) calories" } ?? "No calories logged")
                }
                .chartYScale(domain: .automatic(includesZero: true))
                .chartXAxis {
                    AxisMarks(values: week.map(\.weekday)) { value in
                        AxisValueLabel {
                            if let day = value.as(String.self) {
                                Text(day).font(.caption2)
                            }
                        }
                    }
                }
                .frame(height: 146)
                .accessibilityLabel("Calories logged in the last seven days")
            } else {
                Text("Log calories to see your seven-day chart.")
                    .font(.subheadline)
                    .foregroundStyle(DiningStyle.secondary)
            }
        }
        .padding(15)
        .diningPanel()
    }
}

private struct HistoryDayView: View {
    @ObservedObject var model: DiningModel
    let day: String
    let edit: (FoodDraft) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                DailyNutrition(entries: model.log.entries(for: day), goals: model.log.goals)
                DiaryView(model: model, day: day, edit: edit)
            }
            .padding(.vertical, 12)
            .padding(.bottom, 16)
            .diningWidth()
        }
        .background(DiningStyle.canvas)
        .navigationTitle(CampusDay.label(day, includeYear: true))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    edit(FoodDraft(day: day))
                } label: { Label("Log food", systemImage: "plus") }
            }
        }
    }
}

private struct DiaryView: View {
    @ObservedObject var model: DiningModel
    let day: String
    let edit: (FoodDraft) -> Void
    @State private var pendingRemoval: FoodEntry?

    var body: some View {
        let entries = model.log.entries(for: day)
        let groups = Dictionary(grouping: entries, by: \.meal)

        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Food log", detail: entries.isEmpty ? nil : "\(entries.count) logged")
            if entries.isEmpty {
                DiningEmpty(title: "Your log is empty", symbol: "list.clipboard",
                            message: day == model.today ? "Pick a dish or add what you ate." : "Add food to fill in this day.")
            } else {
                ForEach(MealKind.allCases) { meal in
                    group(meal.title, entries: groups[meal, default: []])
                }
                group("Other", entries: groups[nil, default: []])
            }
        }
        .confirmationDialog(
            "Remove food?", isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }),
            titleVisibility: .visible, presenting: pendingRemoval
        ) { entry in
            Button("Remove", role: .destructive) { model.remove(entry) }
        } message: { entry in
            Text(entry.name)
        }
    }

    @ViewBuilder
    private func group(_ title: String, entries: [FoodEntry]) -> some View {
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DiningStyle.secondary)
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .accessibilityAddTraits(.isHeader)
                ForEach(entries) { entry in
                    if entry.id != entries.first?.id { Divider().padding(.horizontal, 14) }
                    logRow(entry)
                }
            }
            .diningPanel(radius: 16)
        }
    }

    private func logRow(_ entry: FoodEntry) -> some View {
        HStack(spacing: 0) {
            Button {
                edit(FoodDraft(entry: entry))
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.name)
                        .font(.headline)
                        .foregroundStyle(DiningStyle.primary)
                    let unit = entry.servings == 1 ? "serving" : "servings"
                    Text([entry.venue, "\(formatAmount(entry.servings)) \(unit)"]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundStyle(DiningStyle.secondary)
                    Text(nutritionLine(entry.total, qualifiers: scaledQualifiers(
                        entry.qualifiers, nutrition: entry.nutrition, servings: entry.servings
                    )))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(DiningStyle.blue)
                }
                .padding(14)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(DiningRowButton())
            .accessibilityHint("Edit this entry")
            .accessibilityIdentifier("food-entry-" + entry.name)

            Menu {
                Button { edit(FoodDraft(entry: entry)) } label: { Label("Edit", systemImage: "pencil") }
                Button { edit(FoodDraft(repeating: entry, day: model.today)) } label: {
                    Label("Log again today", systemImage: "plus.circle")
                }
                Button(role: .destructive) { pendingRemoval = entry } label: {
                    Label("Remove", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.subheadline.weight(.bold))
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Options for \(entry.name)")
            .padding(.trailing, 6)
        }
    }
}
