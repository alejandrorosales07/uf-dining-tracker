import Foundation
import SwiftUI

struct SavedMenu {
    let value: CampusMenu
    let isSavedCopy: Bool
}

struct SavedTruckMenu {
    let value: VenueMenu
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
    @Published private(set) var menus: [String: SavedMenu] = [:]
    @Published private(set) var truckMenus: [String: SavedTruckMenu] = [:]
    @Published private(set) var loadingTruckMenus: Set<String> = []
    @Published private(set) var log = FoodLog()
    @Published private(set) var isRefreshing = false
    @Published var saveError: String?

    private let feed = MenuFeed()
    private let extraLocations: [CampusVenue]
    private let cache: LocalFiles?
    private let diary: LocalFiles?
    private var canWriteDiary = true
    private var lastCheck: Date?

    init(bundle: Bundle = .main) {
        let fm = FileManager.default
        cache = fm.urls(for: .cachesDirectory, in: .userDomainMask).first.map {
            LocalFiles(directory: $0.appendingPathComponent("UFDiningMenus", isDirectory: true))
        }
        diary = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first.map {
            LocalFiles(directory: $0.appendingPathComponent("UFDiningTracker", isDirectory: true))
        }
        extraLocations = Self.bundledDirectory("AdditionalVenues", bundle: bundle)
        let cached = cache.flatMap { try? $0.read("locations.json") }.flatMap { try? MenuFeed.decodeDirectory($0) }
        locations = VenueDirectory.merged(
            feed: cached?.locations ?? Self.bundledDirectory("CampusDirectory", bundle: bundle),
            additional: extraLocations
        )
        loadCachedMenus()
        loadDiary()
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
        guard !isRefreshing,
              force || dayChanged || lastCheck.map({ now.timeIntervalSince($0) >= 900 }) != false
        else { return }

        isRefreshing = true
        defer { isRefreshing = false }
        let requestedTomorrow = tomorrow
        async let newDirectory = feed.directory()
        async let dayMenu = feed.menu(day)
        async let nextMenu = feed.menu(requestedTomorrow)
        let directory = try? await newDirectory
        let first = try? await dayMenu
        let second = try? await nextMenu
        guard !Task.isCancelled else { return }
        lastCheck = now

        if let (directory, bytes) = directory {
            locations = VenueDirectory.merged(feed: directory.locations, additional: extraLocations)
            try? cache?.write(bytes, "locations.json")
        }
        apply(first, day: day)
        apply(second, day: requestedTomorrow)
        cache?.pruneMenus(before: CampusDay.key(now, offset: -7))
    }

    func save(_ entry: FoodEntry) -> Bool {
        var updated = log
        updated.save(entry)
        return writeDiary(updated)
    }

    func truckKey(_ venue: CampusVenue, day: String) -> String {
        day + "-truck-" + venue.id
    }

    func refreshTruck(_ venue: CampusVenue, day: String) async {
        guard venue.kind == .foodTruck, menus[day]?.value.venues[venue.id] == nil,
              venue.id.count == 24, venue.id.allSatisfy(\.isHexDigit), CampusDay.date(day) != nil else { return }
        let key = truckKey(venue, day: day)
        guard loadingTruckMenus.insert(key).inserted else { return }
        defer { loadingTruckMenus.remove(key) }

        if truckMenus[key] == nil,
           let bytes = try? cache?.read(key + ".json"),
           let menu = try? MenuFeed.decodeTruckMenu(bytes, locationID: venue.id, day: day) {
            truckMenus[key] = SavedTruckMenu(value: menu, isSavedCopy: true)
        }
        let result = try? await feed.truckMenu(locationID: venue.id, day: day)
        guard !Task.isCancelled else { return }
        if let (menu, bytes) = result, menu.hasFood || truckMenus[key]?.value.hasFood != true || menu.status == "closed" {
            truckMenus[key] = SavedTruckMenu(value: menu, isSavedCopy: false)
            try? cache?.write(bytes, key + ".json")
        } else if let saved = truckMenus[key] {
            truckMenus[key] = SavedTruckMenu(value: saved.value, isSavedCopy: true)
        }
    }

    func remove(_ entry: FoodEntry) {
        var updated = log
        updated.remove(entry.id)
        _ = writeDiary(updated)
    }

    func changeGoals(_ goals: Goals) -> Bool {
        var updated = log
        updated.goals = goals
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

    private func apply(_ result: (CampusMenu, Data)?, day: String) {
        if let (newMenu, bytes) = result {
            try? cache?.write(bytes, day + ".json")
            if day == today || day == tomorrow {
                menus[day] = SavedMenu(value: newMenu, isSavedCopy: false)
            }
        } else if let old = menus[day] {
            menus[day] = SavedMenu(value: old.value, isSavedCopy: true)
        }
    }

    private func loadCachedMenus() {
        menus = menus.filter { $0.key == today || $0.key == tomorrow }
        for day in [today, tomorrow] where menus[day] == nil {
            if let data = try? cache?.read(day + ".json"),
               let menu = try? MenuFeed.decodeMenu(data, for: day) {
                menus[day] = SavedMenu(value: menu, isSavedCopy: true)
            }
        }
    }

    private func loadDiary() {
        guard let diary else { return }
        do {
            log = try JSONDecoder().decode(FoodLog.self, from: diary.read("food-log.json"))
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
}
