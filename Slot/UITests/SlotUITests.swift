import XCTest

/// Loopt door de schermen van het slot met nagedane toestemming: in de simulator geeft iOS die niet.
/// Het blokkeerscherm zelf en het echte blokkeren zijn alleen op een iPhone te testen.
final class SlotUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func open(demo: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-zerophone.onboardingDone", "YES", "-zerophone.setup.screenTimeDone", "NO",
                               "-zerophone.testSlot", demo ? "YES" : "NO"]
        app.launch()
        let tab = app.tabBars.buttons["Zerophone"]
        XCTAssertTrue(tab.waitForExistence(timeout: 30))
        tab.tap()
        return app
    }

    func testZonderToestemming() {
        let app = open(demo: false)
        app.buttons["Zet de echte app vast"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Geef toestemming"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Kies de app"].isEnabled)
        sleep(4)   // na 3 seconden oordeelt de app of een slot stuk is; hier stond er nog geen aan
        XCTAssertTrue(app.staticTexts["Tik je straks uit gewoonte op Instagram, dan zie je een blokkeerscherm met een knop naar Zerophone."].exists)
        shot("20-slot-begin")
    }

    func testOpSlotEnBinnenTienMinutenTerug() {
        let app = open(demo: true)
        app.buttons["Zet de echte app vast"].firstMatch.tap()
        let on = app.buttons["Zet op slot"]
        XCTAssertTrue(on.waitForExistence(timeout: 10))
        shot("21-slot-klaar-om-dicht")
        on.tap()
        XCTAssertTrue(app.staticTexts["De gewone Instagram-app staat op slot"].waitForExistence(timeout: 10))
        shot("22-slot-dicht")
        app.navigationBars.buttons.firstMatch.tap()
        let settings = app.buttons["Instellingen"].firstMatch
        for _ in 0..<5 where !settings.isHittable { app.swipeUp() }
        settings.tap()
        let toggle = app.switches["Instagram-app op slot"]
        for _ in 0..<5 where !(toggle.exists && toggle.isHittable) { app.swipeUp() }
        shot("23-slot-instellingen")
        toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
        XCTAssertTrue(app.buttons["Instagram-app op slot zetten"].waitForExistence(timeout: 10))
    }
}
