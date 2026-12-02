import Foundation
import XCTest
@testable import DiningCore

final class DiningCoreTests: XCTestCase {
    func testMenuDateChangesAtGainesvilleMidnight() throws {
        let iso = ISO8601DateFormatter()
        let before = try XCTUnwrap(iso.date(from: "2026-12-01T04:59:59Z"))
        let after = try XCTUnwrap(iso.date(from: "2026-12-01T05:00:00Z"))
        XCTAssertEqual(CampusDay.key(before), "2026-11-30")
        XCTAssertEqual(CampusDay.key(before, offset: 1), "2026-12-01")
        XCTAssertEqual(CampusDay.key(after), "2026-12-01")
    }

    func testMenuDecodesMissingNutrientsAndRejectsWrongDate() throws {
        let bytes = Data("""
        {"date":"2026-11-30","venues":{"broward":{"status":"ready","periods":[
          {"id":"1","name":"Lunch","items":[{"name":"Rice","station":"Entrées",
            "portion":"1 cup","calories":104,"protein":null,"carbs":20,"qualifiers":{"fat":"<1"},"fat":1},
            {"name":"Burrito","portion":"1 burrito","calories":null,"qualifiers":{"calories":"740–1010"}}]}
        ]},"unavailable":{"status":"unavailable"}}}
        """.utf8)
        let menu = try MenuFeed.decodeMenu(bytes, for: "2026-11-30")
        let row = try XCTUnwrap(menu.venues["broward"]?.periods.first?.items.first)
        XCTAssertEqual(row.nutrition.calories, 104)
        XCTAssertNil(row.nutrition.protein)
        XCTAssertEqual(row.qualifiers["fat"], "<1")
        let range = try XCTUnwrap(menu.venues["broward"]?.periods.first?.items.last)
        XCTAssertNil(range.nutrition.calories)
        XCTAssertEqual(range.qualifiers["calories"], "740–1010")
        XCTAssertEqual(menu.venues["unavailable"]?.periods.count, 0)
        XCTAssertThrowsError(try MenuFeed.decodeMenu(bytes, for: "2026-12-01"))
    }

    func testDirectoryKeepsFeedAndNonDuplicateExtras() {
        let live = CampusVenue(id: "a", name: "Café", building: "Shands", sourceUrl: "https://example.org/a")
        let duplicate = CampusVenue(id: "b", name: "CAFE", building: "Shands", sourceUrl: "https://example.org/b")
        let extra = CampusVenue(id: "c", name: "Track Cafe", building: "Athletics", sourceUrl: "https://example.org/c")
        XCTAssertEqual(Set(VenueDirectory.merged(feed: [live], additional: [duplicate, extra]).map(\.id)), ["a", "c"])
    }

    func testFoodTruckFeedPreservesServingAndBothNumericFormats() throws {
        let bytes = Data("""
        {"date":"2026-12-04","locationId":"truck","menu":{"date":"2026-12-04","period":{
         "id":"1","name":"Every Day","categories":[{"name":"Coffee","items":[{
          "name":"Cappuccino","portion":"small","calories":140.0,"nutrients":[
           {"name":"Total Fat","value":4.0,"valueNumeric":4.0},
           {"name":"Protein (g)","value":"less than 1 gram","valueNumeric":"1"},
           {"name":"Sodium (mg)","value":"-","valueNumeric":0}
          ]}]}]}}}
        """.utf8)
        let menu = try MenuFeed.decodeTruckMenu(bytes, locationID: "truck", day: "2026-12-04")
        let item = try XCTUnwrap(menu.periods.first?.items.first)
        XCTAssertEqual(item.portion, "small")
        XCTAssertEqual(item.nutrition.calories, 140)
        XCTAssertEqual(item.nutrition.fat, 4)
        XCTAssertEqual(item.qualifiers["protein"], "<1")
        XCTAssertNil(item.nutrition.sodium)
        XCTAssertThrowsError(try MenuFeed.decodeTruckMenu(bytes, locationID: "other", day: "2026-12-04"))
    }

    func testServingChangesPersistAndKeepUnknownValues() throws {
        let id = UUID()
        func makeEntry(_ servings: Double) -> FoodEntry {
            FoodEntry(id: id, day: "2026-11-30", name: "Soup", venue: nil, portion: "1 cup",
                      servings: servings, nutrition: Nutrition(calories: 100, sodium: 350), qualifiers: [:])
        }
        var log = FoodLog()
        log.save(makeEntry(1))
        log.save(makeEntry(1.5))
        let saved = try JSONDecoder().decode(FoodLog.self, from: JSONEncoder().encode(log))
        let entries = saved.entries(for: "2026-11-30")
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(Nutrition.total(entries).calories, 150)
        XCTAssertEqual(Nutrition.total(entries).sodium, 525)
        XCTAssertNil(Nutrition.total(entries).protein)
        XCTAssertEqual(saved.entries(for: "2026-12-01").count, 0)
    }

    func testFoodTruckKeepsExplicitZeroAndLeavesMissingCaloriesBlank() throws {
        let bytes = Data("""
        {"date":"2026-12-04","locationId":"truck","menu":{"date":"2026-12-04","period":{
         "id":"1","name":"Every Day","categories":[{"items":[
          {"name":"Beignets","calories":0,"nutrients":[{"name":"Calories","value":""}]},
          {"name":"Water","calories":0,"nutrients":[{"name":"Calories","value":"0"}]}
         ]}]}}}
        """.utf8)
        let menu = try MenuFeed.decodeTruckMenu(bytes, locationID: "truck", day: "2026-12-04")
        let items = try XCTUnwrap(menu.periods.first?.items)
        XCTAssertNil(items[0].nutrition.calories)
        XCTAssertEqual(items[1].nutrition.calories, 0)
    }

    func testLocalizedFoodEntryRejectsInvalidInputs() {
        XCTAssertEqual(FoodInput.nonnegative("1,5", locale: Locale(identifier: "es_ES")), 1.5)
        XCTAssertEqual(FoodInput.nonnegative("0"), 0)
        XCTAssertNil(FoodInput.nonnegative("-1"))
        XCTAssertNil(FoodInput.nonnegative("NaN"))
        XCTAssertNil(FoodInput.nonnegative(""))
    }

    func testLegacyDiaryCanBeReadWithoutMealOrFavorites() throws {
        let log = try FoodLog.decodeBackup(Data("""
        {"goals":{"calories":2000,"protein":150,"carbs":250,"fat":70},
         "entries":[{"id":"4EE59235-8AF7-43DF-9E1B-19556CA6122E","day":"2026-12-01",
                     "name":"Soup","portion":"","servings":2,"nutrition":{"calories":125},"qualifiers":{}}]}
        """.utf8))
        XCTAssertNil(log.entries[0].meal)
        XCTAssertTrue(log.favorites.isEmpty)
        XCTAssertEqual(log.entries[0].total.calories, 250)
        XCTAssertNil(log.entries[0].total.protein)
    }

    func testBackupMergeKeepsLocalEditsAndIsIdempotent() throws {
        var current = FoodLog()
        var backup = FoodLog()
        let identity = UUID()
        let edited = FoodEntry(id: identity, day: "2026-12-01", name: "Cafe soup", venue: nil,
                               portion: "", servings: 1.5, nutrition: Nutrition(calories: 100),
                               qualifiers: [:], meal: .lunch)
        let older = FoodEntry(id: identity, day: edited.day, name: edited.name, venue: nil,
                               portion: "", servings: 1, nutrition: edited.nutrition, qualifiers: [:])
        let fresh = FoodEntry(id: UUID(), day: "2026-11-30", name: "Coffee", venue: nil,
                              portion: "", servings: 1, nutrition: Nutrition(), qualifiers: [:])
        current.save(edited)
        current.toggleFavorite("cafe")
        backup.save(older)
        backup.save(fresh)
        backup.toggleFavorite("market")
        backup.goals.calories = 1800
        let imported = try FoodLog.decodeBackup(JSONEncoder().encode(backup))
        current.merge(imported)
        current.merge(imported)
        XCTAssertEqual(current.entries, [edited, fresh])
        XCTAssertEqual(current.goals.calories, 2000)
        XCTAssertEqual(current.favorites, ["cafe", "market"])
        var freshInstall = FoodLog()
        freshInstall.merge(imported)
        XCTAssertEqual(freshInstall.goals.calories, 1800)
    }

    func testBackupRejectsDuplicateAndInvalidEntries() throws {
        var log = FoodLog()
        let identity = UUID()
        let valid = FoodEntry(id: identity, day: "2026-12-01", name: "Rice", venue: nil,
                              portion: "", servings: 1, nutrition: Nutrition(calories: 125), qualifiers: [:])
        log.entries = [valid, valid]
        XCTAssertThrowsError(try FoodLog.decodeBackup(JSONEncoder().encode(log)))
        log.entries = [FoodEntry(id: identity, day: "2026-02-31", name: "Rice", venue: nil,
                                portion: "", servings: 1, nutrition: Nutrition(calories: -5), qualifiers: [:])]
        XCTAssertThrowsError(try FoodLog.decodeBackup(JSONEncoder().encode(log)))
    }

    func testLiveTruckRetainsVenueDetailsAndSearchMatchesAccents() throws {
        let live = CampusVenue(id: "truck", name: "Café de UF", building: "", sourceUrl: "https://example.org/truck")
        let extra = CampusVenue(id: "truck", name: "Café de UF", building: "Food Trucks",
                                sourceUrl: "https://example.org/hours", kind: .foodTruck, detail: "Check the schedule")
        let merged = VenueDirectory.merged(feed: [live], additional: [extra])
        XCTAssertEqual(merged.count, 1)
        let venue = try XCTUnwrap(merged.first)
        XCTAssertEqual(venue.kind, .foodTruck)
        XCTAssertEqual(venue.group, "Food Trucks")
        XCTAssertEqual(venue.sourceUrl, live.sourceUrl)
        XCTAssertTrue(MenuQuery("cafe   TRUCKS").matches(venue.name + " " + venue.group))
        XCTAssertFalse(MenuQuery("cafe Friday").matches(venue.name + " " + venue.group))
    }

    func testEmptyMenuDoesNotReplaceCachedData() {
        let bytes = Data(#"{"date":"2026-12-01","venues":{}}"#.utf8)
        XCTAssertThrowsError(try MenuFeed.decodeMenu(bytes, for: "2026-12-01"))
    }
}
