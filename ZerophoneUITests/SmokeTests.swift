import XCTest

/// Start de app echt op en tikt erin. Build 10 crashte bij de eerste tik op Instagram; dit vangt
/// zoiets voordat een build naar TestFlight gaat. Maakt schermafdrukken (niet ingelogd).
final class SmokeTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func launch(onboarded: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-zerophone.onboardingDone", onboarded ? "YES" : "NO"]
        app.launch()
        return app
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func testEersteStart() {
        let app = launch(onboarded: false)
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        sleep(2)
        shot("1-eerste-start")
    }

    func testInstagramTikkenEnVegen() {
        let app = launch(onboarded: true)
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 30))
        sleep(12)
        shot("2-instagram")
        let web = app.webViews.firstMatch
        web.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
        web.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        sleep(2)
        shot("3-na-tikken")
        web.swipeUp()
        web.swipeDown()
        XCTAssertEqual(app.state, .runningForeground)
        app.tabBars.buttons["Instagram"].tap()
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        sleep(2)
        shot("4-na-achtergrond")
    }

    func testZerophoneTabEnInstellingen() {
        let app = launch(onboarded: true)
        let tab = app.tabBars.buttons["Zerophone"]
        XCTAssertTrue(tab.waitForExistence(timeout: 20))
        tab.tap()
        sleep(2)
        shot("5-zerophone")
        let settings = app.buttons["Instellingen"].firstMatch
        for _ in 0..<5 where !settings.isHittable { app.swipeUp() }
        shot("6-filtercontrole")
        settings.tap()
        XCTAssertTrue(app.switches["Reels blokkeren"].waitForExistence(timeout: 10))
        shot("7-instellingen")
        XCTAssertEqual(app.state, .runningForeground)
    }
}
