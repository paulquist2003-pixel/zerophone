import XCTest

/// Speelt de scènes voor de promovideo's af; de workflow neemt intussen het scherm op.
final class DemoOpnames: XCTestCase {
    private func launch(_ path: String, _ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-zerophone.onboardingDone", "YES", "-zerophone.demo", path,
                               "-AppleLanguages", "(nl)", "-AppleLocale", "nl_NL"] + extra
        app.launch()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 60))
        _ = app.webViews.descendants(matching: .staticText).firstMatch.waitForExistence(timeout: 30)
        sleep(4)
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

    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    private func tab(_ app: XCUIApplication, _ name: String) { app.tabBars.buttons[name].tap() }

    private func find(_ app: XCUIApplication, _ element: XCUIElement) {
        for _ in 0..<7 where !(element.exists && element.isHittable) {
            swipe(app, from: 0.7, to: 0.4, speed: 500)
            sleep(1)
        }
        XCTAssertTrue(element.exists && element.isHittable, "niet in beeld: \(element)")
    }

    private func type(_ text: String, into app: XCUIApplication) {
        for letter in text { app.typeText(String(letter)); usleep(60_000) }
    }

    private func text(_ app: XCUIApplication, containing part: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    /// Eén berichtje beantwoorden en weg.
    func testBerichtje() {
        let app = launch("/direct/inbox/")
        let chat = app.webViews.buttons["Chat Noor"].firstMatch
        XCTAssertTrue(chat.waitForExistence(timeout: 20))
        chat.tap()
        let field = app.webViews.textFields["Bericht"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        sleep(1)
        field.tap()
        sleep(2)
        type("Bij mij! Half zeven?", into: app)
        sleep(1)
        app.webViews.buttons["Stuur"].firstMatch.tap()
        XCTAssertTrue(text(app, containing: "Bij mij! Half zeven?").waitForExistence(timeout: 5))
        sleep(2)
        XCUIDevice.shared.press(.home)
        sleep(4)
    }

    /// Alleen berichten aanzetten; het huisje brengt je daarna niet meer naar de feed.
    func testTentamen() {
        let app = launch("/")
        tab(app, "Zerophone")
        sleep(1)
        app.buttons["Instellingen"].firstMatch.tap()
        let toggle = app.switches["Alleen berichten"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        sleep(1)
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        sleep(3)
        app.buttons["Klaar"].tap()
        sleep(1)
        tab(app, "Instagram")
        XCTAssertTrue(app.webViews.buttons["Chat Studiegroep"].firstMatch.waitForExistence(timeout: 20))
        sleep(2)
        for _ in 0..<2 { app.webViews.links["Home"].firstMatch.tap(); sleep(2) }
        XCTAssertTrue(app.webViews.buttons["Chat Studiegroep"].firstMatch.exists)
        sleep(2)
    }

    /// Het vergrootglas: geen muur van video's, wel iemand opzoeken.
    func testVergrootglas() {
        let app = launch("/")
        let explore = app.webViews.links["Verkennen"].firstMatch
        if !explore.waitForExistence(timeout: 25) { NSLog("BOOM %@", app.webViews.firstMatch.debugDescription) }
        explore.tap()
        let field = app.webViews.textFields["Zoeken"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        sleep(4)
        field.tap()
        sleep(2)
        type("noor", into: app)
        XCTAssertTrue(text(app, containing: "noor.voorbeeld").waitForExistence(timeout: 5))
        sleep(4)
    }

    /// Echt tegengehouden vegen, daarna de teller.
    func testTeller() {
        let app = launch("/direct/t/1/")
        app.webViews.buttons["Video van Sem"].firstMatch.tap()
        sleep(3)
        for _ in 0..<7 { swipe(app, from: 0.68, to: 0.3); sleep(2) }
        tab(app, "Zerophone")
        sleep(3)
        let row = text(app, containing: "Vandaag tegengehouden")
        XCTAssertTrue(row.exists)
        row.tap()
        XCTAssertTrue(app.navigationBars["Tegengehouden"].waitForExistence(timeout: 10))
        sleep(5)
    }

    /// Een link uit een andere app plakken: die ene video, en niet de volgende.
    func testLink() {
        UIPasteboard.general.string = "https://www.instagram.com/reel/voorbeeld1/"
        let app = launch("/direct/inbox/")
        tab(app, "Zerophone")
        sleep(1)
        let paste = app.buttons.matching(NSPredicate(format: "label IN %@", ["Plak", "Paste"])).firstMatch
        find(app, paste)
        sleep(1)
        paste.tap()
        XCTAssertTrue(text(app, containing: "Hij zit er elke ochtend.").waitForExistence(timeout: 20))
        sleep(2)
        let play = app.webViews.buttons["Afspelen"].firstMatch
        if play.waitForExistence(timeout: 5) { play.tap() }
        sleep(4)
        for _ in 0..<3 { swipe(app, from: 0.68, to: 0.3); sleep(2) }
        sleep(2)
    }

    /// Een profiel dat je niet volgt, en de pagina Eerlijk vooraf.
    func testNadelen() {
        let app = launch("/onbekend.voorbeeld/")
        XCTAssertTrue(text(app, containing: "Je volgt dit account niet").waitForExistence(timeout: 15))
        sleep(4)
        tab(app, "Zerophone")
        let help = app.buttons["Hulp en uitleg"].firstMatch
        find(app, help)
        help.tap()
        XCTAssertTrue(app.navigationBars["Hulp en uitleg"].waitForExistence(timeout: 10))
        find(app, text(app, containing: "Eerlijk vooraf"))
        for _ in 0..<2 { swipe(app, from: 0.7, to: 0.45, speed: 400); sleep(2) }
        sleep(3)
    }

    /// Vaste kijkmomenten aanzetten; de melding komt in de opname na een paar tellen.
    func testMomenten() {
        let app = launch("/direct/inbox/")
        tab(app, "Zerophone")
        let toggle = app.switches["Herinner me"].firstMatch
        find(app, toggle)
        sleep(1)
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let allow = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["Sta toe", "Allow"])).firstMatch
        XCTAssertTrue(allow.waitForExistence(timeout: 10))
        sleep(1)
        allow.tap()
        sleep(4)
        XCUIDevice.shared.press(.home)
        let note = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Even je berichten bekijken?")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 25))
        sleep(2)
        note.tap()
        XCTAssertTrue(app.webViews.buttons["Chat Noor"].firstMatch.waitForExistence(timeout: 20))
        sleep(4)
    }

    /// Vijftien minuten open, daarna vanzelf dicht.
    func testKwartier() {
        let app = launch("/direct/inbox/", ["-zerophone.demoAsked", "YES"])
        let quarter = app.buttons["15 minuten open"]
        XCTAssertTrue(quarter.waitForExistence(timeout: 30))
        sleep(3)
        quarter.tap()
        let reels = app.webViews.links["Reels"].firstMatch
        XCTAssertTrue(reels.waitForExistence(timeout: 10))
        sleep(1)
        reels.tap()
        sleep(3)
        swipe(app, from: 0.68, to: 0.3)
        XCTAssertTrue(text(app, containing: "De tijd is om").waitForExistence(timeout: 30))
        sleep(6)
        XCTAssertFalse(app.webViews.links["Reels"].firstMatch.exists)
    }

    /// Pincode laten kiezen; daarna zelf niet meer in de instellingen kunnen.
    func testPincode() {
        let app = launch("/direct/inbox/")
        func enter(_ code: String) { for d in code { app.buttons[String(d)].firstMatch.tap(); usleep(150_000) } }
        tab(app, "Zerophone")
        sleep(1)
        app.buttons["Instellingen"].firstMatch.tap()
        XCTAssertTrue(app.switches["Reels blokkeren"].waitForExistence(timeout: 10))
        let set = app.buttons["Pincode instellen"].firstMatch
        find(app, set)
        set.tap()
        sleep(2)
        enter("2741")
        sleep(1)
        enter("2741")
        sleep(2)
        app.buttons["Klaar"].tap()
        sleep(2)
        app.buttons["Instellingen (met pincode)"].firstMatch.tap()
        sleep(2)
        enter("1234")
        XCTAssertTrue(text(app, containing: "Onjuiste pincode").waitForExistence(timeout: 5))
        sleep(2)
        enter("0000")
        sleep(4)
    }
}
