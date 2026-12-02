import Foundation
import SwiftUI

enum MenuAvailability {
    case checking, published, saved, notPosted, unavailable
}

struct MenuCopy<Value> {
    let value: Value
    let isSavedCopy: Bool
}

struct DishMatch: Identifiable {
    struct ID: Hashable {
        let venue: String
        let period: String
        let item: Int
    }

    let id: ID
    let venue: CampusVenue
    let period: MealPeriod
    let item: MenuItem
    let isSavedCopy: Bool
}

private struct LocalFiles {
    let directory: URL

    func read(_ name: String) throws -> Data {
        try Data(contentsOf: directory.appendingPathComponent(name))
    }

    func write(_ data: Data, _ name: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appendingPathComponent(name), options: .atomic)
    }

    func pruneMenus(before cutoff: String) {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil
        ) else { return }
        for file in files where file.pathExtension == "json" {
            let name = file.deletingPathExtension().lastPathComponent
            let day = String(name.prefix(10))
            if CampusDay.date(day) != nil, day < cutoff, name == day || name.hasPrefix(day + "-truck-") {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }
}

@MainActor
final class DiningModel: ObservableObject {
    @Published private(set) var today = CampusDay.key()
    @Published private(set) var tomorrow = CampusDay.key(offset: 1)
    @Published private(set) var locations: [CampusVenue] = []
    @Published private var menus: [String: MenuCopy<CampusMenu>] = [:]
    @Published private var truckMenus: [String: MenuCopy<VenueMenu>] = [:]
    @Published private var loadingTruckMenus: Set<String> = []
    @Published private var failedDays: [String: MenuAvailability] = [:]
    @Published private(set) var log = FoodLog()
    @Published private(set) var isRefreshing = false
    @Published private(set) var lastSuccessfulCheck: Date?
    @Published var saveError: String?

    private let feed = MenuFeed()
    private let extraLocations: [CampusVenue]
    private let cache: LocalFiles?
    private let diary: LocalFiles?
    private var canWriteDiary = true
    private var lastCheck: Date?
    #if DEBUG
    private let usesTestData: Bool
    #endif

    init(bundle: Bundle = .main) {
        let fm = FileManager.default
        var cacheFolder = fm.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("UFDiningMenus", isDirectory: true)
        var diaryFolder = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("UFDiningTracker", isDirectory: true)

        #if DEBUG
        if let run = ProcessInfo.processInfo.environment["UF_UI_TEST_RUN"], let id = UUID(uuidString: run) {
            usesTestData = true
            cacheFolder = nil
            diaryFolder = fm.temporaryDirectory.appendingPathComponent("UFTests-" + id.uuidString, isDirectory: true)
        } else {
            usesTestData = false
        }
        #endif

        cache = cacheFolder.map(LocalFiles.init)
        diary = diaryFolder.map(LocalFiles.init)
        extraLocations = Self.bundledDirectory("AdditionalVenues", bundle: bundle)
        let cached = cache.flatMap { try? $0.read("locations.json") }.flatMap { try? MenuFeed.decodeDirectory($0) }
        locations = VenueDirectory.merged(
            feed: cached?.locations ?? Self.bundledDirectory("CampusDirectory", bundle: bundle),
            additional: extraLocations
        )
        loadCachedMenus()
        loadDiary()
        #if DEBUG
        if usesTestData { loadSimulatorMenus() }
        #endif
    }

    func refresh(force: Bool = false) async {
        let now = Date.now
        let day = CampusDay.key(now)
        let dayChanged = day != today
        if dayChanged {
            today = day
            tomorrow = CampusDay.key(now, offset: 1)
            loadCachedMenus()
        }

        #if DEBUG
        if usesTestData {
            if dayChanged { loadSimulatorMenus() }
            return
        }
        #endif

        // Retry sooner after an unsuccessful check and avoid overlapping requests.
        let interval: TimeInterval = failedDays.isEmpty && !menus.values.contains(where: \.isSavedCopy) ? 900 : 120
        guard !isRefreshing,
              force || dayChanged || lastCheck.map({ now.timeIntervalSince($0) >= interval }) != false
        else { return }

        isRefreshing = true
        defer { isRefreshing = false }
        let next = CampusDay.key(now, offset: 1)
        async let newDirectory = feed.directory()
        async let dayMenu = fetchMenu(day)
        async let nextMenu = fetchMenu(next)
        let directory = try? await newDirectory
        let first = await dayMenu
        let second = await nextMenu
        guard !Task.isCancelled else { return }
        lastCheck = now

        if let (directory, bytes) = directory {
            locations = VenueDirectory.merged(feed: directory.locations, additional: extraLocations)
            try? cache?.write(bytes, "locations.json")
        }
        apply(first, for: day)
        apply(second, for: next)
        cache?.pruneMenus(before: CampusDay.key(now, offset: -7))
    }

    func availability(for day: String) -> MenuAvailability {
        if let saved = menus[day] { return saved.isSavedCopy ? .saved : .published }
        if isRefreshing { return .checking }
        return failedDays[day] ?? .checking
    }

    func postedCount(for day: String) -> Int {
        locations.reduce(into: 0) { count, venue in
            if menu(for: venue, day: day)?.value.hasFood == true { count += 1 }
        }
    }

    func menu(for venue: CampusVenue, day: String) -> MenuCopy<VenueMenu>? {
        let published = menus[day].flatMap { snapshot in
            snapshot.value.venues[venue.id].map { MenuCopy(value: $0, isSavedCopy: snapshot.isSavedCopy) }
        }
        if published?.value.hasFood == true || published?.value.status == "closed" { return published }
        let truck = truckMenus[truckKey(venue, day: day)]
        if let truck, truck.value.hasFood || truck.value.status == "closed" || published == nil {
            return truck
        }
        return published
    }

    func isLoadingTruck(_ venue: CampusVenue, day: String) -> Bool {
        loadingTruckMenus.contains(truckKey(venue, day: day))
    }

    func matches(_ query: MenuQuery, day: String, limit: Int) -> [DishMatch] {
        guard !query.isEmpty, limit > 0 else { return [] }
        var matches: [DishMatch] = []
        for venue in locations {
            guard let menu = menu(for: venue, day: day), menu.value.status != "closed" else { continue }
            for period in menu.value.periods {
                for (index, item) in period.items.enumerated() {
                    guard query.matches([item.name, item.station, venue.name, venue.group].joined(separator: " "))
                    else { continue }
                    matches.append(DishMatch(id: .init(venue: venue.id, period: period.id, item: index),
                                             venue: venue, period: period, item: item,
                                             isSavedCopy: menu.isSavedCopy || menu.value.status == "stale" || period.stale == true))
                    if matches.count == limit { return matches }
                }
            }
        }
        return matches
    }

    func refreshTruck(_ venue: CampusVenue, day: String) async {
        #if DEBUG
        if usesTestData { return }
        #endif

        let published = menus[day]?.value.venues[venue.id]
        guard venue.kind == .foodTruck, published?.hasFood != true, published?.status != "closed",
              venue.id.count == 24, venue.id.allSatisfy(\.isHexDigit), CampusDay.date(day) != nil else { return }
        let key = truckKey(venue, day: day)
        guard loadingTruckMenus.insert(key).inserted else { return }
        defer { loadingTruckMenus.remove(key) }

        if truckMenus[key] == nil,
           let bytes = try? cache?.read(key + ".json"),
           let menu = try? MenuFeed.decodeTruckMenu(bytes, locationID: venue.id, day: day) {
            truckMenus[key] = MenuCopy(value: menu, isSavedCopy: true)
        }
        let result = try? await feed.truckMenu(locationID: venue.id, day: day)
        guard !Task.isCancelled, day == today || day == tomorrow else { return }
        if let (menu, bytes) = result, menu.hasFood || truckMenus[key]?.value.hasFood != true || menu.status == "closed" {
            truckMenus[key] = MenuCopy(value: menu, isSavedCopy: false)
            try? cache?.write(bytes, key + ".json")
        } else if let saved = truckMenus[key] {
            truckMenus[key] = MenuCopy(value: saved.value, isSavedCopy: true)
        }
    }

    func save(_ entry: FoodEntry) -> Bool {
        var updated = log
        updated.save(entry)
        return writeDiary(updated)
    }

    @discardableResult
    func remove(_ entry: FoodEntry) -> Bool {
        var updated = log
        updated.remove(entry.id)
        return writeDiary(updated)
    }

    func changeGoals(_ goals: Goals) -> Bool {
        var updated = log
        updated.goals = goals
        return writeDiary(updated)
    }

    func toggleFavorite(_ venue: CampusVenue) {
        var updated = log
        updated.toggleFavorite(venue.id)
        _ = writeDiary(updated)
    }

    func importLog(_ backup: FoodLog) -> Bool {
        var updated = log
        updated.merge(backup)
        return writeDiary(updated)
    }

    func suggestions(in items: [MenuItem]) -> [MenuItem] {
        let totals = Nutrition.total(log.entries(for: today))
        let calorieBudget = max(0, log.goals.calories - (totals.calories ?? 0))
        let proteinBudget = max(0, log.goals.protein - (totals.protein ?? 0))
        return items.filter { item in
            guard let calories = item.nutrition.calories, item.nutrition.hasFullMacros else { return false }
            return calories > 0 && calories <= calorieBudget
        }.sorted { left, right in
            let a = min(left.nutrition.protein ?? 0, proteinBudget)
            let b = min(right.nutrition.protein ?? 0, proteinBudget)
            if a == b { return (left.nutrition.calories ?? 0) < (right.nutrition.calories ?? 0) }
            return a > b
        }.prefix(5).map { $0 }
    }

    private func truckKey(_ venue: CampusVenue, day: String) -> String { day + "-truck-" + venue.id }

    private func fetchMenu(_ day: String) async -> Result<(CampusMenu, Data), Error> {
        do { return .success(try await feed.menu(day)) }
        catch { return .failure(error) }
    }

    private func apply(_ result: Result<(CampusMenu, Data), Error>, for day: String) {
        guard day == today || day == tomorrow else { return }
        switch result {
        case let .success((newMenu, bytes)):
            try? cache?.write(bytes, day + ".json")
            menus[day] = MenuCopy(value: newMenu, isSavedCopy: false)
            failedDays.removeValue(forKey: day)
            lastSuccessfulCheck = .now
        case let .failure(error):
            failedDays[day] = (error as? MenuFeed.FeedError) == .notPublished ? .notPosted : .unavailable
            if let old = menus[day] { menus[day] = MenuCopy(value: old.value, isSavedCopy: true) }
        }
    }

    private func loadCachedMenus() {
        let currentDays = Set([today, tomorrow])
        menus = menus.filter { currentDays.contains($0.key) }
        truckMenus = truckMenus.filter { currentDays.contains(String($0.key.prefix(10))) }
        failedDays = failedDays.filter { currentDays.contains($0.key) }
        for day in currentDays where menus[day] == nil {
            if let data = try? cache?.read(day + ".json"),
               let menu = try? MenuFeed.decodeMenu(data, for: day) {
                menus[day] = MenuCopy(value: menu, isSavedCopy: true)
            }
        }
    }

    private func loadDiary() {
        guard let diary else { return }
        do {
            log = try FoodLog.decodeBackup(diary.read("food-log.json"))
        } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {
            // The first launch has no diary yet.
        } catch {
            canWriteDiary = false
            saveError = "Your saved log could not be read. Its file is still on this device."
        }
    }

    private func writeDiary(_ updated: FoodLog) -> Bool {
        guard let diary, canWriteDiary else {
            saveError = "The food log is unavailable on this device."
            return false
        }
        do {
            try diary.write(JSONEncoder().encode(updated), "food-log.json")
            log = updated
            return true
        } catch {
            saveError = "There was a problem saving your food log. Please try again."
            return false
        }
    }

    private static func bundledDirectory(_ name: String, bundle: Bundle) -> [CampusVenue] {
        guard let url = bundle.url(forResource: name, withExtension: "json"),
              let bytes = try? Data(contentsOf: url),
              let directory = try? MenuFeed.decodeDirectory(bytes) else { return [] }
        return directory.locations
    }

    #if DEBUG
    private func loadSimulatorMenus() {
        guard let hall = locations.first(where: { $0.name.contains("The Eatery") }) else { return }
        let lunch = MealPeriod(id: "lunch", name: "Lunch", items: [
            MenuItem(name: "Grilled Chicken Bowl", station: "Grill", portion: "1 bowl",
                     nutrition: Nutrition(calories: 460, protein: 36, carbs: 49, fat: 13), qualifiers: [:]),
            MenuItem(name: "Seasonal Fruit Cup", station: "Market", portion: "1 cup",
                     nutrition: Nutrition(calories: 95, protein: 1, carbs: 24, fat: 0), qualifiers: [:])
        ], stale: nil, unavailable: nil)
        let tomorrowLunch = MealPeriod(id: "lunch", name: "Lunch", items: [
            MenuItem(name: "Braised Tofu Bowl", station: "Grill", portion: "1 bowl",
                     nutrition: Nutrition(calories: 390, protein: 19, carbs: 47, fat: 14), qualifiers: [:])
        ], stale: nil, unavailable: nil)
        for (day, period) in [(today, lunch), (tomorrow, tomorrowLunch)] {
            let menu = CampusMenu(date: day, venues: [hall.id: VenueMenu(status: "ready", periods: [period])])
            menus[day] = MenuCopy(value: menu, isSavedCopy: false)
        }
        lastSuccessfulCheck = .now
    }
    #endif
}
