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
