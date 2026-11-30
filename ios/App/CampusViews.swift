import SwiftUI

struct CampusDirectoryView: View {
    @ObservedObject var model: DiningModel
    @State private var search = ""
    @State private var dayOffset = 0

    private var day: String { dayOffset == 0 ? model.today : model.tomorrow }

    private var sections: [String: [CampusVenue]] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let venues = model.locations.filter {
            query.isEmpty || "\($0.name) \($0.group) \($0.detail ?? "")".localizedStandardContains(query)
        }
        return Dictionary(grouping: venues, by: \.group)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Menu date", selection: $dayOffset) {
                        Text("Today").tag(0)
                        Text("Tomorrow").tag(1)
                    }
                    .pickerStyle(.segmented)
                    Label(CampusDay.label(day), systemImage: "calendar")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if sections.isEmpty {
                    ContentUnavailableView(
                        model.locations.isEmpty ? "No locations available" : "No matching locations",
                        systemImage: "magnifyingglass"
                    )
                }

                ForEach(sections.keys.sorted(by: groupOrder), id: \.self) { group in
                    Section(group) {
                        ForEach(sections[group] ?? []) { venue in
                            NavigationLink {
                                VenueMenuView(model: model, venue: venue, dayOffset: dayOffset)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: venue.symbol)
                                        .foregroundStyle(Color.accentColor)
                                        .frame(width: 24)
                                        .accessibilityHidden(true)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(venue.name)
                                            .foregroundStyle(.primary)
                                        Text(status(venue))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.vertical, 3)
                            }
                            .accessibilityIdentifier("venue-" + venue.id)
                        }
                    }
                }
            }
            .navigationTitle("Campus Dining")
            .searchable(text: $search, prompt: "Search campus locations")
            .refreshable { await model.refresh(force: true) }
        }
    }

    private func status(_ venue: CampusVenue) -> String {
        if venue.kind == .foodTruck { return "Food truck" }
        if venue.kind == .concessions { return "Event concessions" }
        let menu = model.menus[day]?.value.venues[venue.id]
        if menu?.status == "closed" { return "Closed on selected date" }
        if menu?.hasFood == true { return "Menu available" }
        if model.isRefreshing, model.menus[day] == nil, venue.kind == nil {
            return "Checking menu"
        }
        return venue.kind == .restaurant ? "Official listing" : "Menu unavailable"
    }

    private func groupOrder(_ left: String, _ right: String) -> Bool {
        if left == "Dining Halls" { return right != left }
        if right == "Dining Halls" { return false }
        return left.localizedStandardCompare(right) == .orderedAscending
    }
}

private struct VenueMenuView: View {
    @ObservedObject var model: DiningModel
    let venue: CampusVenue
    let dayOffset: Int
    @State private var periodID: String?
    @State private var search = ""
    @State private var editor: FoodDraft?
    @State private var suggestionsOnly = false
    @Environment(\.scenePhase) private var scenePhase

    private var day: String { dayOffset == 0 ? model.today : model.tomorrow }
    private var canLog: Bool { day == model.today }
    private var savedDay: SavedMenu? { model.menus[day] }
    private var truckKey: String { model.truckKey(venue, day: day) }
    private var directoryMenu: VenueMenu? { savedDay?.value.venues[venue.id] }
    private var menu: VenueMenu? { directoryMenu ?? model.truckMenus[truckKey]?.value }
    private var showingSavedMenu: Bool {
        directoryMenu == nil ? model.truckMenus[truckKey]?.isSavedCopy == true : savedDay?.isSavedCopy == true
    }
    private var period: MealPeriod? {
        let periods = menu?.periods ?? []
        return periods.first { $0.id == periodID } ?? periods.first { !$0.items.isEmpty } ?? periods.first
    }
    private var items: [MenuItem] {
        let base = period?.items ?? []
        let available = suggestionsOnly && canLog ? model.suggestions(in: base) : base
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return available.filter {
            query.isEmpty || "\($0.name) \($0.station)".localizedStandardContains(query)
        }
    }

    var body: some View {
        List {
            Section {
                Label(CampusDay.label(day), systemImage: "calendar")
                if let hours = menu?.hours, !hours.isEmpty {
                    Label(hours.joined(separator: ", ") + " ET", systemImage: "clock")
                }
                if let checkedAt = menu?.checkedAt, let label = checkedLabel(checkedAt) {
                    Text("Menu checked " + label + " ET")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let detail = venue.detail {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if let source = venue.officialURL {
                    Link(destination: source) { Label("View official listing", systemImage: "arrow.up.right.square") }
                }
            }

            if let menu, menu.status == "closed" {
                ContentUnavailableView("Closed on this date", systemImage: "clock.badge.xmark")
            } else if let menu, !menu.periods.isEmpty {
                menuList(menu)
            } else if model.loadingTruckMenus.contains(truckKey) ||
                        (model.isRefreshing && savedDay == nil && venue.kind == nil) {
                ProgressView("Checking the menu")
            } else {
                ContentUnavailableView(
                    "No menu available",
                    systemImage: "list.bullet.rectangle",
                    description: Text(canLog ? "Check the official listing or log your food manually." : "Check the official listing for updates.")
                )
            }
        }
        .navigationTitle(venue.name)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Search this menu")
        .refreshable {
            await model.refresh(force: true)
            await model.refreshTruck(venue, day: day)
        }
        .task(id: scenePhase == .active ? day : "") {
            if scenePhase == .active { await model.refreshTruck(venue, day: day) }
        }
        .toolbar {
            if canLog {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        editor = FoodDraft(day: day, venue: venue.name)
                    } label: {
                        Label("Log food manually", systemImage: "plus")
                    }
                }
            }
        }
        .sheet(item: $editor) { draft in
            FoodEditor(draft: draft, save: model.save)
        }
        .onChange(of: day) { _, _ in
            periodID = nil
            suggestionsOnly = false
        }
    }

    @ViewBuilder
    private func menuList(_ menu: VenueMenu) -> some View {
        Section {
            let selectedID = Binding(
                get: { period?.id ?? "" },
                set: { periodID = $0 }
            )
            Picker("Meal", selection: selectedID) {
                ForEach(menu.periods) { item in Text(item.name).tag(item.id) }
            }
            if canLog {
                Toggle("Suggestions for my goals", isOn: $suggestionsOnly)
            }
            if showingSavedMenu || menu.status == "stale" || period?.stale == true {
                Label("Showing a saved menu", systemImage: "arrow.clockwise.icloud")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if menu.status == "partial" || period?.unavailable == true {
                Label("Some menu items are unavailable", systemImage: "info.circle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }

        Section(period?.name ?? "Menu") {
            if items.isEmpty {
                Text(suggestionsOnly ? "No items fit your remaining calorie goal." :
                        (search.isEmpty ? "No items are listed for this meal." : "No foods match your search."))
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                if canLog {
                    Button {
                        editor = FoodDraft(day: day, venue: venue.name, menuItem: item)
                    } label: {
                        HStack(spacing: 12) {
                            MenuItemLabel(item: item)
                            Spacer()
                            Image(systemName: "plus.circle")
                                .foregroundStyle(Color.accentColor)
                                .accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the serving and nutrition editor")
                } else {
                    MenuItemLabel(item: item)
                }
            }
        }
    }

    private func checkedLabel(_ timestamp: String) -> String? {
        guard let date = ISO8601DateFormatter().date(from: timestamp) else { return nil }
        let formatter = DateFormatter()
        formatter.timeZone = CampusDay.timeZone
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

private struct MenuItemLabel: View {
    let item: MenuItem

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(item.name)
                .font(.headline)
                .foregroundStyle(.primary)
            if !item.portion.isEmpty || !item.station.isEmpty {
                Text([item.portion, item.station].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Text(nutritionLine(item.nutrition, qualifiers: item.qualifiers))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
    }
}

func nutritionLine(_ nutrition: Nutrition, qualifiers: [String: String] = [:]) -> String {
    let available = Nutrient.macros.compactMap { field -> String? in
        guard let value = nutrition[field] else { return nil }
        let amount = qualifiers[field.rawValue] ?? formatAmount(value)
        return field == .calories ? "\(amount) kcal" : "\(amount) g \(field.title.lowercased())"
    }
    return available.isEmpty ? "Nutrition unavailable" : available.joined(separator: " · ")
}

func formatAmount(_ number: Double) -> String {
    number.formatted(.number.precision(.fractionLength(0...2)))
}
