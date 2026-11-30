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
            "portion":"1 cup","calories":104,"protein":null,"carbs":20,"qualifiers":{"fat":"<1"},"fat":1}]}
        ]},"unavailable":{"status":"unavailable"}}}
        """.utf8)
        let menu = try MenuFeed.decodeMenu(bytes, for: "2026-11-30")
        let row = try XCTUnwrap(menu.venues["broward"]?.periods.first?.items.first)
        XCTAssertEqual(row.nutrition.calories, 104)
        XCTAssertNil(row.nutrition.protein)
        XCTAssertEqual(row.qualifiers["fat"], "<1")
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

    func testLocalizedFoodEntryRejectsInvalidInputs() {
        XCTAssertEqual(FoodInput.nonnegative("1,5", locale: Locale(identifier: "es_ES")), 1.5)
        XCTAssertEqual(FoodInput.nonnegative("0"), 0)
        XCTAssertNil(FoodInput.nonnegative("-1"))
        XCTAssertNil(FoodInput.nonnegative("NaN"))
        XCTAssertNil(FoodInput.nonnegative(""))
    }
}
