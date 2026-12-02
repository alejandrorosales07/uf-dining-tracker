import SwiftUI

struct CampusDirectoryView: View {
    @ObservedObject var model: DiningModel
    let edit: (FoodDraft) -> Void
    @State private var search = ""
    @State private var dayChoice = MenuDay.today
    @State private var scope = SearchScope.places
    @State private var filter = VenueFilter.all

    private var day: String { dayChoice.key(in: model) }
    private var query: MenuQuery { MenuQuery(search) }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    searchControls
                    if scope == .places {
                        venues
                    } else {
                        dishes
                    }
                }
                .padding(.vertical, 12)
                .padding(.bottom, 16)
                .diningWidth()
            }
            .background(DiningStyle.canvas)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Campus")
            .refreshable { await model.refresh(force: true) }
        }
    }

    private var searchControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            MenuDayPicker(day: $dayChoice, date: day)
            FeedStatusView(model: model, day: day)
            DiningSearchField(prompt: scope == .places ? "Search places or buildings" : "Search dishes",
                              identifier: "campus-search", text: $search)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    scopePicker
                        .frame(maxWidth: 320)
                    if scope == .places { placeFilter }
                }
                VStack(alignment: .leading, spacing: 4) {
                    scopePicker
                    if scope == .places { placeFilter }
                }
            }
        }
        .padding(14)
        .diningPanel()
    }

    private var scopePicker: some View {
        Picker("Search campus", selection: $scope) {
            Text("Places").tag(SearchScope.places)
            Text("Dishes").tag(SearchScope.dishes)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("campus-search-scope")
    }

    private var placeFilter: some View {
        Menu {
            Picker("Show places", selection: $filter) {
                ForEach(VenueFilter.allCases) { filter in
                    Label(filter.rawValue, systemImage: filter.symbol).tag(filter)
                }
            }
        } label: {
            Label(filter.rawValue, systemImage: filter.symbol)
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: true, vertical: false)
                .frame(minHeight: 44)
        }
        .accessibilityIdentifier("venue-filter")
    }

    @ViewBuilder
    private var venues: some View {
        let visible = model.locations.filter { venue in
            guard query.matches([venue.name, venue.group, venue.detail ?? ""].joined(separator: " ")) else { return false }
            switch filter {
            case .all: return true
            case .favorites: return model.log.favorites.contains(venue.id)
            case .menus: return model.menu(for: venue, day: day)?.value.hasFood == true
            }
        }
        let groups = Dictionary(grouping: visible, by: \.group)
        if groups.isEmpty {
            if filter == .favorites, query.isEmpty {
                DiningEmpty(title: "No saved places", symbol: "star", message: "Open a place and tap the star to save it here.")
            } else {
                DiningEmpty(title: query.isEmpty ? "No places to show" : "No matching places", symbol: "magnifyingglass",
                            message: "Try another search or change the place filter.")
            }
        }
        ForEach(groups.keys.sorted(by: groupOrder), id: \.self) { group in
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(title: group)
                VStack(spacing: 0) {
                    ForEach(groups[group, default: []]) { venue in
                        if venue.id != groups[group]?.first?.id {
                            Divider().padding(.leading, 70)
                        }
                        NavigationLink {
                            VenueMenuView(model: model, venue: venue, day: dayChoice, edit: edit)
                        } label: {
                            VenueRow(venue: venue, menu: model.menu(for: venue, day: day),
                                     isFavorite: model.log.favorites.contains(venue.id))
                        }
                        .buttonStyle(DiningRowButton())
                        .accessibilityIdentifier("venue-" + venue.id)
                        .contextMenu {
                            Button {
                                model.toggleFavorite(venue)
                            } label: {
                                Label(model.log.favorites.contains(venue.id) ? "Remove from saved places" : "Save place",
                                      systemImage: "star")
                            }
                        }
                    }
                }
                .diningPanel()
            }
        }
    }

    @ViewBuilder
    private var dishes: some View {
        if query.isEmpty {
            DiningEmpty(title: "Find a dish on campus", symbol: "fork.knife",
                        message: "Search published menus by dish, station, or dining location.")
        } else {
            let limit = 60
            let found = model.matches(query, day: day, limit: limit + 1)
            if found.isEmpty {
                DiningEmpty(title: "No dishes found", symbol: "magnifyingglass",
                            message: "Try a shorter search or choose another menu date.")
            } else {
                SectionTitle(title: "Matching dishes", detail: found.count > limit ? "First \(limit)" : "\(found.count)")
                ForEach(found.prefix(limit)) { match in
                    dishRow(match)
                }
            }
        }
    }

    @ViewBuilder
    private func dishRow(_ match: DishMatch) -> some View {
        let location = [match.venue.title, match.venue.placeLabel, match.period.name]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        let label = DishRow(item: match.item, subtitle: location, saved: match.isSavedCopy,
                            action: dayChoice == .today ? "plus.circle.fill" : "chevron.right")
            .diningPanel(radius: 16)
        if dayChoice == .today {
            Button {
                edit(FoodDraft(day: day, venue: match.venue.name, menuItem: match.item, period: match.period.name))
            } label: { label }
            .buttonStyle(DiningRowButton())
            .accessibilityHint("Choose a serving and add this food to your log")
            .accessibilityIdentifier("dish-\(match.id.venue)-\(match.id.period)-\(match.id.item)")
        } else {
            NavigationLink {
                VenueMenuView(model: model, venue: match.venue, day: dayChoice, period: match.period.id, edit: edit)
            } label: { label }
            .buttonStyle(DiningRowButton())
        }
    }

    private func groupOrder(_ left: String, _ right: String) -> Bool {
        if left == "Dining Halls" { return right != left }
        if right == "Dining Halls" { return false }
        return left.localizedStandardCompare(right) == .orderedAscending
    }

    private enum SearchScope: Hashable { case places, dishes }

    private enum VenueFilter: String, CaseIterable, Identifiable {
        case all = "All places"
        case favorites = "Saved places"
        case menus = "With menus"

        var id: Self { self }
        var symbol: String {
            switch self {
            case .all: return "line.3.horizontal.decrease"
            case .favorites: return "star"
            case .menus: return "list.bullet.rectangle"
            }
        }
    }
}

private struct FeedStatusView: View {
    @ObservedObject var model: DiningModel
    let day: String

    var body: some View {
        switch model.availability(for: day) {
        case .checking:
            HStack(spacing: 7) {
                ProgressView().controlSize(.small).accessibilityHidden(true)
                Text("Checking menus").font(.caption.weight(.semibold))
            }
            .foregroundStyle(DiningStyle.secondary)
        case .published:
            let count = model.postedCount(for: day)
            StatusLabel(title: count == 1 ? "1 posted menu" : "\(count) posted menus",
                        symbol: "checkmark.circle", tint: DiningStyle.green)
        case .saved:
            retry("Showing saved menus", symbol: "clock.arrow.circlepath")
        case .notPosted:
            retry("Menus aren’t posted yet", symbol: "calendar.badge.clock")
        case .unavailable:
            retry("Menus couldn’t load", symbol: "exclamationmark.circle")
        }
    }

    private func retry(_ title: String, symbol: String) -> some View {
        HStack(spacing: 8) {
            StatusLabel(title: title, symbol: symbol, tint: DiningStyle.orange)
            Spacer()
            Button("Refresh") {
                Task { await model.refresh(force: true) }
            }
            .font(.caption.weight(.semibold))
            .frame(minHeight: 44)
            .disabled(model.isRefreshing)
        }
    }
}

private struct VenueRow: View {
    let venue: CampusVenue
    let menu: MenuCopy<VenueMenu>?
    let isFavorite: Bool

    var body: some View {
        HStack(spacing: 12) {
            DiningSymbol(name: venue.symbol, tint: venue.kind == .foodTruck ? DiningStyle.orange : DiningStyle.blue)
            VStack(alignment: .leading, spacing: 4) {
                Text(venue.title).font(.headline).foregroundStyle(DiningStyle.primary)
                if venue.group == "Dining Halls", !venue.placeLabel.isEmpty {
                    Text(venue.placeLabel).font(.subheadline).foregroundStyle(DiningStyle.secondary)
                }
                status
            }
            Spacer(minLength: 0)
            if isFavorite {
                Image(systemName: "star.fill")
                    .foregroundStyle(DiningStyle.orange)
                    .accessibilityLabel("Saved place")
            }
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(DiningStyle.secondary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var status: some View {
        if menu?.value.status == "closed" {
            StatusLabel(title: "Closed on this date", symbol: "clock")
        } else if menu?.value.hasFood == true {
            if menu?.isSavedCopy == true || menu?.value.status == "stale" {
                StatusLabel(title: "Saved menu", symbol: "clock.arrow.circlepath", tint: DiningStyle.orange)
            } else if menu?.value.status == "partial" {
                StatusLabel(title: "Partial menu", symbol: "exclamationmark.circle", tint: DiningStyle.orange)
            } else {
                StatusLabel(title: "Menu available", symbol: "list.bullet.rectangle", tint: DiningStyle.green)
            }
        } else {
            Text(venue.kind == .foodTruck ? "Food truck" : venue.kind == .concessions ? "Event concessions" : "See location")
                .font(.caption)
                .foregroundStyle(DiningStyle.secondary)
        }
    }
}

private struct VenueMenuView: View {
    @ObservedObject var model: DiningModel
    let venue: CampusVenue
    let edit: (FoodDraft) -> Void
    @State private var dayChoice: MenuDay
    @State private var periodID: String?
    @State private var search = ""
    @State private var suggestionsOnly = false
    @Environment(\.scenePhase) private var scenePhase

    init(model: DiningModel, venue: CampusVenue, day: MenuDay, period: String? = nil,
         edit: @escaping (FoodDraft) -> Void) {
        self.model = model
        self.venue = venue
        self.edit = edit
        _dayChoice = State(initialValue: day)
        _periodID = State(initialValue: period)
    }

    private var day: String { dayChoice.key(in: model) }
    private var canLog: Bool { dayChoice == .today }
    private var menu: MenuCopy<VenueMenu>? { model.menu(for: venue, day: day) }
    private var isFavorite: Bool { model.log.favorites.contains(venue.id) }
    private var period: MealPeriod? {
        let periods = menu?.value.periods ?? []
        return periods.first { $0.id == periodID } ?? periods.first { !$0.items.isEmpty } ?? periods.first
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 17) {
                venueDetails
                if menu?.value.status == "closed" {
                    DiningEmpty(title: "Closed on this date", symbol: "clock", message: "Choose another day to see its menu.")
                } else if let menu, !menu.value.periods.isEmpty {
                    menuItems(menu)
                } else if model.isLoadingTruck(venue, day: day) ||
                            (model.isRefreshing && venue.kind == nil && menu == nil) {
                    ProgressView("Checking menu").padding(16)
                } else {
                    DiningEmpty(title: "No menu posted", symbol: "list.bullet.rectangle",
                                message: canLog ? "Check the official listing or add your meal manually." :
                                    "Check the official listing for service and updates.")
                }
                if canLog {
                    Button {
                        edit(FoodDraft(day: day, venue: venue.name))
                    } label: {
                        Label("Log food manually", systemImage: "square.and.pencil")
                    }
                    .buttonStyle(DiningButton(filled: false))
                }
            }
            .padding(.vertical, 12)
            .padding(.bottom, 16)
            .diningWidth()
        }
        .background(DiningStyle.canvas)
        .scrollDismissesKeyboard(.interactively)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    model.toggleFavorite(venue)
                } label: {
                    Image(systemName: isFavorite ? "star.fill" : "star")
                        .foregroundStyle(isFavorite ? DiningStyle.orange : DiningStyle.blue)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(isFavorite ? "Remove from saved places" : "Save place")
                .accessibilityIdentifier("favorite-venue")
            }
        }
        .refreshable {
            await model.refresh(force: true)
            await model.refreshTruck(venue, day: day)
        }
        .task(id: scenePhase == .active ? day : "") {
            if scenePhase == .active { await model.refreshTruck(venue, day: day) }
        }
        .onChange(of: day) { _, _ in
            periodID = nil
            suggestionsOnly = false
        }
    }

    private var venueDetails: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                DiningSymbol(name: venue.symbol, size: 49)
                VStack(alignment: .leading, spacing: 4) {
                    Text(venue.title)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(DiningStyle.primary)
                        .accessibilityAddTraits(.isHeader)
                    Text(venue.placeLabel)
                        .font(.subheadline)
                        .foregroundStyle(DiningStyle.secondary)
                }
            }
            MenuDayPicker(day: $dayChoice, date: day)
            if let hours = menu?.value.hours, !hours.isEmpty {
                Label(hours.joined(separator: ", ") + " ET", systemImage: "clock")
                    .foregroundStyle(DiningStyle.secondary)
                    .font(.subheadline)
            }
            if let detail = venue.detail {
                Text(detail).font(.subheadline).foregroundStyle(DiningStyle.secondary)
            }
            if let source = venue.officialURL {
                Link(destination: source) {
                    Label("Official listing", systemImage: "arrow.up.right.square")
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44, alignment: .leading)
                }
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .diningPanel()
    }

    @ViewBuilder
    private func menuItems(_ menu: MenuCopy<VenueMenu>) -> some View {
        let selected = Binding(get: { period?.id ?? "" }, set: { periodID = $0 })
        let isSaved = menu.isSavedCopy || menu.value.status == "stale" || period?.stale == true
        VStack(alignment: .leading, spacing: 10) {
            if menu.value.periods.count > 1 {
                Picker("Meal period", selection: selected) {
                    ForEach(menu.value.periods) { period in Text(period.name).tag(period.id) }
                }
                .pickerStyle(.menu)
                .frame(minHeight: 44, alignment: .leading)
            }
            if isSaved {
                StatusLabel(title: "Showing a saved menu", symbol: "clock.arrow.circlepath", tint: DiningStyle.orange)
            } else if menu.value.status == "partial" || period?.unavailable == true {
                StatusLabel(title: "Some items may be missing", symbol: "info.circle", tint: DiningStyle.orange)
            }
            if canLog {
                Toggle("Fits my calorie goal", isOn: $suggestionsOnly)
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: 44)
            }
            DiningSearchField(prompt: "Search this menu", identifier: "venue-search", text: $search)
        }
        .padding(12)
        .diningPanel()

        let query = MenuQuery(search)
        let base = period?.items ?? []
        let available = suggestionsOnly && canLog ? model.suggestions(in: base) : base
        let items = available.filter { query.matches($0.name + " " + $0.station) }
        SectionTitle(title: period?.name.nilIfEmpty ?? "Menu", detail: items.isEmpty ? nil : "\(items.count) items")
        if items.isEmpty {
            DiningEmpty(title: "No items to show", symbol: "fork.knife",
                        message: suggestionsOnly ? "Turn off the calorie goal filter to see more dishes." :
                            "Try another search or meal period.")
        }
        ForEach(Array(items.enumerated()), id: \.offset) { index, item in
            let label = DishRow(item: item, subtitle: item.station, saved: false, action: canLog ? "plus.circle.fill" : nil)
                .diningPanel(radius: 16)
            if canLog {
                Button {
                    edit(FoodDraft(day: day, venue: venue.name, menuItem: item, period: period?.name))
                } label: { label }
                .buttonStyle(DiningRowButton())
                .accessibilityHint("Choose a serving and add this food to your log")
                .accessibilityIdentifier("menu-item-\(index)")
            } else {
                label.accessibilityIdentifier("menu-item-\(index)")
            }
        }
    }
}

private struct DishRow: View {
    let item: MenuItem
    let subtitle: String
    let saved: Bool
    let action: String?

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(item.name).font(.headline).foregroundStyle(DiningStyle.primary)
                let details = [subtitle, item.portion].filter { !$0.isEmpty }
                if !details.isEmpty {
                    Text(details.joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundStyle(DiningStyle.secondary)
                }
                Text(nutritionLine(item.nutrition, qualifiers: item.qualifiers))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(DiningStyle.blue)
                if saved { StatusLabel(title: "Saved menu", symbol: "clock.arrow.circlepath", tint: DiningStyle.orange) }
            }
            Spacer(minLength: 0)
            if let action {
                Image(systemName: action)
                    .font(.title3)
                    .foregroundStyle(DiningStyle.blue)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }
}

private extension CampusVenue {
    var placeLabel: String {
        if group == "Dining Halls" || building.isEmpty {
            return name.components(separatedBy: " @ ").dropFirst().first ?? group
        }
        return group
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
