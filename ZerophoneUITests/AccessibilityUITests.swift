import XCTest

/// Grote letters en VoiceOver op de eigen schermen van Zerophone. De controle van Xcode zelf
/// (performAccessibilityAudit) draait per scherm; schermafdrukken op de grootste maat om te bekijken.
/// Dit vervangt geen test met VoiceOver op een iPhone: of de volgorde en de uitspraak prettig zijn,
/// hoor je alleen daar.
final class AccessibilityUITests: XCTestCase {
    /// De grootste maat van iOS (AX5, ruim 300%) en de maat waarop Apple 200% haalt (AX3).
    private static let largest = "UICTContentSizeCategoryAccessibilityXXXL"
    private static let double = "UICTContentSizeCategoryAccessibilityXL"

    override func setUp() {
        continueAfterFailure = true
        executionTimeAllowance = 480   // de controles en het scrollen duren lang op de Intel-Mac
    }

    private func launch(size: String? = nil, onboarded: Bool = true, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-zerophone.onboardingDone", onboarded ? "YES" : "NO",
                               "-AppleLanguages", "(nl)", "-AppleLocale", "nl_NL"] + extra
        if let size { app.launchArguments += ["-UIPreferredContentSizeCategoryName", size] }
        app.launch()
        return app
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// Een element zonder naam of met verkeerde eigenschappen is een fout. Afgekapte tekst en kleine
    /// raakvlakken komen alleen in het log: die meldt Xcode ook bij tekst die je kunt scrollen en bij de
    /// paginabolletjes. Contrast en tekstgrootte staan uit: in run 52649388783 bijna alleen meldingen
    /// over de standaardkleuren en -balken van iOS.
    private func audit(_ app: XCUIApplication, _ screen: String) {
        do {
            try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait, .hitRegion, .textClipped]) { issue in
                let strict = !issue.auditType.isDisjoint(with: [.sufficientElementDescription, .trait])
                NSLog("METING toegankelijk %@: %@ | %@", screen, issue.compactDescription,
                      issue.element?.label ?? "onbekend element")
                return !strict
            }
        } catch {
            XCTFail("Toegankelijkheid \(screen): \(error)")
        }
    }

    private func scroll(_ app: XCUIApplication, to element: XCUIElement) {
        for _ in 0..<25 where !(element.exists && element.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(element.exists && element.isHittable, "niet te bereiken: \(element)")
    }

    private func openZerophone(_ app: XCUIApplication) {
        let tab = app.tabBars.buttons["Zerophone"]
        XCTAssertTrue(tab.waitForExistence(timeout: 30))
        tab.tap()
        sleep(1)
    }

    func testEersteStartGrootsteLetters() {
        let app = launch(size: Self.largest, onboarded: false)
        XCTAssertTrue(app.buttons["Volgende"].waitForExistence(timeout: 30))
        shot("20-ax5-eerste-start")
        audit(app, "eerste start 1")
        app.buttons["Volgende"].tap()
        sleep(1)
        shot("20b-ax5-goed-om-te-weten")
        app.buttons["Volgende"].tap()
        sleep(1)
        shot("20c-ax5-waar-beginnen")
        let feed = app.buttons["Feed"].firstMatch
        scroll(app, to: feed)
        shot("20d-ax5-keuze")
        audit(app, "eerste start 3")
        app.buttons["Naar Instagram"].tap()
        XCTAssertTrue(app.tabBars.buttons["Zerophone"].waitForExistence(timeout: 10))
    }

    func testTabGrootsteLetters() {
        let app = launch(size: Self.largest, extra: ["-zerophone.reminders.on", "YES"])
        openZerophone(app)
        shot("21-ax5-zerophone")
        audit(app, "tab Zerophone")
        scroll(app, to: app.buttons["Verwijder moment 1"].firstMatch)
        shot("21b-ax5-kijkmomenten")
        let help = app.buttons["Hulp en uitleg"].firstMatch
        scroll(app, to: help)
        help.tap()
        XCTAssertTrue(app.navigationBars["Hulp en uitleg"].waitForExistence(timeout: 10))
        shot("21c-ax5-hulp")
        audit(app, "hulp")
        app.navigationBars.buttons.firstMatch.tap()
        let privacy = app.buttons["Privacy"].firstMatch
        scroll(app, to: privacy)
        privacy.tap()
        scroll(app, to: app.buttons["Uitloggen en gegevens wissen"].firstMatch)
        shot("21d-ax5-privacy")
        audit(app, "privacy")
    }

    /// Openzetten springt terug tot de bedenktijd om is. Erbij hoort een knop met een eigen naam.
    func testInstellingenGrootsteLetters() {
        let app = launch(size: Self.largest)
        openZerophone(app)
        let settings = app.buttons["Instellingen"].firstMatch
        scroll(app, to: settings)
        settings.tap()
        let reels = app.switches["Reels blokkeren"].firstMatch
        XCTAssertTrue(reels.waitForExistence(timeout: 10))
        shot("22-ax5-instellingen")
        reels.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let cancel = app.buttons["Annuleer openzetten van Reels"].firstMatch
        scroll(app, to: cancel)
        shot("22b-ax5-in-de-wacht")
        audit(app, "instellingen")
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 10))
    }

    func testPincodeDubbeleLetters() {
        let app = launch(size: Self.double)
        openZerophone(app)
        let pin = app.buttons["Pincode op de instellingen"].firstMatch
        scroll(app, to: pin)
        pin.tap()
        let setUp = app.buttons["Pincode instellen"].firstMatch
        XCTAssertTrue(setUp.waitForExistence(timeout: 10))
        setUp.tap()
        XCTAssertTrue(app.staticTexts["Kies een pincode van 4 cijfers"].waitForExistence(timeout: 10))
        shot("23-ax3-pincode")
        audit(app, "pincode")
        for digit in ["1", "2", "3", "4"] {
            let key = app.buttons[digit].firstMatch
            scroll(app, to: key)
            key.tap()
        }
        XCTAssertTrue(app.staticTexts["Voer dezelfde pincode nog een keer in"].waitForExistence(timeout: 5))
        shot("23b-ax3-pincode-herhalen")
        app.buttons["Annuleer"].tap()
    }

    func testVraagGrootsteLetters() {
        let app = launch(size: Self.largest, extra: ["-zerophone.testQuestion", "YES"])
        let no = app.buttons["Nee, laat dicht"]
        XCTAssertTrue(no.waitForExistence(timeout: 30))
        sleep(1)
        shot("24-ax5-vraag")
        audit(app, "vraag na de bedenktijd")
        scroll(app, to: app.buttons["Open tot ik het zelf dichtzet"].firstMatch)
        shot("24b-ax5-vraag-onderaan")
    }

    /// Gewone lettergrootte: hier tellen contrast en raakvlakken het meest.
    func testGewoneLetters() {
        let app = launch()
        openZerophone(app)
        audit(app, "tab gewoon")
        let settings = app.buttons["Instellingen"].firstMatch
        scroll(app, to: settings)
        settings.tap()
        XCTAssertTrue(app.switches["Reels blokkeren"].firstMatch.waitForExistence(timeout: 10))
        audit(app, "instellingen gewoon")
    }
}
