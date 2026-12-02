import XCTest

final class DiningFlowTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testFindDishLogServingAndPersist() {
        let app = launchApp()
        capture("01 Today", app)

        element("browse-menus", in: app).tap()
        assertVisible("campus-search", in: app)
        capture("02 Campus", app)
        app.buttons["Dishes"].firstMatch.tap()
        let field = app.textFields["campus-search"]
        field.tap()
        field.typeText("grilled chicken")
        let submit = app.keyboards.buttons["Search"]
        if submit.exists { submit.tap() }
        let dish = element("dish-62b9907ab63f1e08defdd0bb-lunch-0", in: app)
        XCTAssertTrue(dish.waitForExistence(timeout: 8))
        if !dish.isHittable { app.swipeUp() }
        dish.tap()

        let preset = element("serving-1.5", in: app)
        XCTAssertTrue(preset.waitForExistence(timeout: 8))
        preset.tap()
        XCTAssertTrue(app.staticTexts["serving-total"].label.contains("690"))
        capture("03 Serving editor", app)
        app.buttons["save-food"].tap()
        app.tabBars.buttons["Today"].tap()
        XCTAssertTrue(app.staticTexts["calories-total"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts["calories-total"].label, "690")
        capture("04 Logged meal", app)

        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["calories-total"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts["calories-total"].label, "690")
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["Logged days"].waitForExistence(timeout: 8))
        capture("05 History", app)
    }

    func testSavePlaceAndSwitchMenuDate() {
        let app = launchApp()
        app.tabBars.buttons["Campus"].tap()
        let hall = element("venue-62b9907ab63f1e08defdd0bb", in: app)
        XCTAssertTrue(hall.waitForExistence(timeout: 8))
        if !hall.isHittable { app.swipeUp() }
        hall.tap()
        let favorite = app.buttons["favorite-venue"]
        XCTAssertTrue(favorite.waitForExistence(timeout: 8))
        favorite.tap()
        XCTAssertEqual(favorite.label, "Remove from saved places")
        capture("06 Location menu", app)
        app.segmentedControls.buttons["Tomorrow"].firstMatch.tap()
        assertVisible("menu-item-0", in: app)
        XCTAssertTrue(element("menu-item-0", in: app).label.contains("Braised Tofu Bowl"))
        XCTAssertFalse(app.buttons["Log food manually"].exists)

        app.terminate()
        app.launch()
        app.tabBars.buttons["Campus"].tap()
        let filter = element("venue-filter", in: app)
        XCTAssertTrue(filter.waitForExistence(timeout: 8))
        filter.tap()
        app.buttons["Saved places"].firstMatch.tap()
        XCTAssertTrue(hall.waitForExistence(timeout: 8))
        XCTAssertFalse(element("venue-62a8c2b8a9f13a0de3af64c4", in: app).exists)
    }

    func testManualLogWithUnknownNutrition() {
        let app = launchApp()
        element("log-food", in: app).tap()
        let name = app.textFields["food-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["save-food"].isEnabled)
        name.tap()
        name.typeText("Campus coffee")
        app.buttons["save-food"].tap()
        XCTAssertTrue(app.staticTexts["calories-total"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts["calories-total"].label, "—")

        app.tabBars.buttons["Settings"].tap()
        assertVisible("export-backup", in: app)
        capture("07 Settings", app)
    }

    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["UF_UI_TEST_RUN"] = UUID().uuidString
        app.launch()
        assertVisible("browse-menus", in: app)
        return app
    }

    private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func assertVisible(_ id: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element(id, in: app).waitForExistence(timeout: 8), file: file, line: line)
    }

    private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
