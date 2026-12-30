import XCTest

/// Het scherm "Alleen vrienden" met verzonnen namen (startargument, alleen in Debug).
final class FriendsUITests: XCTestCase {
    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func testVriendenlijst() {
        let app = XCUIApplication()
        app.launchArguments = ["-zerophone.onboardingDone", "YES", "-zerophone.testFriends", "YES"]
        app.launch()
        let tab = app.tabBars.buttons["Zerophone"]
        XCTAssertTrue(tab.waitForExistence(timeout: 30))
        tab.tap()
        let row = app.buttons["Alleen vrienden"].firstMatch
        for _ in 0..<5 where !(row.waitForExistence(timeout: 3) && row.isHittable) { app.swipeUp() }
        row.tap()
        XCTAssertTrue(app.switches["Alleen vrienden"].waitForExistence(timeout: 10))
        sleep(1)
        shot("20-alleen-vrienden")
        app.swipeUp()
        sleep(1)
        shot("20b-alleen-vrienden-lager")
        app.swipeDown()
        app.buttons["Vrienden ophalen"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Klaar"].waitForExistence(timeout: 10))
        sleep(8)
        shot("22-ophalen")
        app.buttons["Klaar"].tap()
        XCTAssertTrue(app.buttons["Vrienden ophalen"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(app.state, .runningForeground)
    }
}
