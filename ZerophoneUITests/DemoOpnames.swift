import XCTest

/// Speelt de scènes voor de promovideo's af; de workflow neemt intussen het scherm op.
final class DemoOpnames: XCTestCase {
    private func launch(_ path: String, _ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-zerophone.onboardingDone", "YES", "-zerophone.demo", path,
                               "-AppleLanguages", "(nl)", "-AppleLocale", "nl_NL"] + extra
        app.launch()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 60))
        sleep(5)
        return app
    }

    private func at(_ app: XCUIApplication, _ x: Double, _ y: Double) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    private func swipe(_ app: XCUIApplication, from: Double, to: Double, speed: Double = 900) {
        at(app, 0.7, from).press(forDuration: 0.05, thenDragTo: at(app, 0.7, to),
                                 withVelocity: XCUIGestureVelocity(speed), thenHoldForDuration: 0)
    }

    func testBed() {
        let app = launch("/direct/t/1/")
        let card = app.webViews.buttons["Video van Sem"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        card.tap()
        sleep(3)
        for _ in 0..<5 { swipe(app, from: 0.68, to: 0.3); sleep(1) }
        sleep(4)
    }

    func testTrein() {
        let app = launch("/")
        for _ in 0..<5 { swipe(app, from: 0.72, to: 0.28, speed: 700); sleep(1) }
        for _ in 0..<4 { swipe(app, from: 0.68, to: 0.3); sleep(1) }
        sleep(3)
    }

    func testUurSchakelaar() {
        let app = launch("/direct/inbox/")
        app.tabBars.buttons["Zerophone"].tap()
        sleep(1)
        app.buttons["Instellingen"].firstMatch.tap()
        let toggle = app.switches["Reels blokkeren"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        sleep(1)
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        sleep(5)
    }

    func testUurVraag() {
        let app = launch("/direct/inbox/", ["-zerophone.testQuestion", "YES"])
        let no = app.buttons["Nee, laat dicht"]
        XCTAssertTrue(no.waitForExistence(timeout: 30))
        sleep(4)
        no.tap()
        sleep(4)
    }
}
