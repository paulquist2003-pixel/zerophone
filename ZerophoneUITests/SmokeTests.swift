import XCTest

/// Start de app echt op en tikt erin. Build 10 crashte bij de eerste tik op Instagram; dit vangt
/// zoiets voordat een build naar TestFlight gaat. Maakt schermafdrukken (niet ingelogd).
final class SmokeTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    /// De simulator staat in het Engels; deze tests zoeken op de Nederlandse teksten.
    static let dutch = ["-AppleLanguages", "(nl)", "-AppleLocale", "nl_NL"]

    private func launch(onboarded: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-zerophone.onboardingDone", onboarded ? "YES" : "NO"] + Self.dutch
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
        app.buttons["Volgende"].tap()
        sleep(1)
        shot("1b-goed-om-te-weten")
        app.buttons["Volgende"].tap()
        sleep(1)
        XCTAssertTrue(app.staticTexts["Instagram kan vragen of jij dit bent"].exists)
        shot("1c-waar-beginnen")
        app.buttons["Naar Instagram"].tap()
        XCTAssertTrue(app.tabBars.buttons["Zerophone"].waitForExistence(timeout: 10))
    }

    /// Grote letters: niets mag wegvallen of over elkaar staan (te beoordelen op de afdrukken).
    func testGroteLetters() {
        let app = XCUIApplication()
        app.launchArguments = ["-zerophone.onboardingDone", "NO",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"] + Self.dutch
        app.launch()
        XCTAssertTrue(app.buttons["Volgende"].waitForExistence(timeout: 20))
        shot("11-groot-eerste-start")
        for _ in 0..<2 { app.buttons["Volgende"].tap(); sleep(1) }
        app.buttons["Naar Instagram"].tap()
        let tab = app.tabBars.buttons["Zerophone"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        tab.tap()
        sleep(1)
        shot("11b-groot-zerophone")
    }

    func testPrivacyEnPincode() {
        let app = launch(onboarded: true)
        app.tabBars.buttons["Zerophone"].tap()
        let step = app.buttons["Zet de echte app vast"].firstMatch
        XCTAssertTrue(step.waitForExistence(timeout: 10))
        step.tap()
        XCTAssertTrue(app.buttons["Dit heb ik gedaan"].waitForExistence(timeout: 10))
        shot("12-echte-app-vastzetten")
        app.navigationBars.buttons.firstMatch.tap()
        let pin = app.buttons["Pincode op de instellingen"].firstMatch
        XCTAssertTrue(pin.waitForExistence(timeout: 10))
        pin.tap()
        let setUp = app.buttons["Pincode instellen"].firstMatch
        XCTAssertTrue(setUp.waitForExistence(timeout: 10))
        setUp.tap()
        XCTAssertTrue(app.buttons["Wis laatste cijfer"].waitForExistence(timeout: 10))
        for digit in ["1", "2", "3", "4", "4", "3", "2", "1"] { app.buttons[digit].firstMatch.tap() }
        XCTAssertTrue(app.staticTexts["De codes komen niet overeen. Begin opnieuw."].waitForExistence(timeout: 5))
        shot("13-pincode-kiezen")
        app.buttons["Annuleer"].tap()
        app.navigationBars.buttons.firstMatch.tap()
        let privacy = app.buttons["Privacy"].firstMatch
        for _ in 0..<5 where !(privacy.exists && privacy.isHittable) { app.swipeUp() }
        privacy.tap()
        XCTAssertTrue(app.switches["Verberg in de appwisselaar"].waitForExistence(timeout: 10))
        shot("14-privacy")
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testInstagramTikkenEnVegen() {
        let app = launch(onboarded: true)
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 60))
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

    /// Tikt op het vergrootglas van de echte site (niet ingelogd) en leest daarna af hoe lang de
    /// start duurde en hoe vaak de hele pagina laadde. Geen oordeel over de site zelf: dat kan
    /// per dag verschillen. De schermafdrukken zijn het resultaat.
    func testZoekenEnSnelheid() {
        let app = launch(onboarded: true)
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 60))
        // De knop werkt voor wie bij Berichten begint; het vergrootglas staat op de feed.
        app.tabBars.buttons["Zerophone"].tap()
        let feed = app.buttons["Naar de feed"].firstMatch
        for _ in 0..<4 where !(feed.exists && feed.isHittable) { app.swipeUp() }
        feed.tap()
        sleep(12)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.675, dy: 0.88)).tap()
        sleep(1)
        shot("8-zoeken-na-1s")
        sleep(6)
        shot("9-zoeken-na-7s")
        sleep(18)
        shot("9a-zoeken-na-25s")
        let web = app.webViews.firstMatch
        NSLog("METING zoeken na 25 s: %d zoekvelden, %d invoervelden, %d links, %d teksten",
              web.searchFields.count, web.textFields.count, web.links.count, web.staticTexts.count)
        app.tabBars.buttons["Zerophone"].tap()
        let more = app.buttons["Problemen oplossen"].firstMatch
        for _ in 0..<5 where !(more.exists && more.isHittable) { app.swipeUp() }
        more.tap()
        let row = app.staticTexts["Hele pagina geladen vandaag"]
        for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp() }
        shot("9b-snelheid")
        XCTAssertEqual(app.state, .runningForeground)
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
        shot("6-zerophone-lager")
        settings.tap()
        XCTAssertTrue(app.switches["Reels blokkeren"].waitForExistence(timeout: 10))
        shot("7-instellingen")
        app.buttons["Klaar"].tap()
        let help = app.buttons["Hulp en uitleg"].firstMatch
        for _ in 0..<5 where !(help.exists && help.isHittable) { app.swipeUp() }
        shot("7b-zerophone-onderaan")
        help.tap()
        XCTAssertTrue(app.navigationBars["Hulp en uitleg"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// De melding van de zelfcontrole (alleen in Debug op te roepen met dit startargument).
    func testMeldingFilterStuk() {
        let app = XCUIApplication()
        app.launchArguments = ["-zerophone.onboardingDone", "YES", "-zerophone.testHealth", "YES"] + Self.dutch
        app.launch()
        let tab = app.tabBars.buttons["Zerophone"]
        XCTAssertTrue(tab.waitForExistence(timeout: 20))
        sleep(1)
        shot("15-uitroepteken-op-tab")
        tab.tap()
        let more = app.buttons["Bekijk en deel de controle"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        shot("15b-melding-filter-stuk")
        more.tap()
        XCTAssertTrue(app.staticTexts["Laatst gecontroleerd"].waitForExistence(timeout: 10))
        shot("15c-filtercontrole")
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// De vraag na de bedenktijd (alleen in Debug op te roepen met dit startargument).
    func testVraagNaDeBedenktijd() {
        let app = XCUIApplication()
        app.launchArguments = ["-zerophone.onboardingDone", "YES", "-zerophone.testQuestion", "YES"] + Self.dutch
        app.launch()
        let no = app.buttons["Nee, laat dicht"]
        XCTAssertTrue(no.waitForExistence(timeout: 30))
        sleep(1)
        shot("10-vraag-na-bedenktijd")
        no.tap()
        XCTAssertTrue(no.waitForNonExistence(timeout: 10))
        XCTAssertEqual(app.state, .runningForeground)
    }
}
