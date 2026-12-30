import XCTest

/// Schermen voor de App Store-schermafbeeldingen (alleen demo-branch, niet mergen).
/// Voorbeeldpagina met verzonnen accounts; de app en het filter zijn echt.
final class Winkelbeelden: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func launch(_ path: String, _ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-zerophone.onboardingDone", "YES", "-zerophone.demo", path,
                               "-zerophone.winkel", "YES",
                               "-zerophone.setup.screenTimeDone", "YES", "-zerophone.setup.pinDone", "YES",
                               "-AppleLanguages", "(nl)", "-AppleLocale", "nl_NL"] + extra
        app.launch()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 90))
        sleep(6)
        return app
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot(), quality: .original)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func swipeUp(_ app: XCUIApplication, from: Double = 0.72, to: Double = 0.28) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: from))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: to)),
                   withVelocity: XCUIGestureVelocity(700), thenHoldForDuration: 0)
    }

    func test1Berichten() {
        _ = launch("/direct/inbox/")
        shot("1-berichten")
    }

    func test2Feed() {
        let app = launch("/")
        shot("2-feed-boven")
        for _ in 0..<8 { swipeUp(app); sleep(1) }
        sleep(3)
        shot("2b-feed-einde")
    }

    func test3Video() {
        let app = launch("/direct/t/1/")
        shot("3-chat")
        let card = app.webViews.buttons["Video van Sem"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        card.tap()
        sleep(4)
        for _ in 0..<2 { swipeUp(app, from: 0.68, to: 0.3); sleep(1) }
        sleep(2)
        shot("3b-video")
    }

    func test4Tab() {
        let app = launch("/direct/inbox/")
        app.tabBars.buttons["Zerophone"].tap()
        sleep(2)
        shot("4-tab")
        app.swipeUp()
        sleep(2)
        shot("4b-tab-lager")
    }

    func test5Vraag() {
        let app = launch("/direct/inbox/", ["-zerophone.testQuestion", "YES"])
        XCTAssertTrue(app.buttons["Nee, laat dicht"].waitForExistence(timeout: 30))
        sleep(3)
        shot("5-vraag")
    }

    /// Als laatste: het verzoek blijft in de sleutelhanger staan.
    func test6Schakelaar() {
        let app = launch("/direct/inbox/")
        app.tabBars.buttons["Zerophone"].tap()
        sleep(1)
        app.buttons["Instellingen"].firstMatch.tap()
        let toggle = app.switches["Reels blokkeren"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        sleep(1)
        shot("6-instellingen")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        sleep(3)
        shot("6b-schakelaar")
    }
}
