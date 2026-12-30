import XCTest

/// Zerophone op een Engelse iPhone: loopt langs de eigen schermen, maakt schermafdrukken en zoekt
/// naar Nederlandse woorden die zijn blijven staan.
final class EnglishUITests: XCTestCase {
    private static let largest = "UICTContentSizeCategoryAccessibilityXXXL"

    override func setUp() {
        continueAfterFailure = true
        executionTimeAllowance = 480
    }

    private func launch(_ language: String = "en", _ locale: String = "en_US", onboarded: Bool, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-zerophone.onboardingDone", onboarded ? "YES" : "NO",
                               "-AppleLanguages", "(\(language))", "-AppleLocale", locale] + extra
        app.launch()
        return app
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// Schermafdruk, en geen Nederlands in wat er nu op het scherm staat (ook niet voor VoiceOver).
    private func check(_ app: XCUIApplication, _ name: String) {
        shot(name)
        func labels(_ e: XCUIElementSnapshot) -> [String] {
            if e.elementType == .webView { return [] }   // de site zelf telt niet mee
            return [e.label, e.value as? String ?? ""] + e.children.flatMap(labels)
        }
        do {
            let dutch = "\\b(je|jij|het|een|niet|niets|van|voor|naar|staat|staan|uit|aan|en|nog|geen|wis|kies|uur|pagina|pincode|instellingen|berichten|vandaag|totaal|annuleer|klaar|sluit|volgende)\\b"
            for text in Set(labels(try app.snapshot())) where text.range(of: dutch, options: [.regularExpression, .caseInsensitive]) != nil {
                XCTFail("Nederlands op \(name): \(text)")
            }
        } catch {
            XCTFail("\(name): \(error)")
        }
    }

    private func scroll(_ app: XCUIApplication, to element: XCUIElement) {
        for _ in 0..<25 where !(element.exists && element.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(element.exists && element.isHittable, "niet te bereiken: \(element)")
    }

    private func open(_ app: XCUIApplication, _ row: String) {
        let button = app.buttons[row].firstMatch
        scroll(app, to: button)
        button.tap()
        sleep(1)
    }

    private func back(_ app: XCUIApplication) {
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)
    }

    func testEersteStart() {
        let app = launch(onboarded: false)
        XCTAssertTrue(app.buttons["Next"].waitForExistence(timeout: 30))
        check(app, "30-en-eerste-start")
        app.buttons["Next"].tap()
        sleep(1)
        check(app, "30b-en-goed-om-te-weten")
        app.buttons["Next"].tap()
        sleep(1)
        check(app, "30c-en-waar-beginnen")
        app.buttons["Go to Instagram"].tap()
        XCTAssertTrue(app.tabBars.buttons["Zerophone"].waitForExistence(timeout: 10))
        sleep(12)
        shot("30d-en-instagram")   // in welke taal de site zelf laadt
    }

    func testSchermen() {
        let app = launch(onboarded: true, extra: ["-zerophone.reminders.on", "YES", "-zerophone.testHealth", "YES"])
        let tab = app.tabBars.buttons["Zerophone"]
        XCTAssertTrue(tab.waitForExistence(timeout: 30))
        tab.tap()
        sleep(1)
        check(app, "31-en-zerophone")

        open(app, "Lock down the regular app")
        check(app, "31b-en-schermtijd")
        back(app)
        open(app, "Passcode for the settings")
        app.buttons["Set a passcode"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Choose a 4-digit passcode"].waitForExistence(timeout: 10))
        for digit in ["1", "2", "3", "4", "4", "3", "2", "1"] { app.buttons[digit].firstMatch.tap() }
        check(app, "31c-en-pincode")
        app.buttons["Cancel"].tap()
        sleep(1)
        back(app)

        open(app, "Settings")
        let reels = app.switches["Block Reels"].firstMatch
        XCTAssertTrue(reels.waitForExistence(timeout: 10))
        reels.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let cancel = app.buttons["Cancel unblocking Reels"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 10))
        check(app, "32-en-instellingen")
        cancel.tap()
        app.swipeUp()
        check(app, "32b-en-instellingen-lager")
        app.buttons["Done"].tap()
        sleep(1)

        scroll(app, to: app.buttons["Remove time 1"].firstMatch)
        check(app, "33-en-kijkmomenten")
        open(app, "Help")
        check(app, "33b-en-hulp")
        app.swipeUp()
        check(app, "33c-en-hulp-lager")
        back(app)
        open(app, "Privacy")
        check(app, "33d-en-privacy")
        back(app)
        open(app, "Troubleshooting")
        check(app, "33e-en-problemen")
        app.swipeUp()
        check(app, "33f-en-snelheid")
    }

    func testVraagNaDeBedenktijd() {
        let app = launch(onboarded: true, extra: ["-zerophone.testQuestion", "YES"])
        XCTAssertTrue(app.buttons["No, keep it blocked"].waitForExistence(timeout: 30))
        sleep(1)
        check(app, "34-en-vraag")
    }

    /// Engels is soms langer dan Nederlands: op de grootste letters mag niets wegvallen.
    func testGrootsteLetters() {
        let app = launch(onboarded: false, extra: ["-UIPreferredContentSizeCategoryName", Self.largest])
        XCTAssertTrue(app.buttons["Next"].waitForExistence(timeout: 30))
        shot("35-en-ax5-eerste-start")
        for _ in 0..<2 { app.buttons["Next"].tap(); sleep(1) }
        app.buttons["Go to Instagram"].tap()
        let tab = app.tabBars.buttons["Zerophone"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        tab.tap()
        sleep(1)
        shot("35b-en-ax5-zerophone")
        open(app, "Settings")
        shot("35c-en-ax5-instellingen")
    }

    /// Een iPhone in een taal die Zerophone niet heeft, krijgt Engels.
    func testDuitseIPhoneKrijgtEngels() {
        let app = launch("de", "de_DE", onboarded: false)
        XCTAssertTrue(app.buttons["Next"].waitForExistence(timeout: 30))
        check(app, "36-duitse-iphone")
    }
}
