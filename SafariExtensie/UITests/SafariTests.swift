import XCTest

/// Zet de extensie aan in de echte Safari op de simulator en opent instagram.com, niet ingelogd.
final class SafariTests: XCTestCase {
    private let app = XCUIApplication()
    private let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
    private let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")

    override func setUp() { continueAfterFailure = true }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func log(_ what: String, _ target: XCUIApplication) {
        let a = XCTAttachment(string: target.debugDescription)
        a.name = "boom-" + what
        a.lifetime = .keepAlways
        add(a)
    }

    private func tap(_ target: XCUIApplication, _ labels: [String], _ seconds: Double = 5) -> Bool {
        let matches = target.descendants(matching: .any).matching(NSPredicate(format: "label IN %@", labels))
        guard matches.firstMatch.waitForExistence(timeout: seconds),
              let match = matches.allElementsBoundByIndex.first(where: { $0.isHittable }) else { return false }
        match.tap()
        return true
    }

    private func open(_ address: String) {
        safari.activate()
        XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 30))
        safari.open(URL(string: address)!)
        sleep(12)
        for _ in 0..<2 { _ = tap(safari, ["Continue", "Not Now", "Close"], 2) }
    }

    /// Instellingen > Apps > Safari > Extensies > Zerophone.
    private func openByHand() {
        shot("3a-knop-niet-direct")
        settings.terminate()
        settings.launch()
        for step in ["Apps", "Safari", "Extensions", "Zerophone"] {
            let row = settings.descendants(matching: .any).matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", step, step + ",")).firstMatch
            for _ in 0..<8 where !(row.exists && row.isHittable) { settings.swipeUp() }
            print("PROEF met de hand: \(step) \(row.exists)")
            guard row.exists else { return }
            row.tap()
            sleep(3)
        }
    }

    private var addressText: String {
        let field = safari.descendants(matching: .any).matching(NSPredicate(format: "identifier CONTAINS 'Address' OR label == 'Address'")).firstMatch
        return field.exists ? "\(field.value ?? "") \(field.label)" : "geen adresbalk"
    }

    func testInEchteSafari() {
        executionTimeAllowance = 900
        app.launch()
        XCTAssertTrue(app.buttons["Zet aan in Safari"].waitForExistence(timeout: 30))
        shot("1-proefapp-uit")
        open("https://www.instagram.com/reels/")
        shot("2-safari-zonder-extensie")
        print("PROEF zonder extensie: \(addressText)")

        // Koud gestart kwam Instellingen op het beginscherm uit (gezien op iOS 27.2): eerst opwarmen.
        settings.activate()
        sleep(10)
        for poging in 1...2 {
            app.activate()
            app.buttons["Zet aan in Safari"].tap()
            if settings.switches.firstMatch.waitForExistence(timeout: 15) {
                print("PROEF knop opent de extensie, poging \(poging)")
                break
            }
        }
        if !settings.switches.firstMatch.exists { openByHand() }
        shot("3-instellingen")
        log("instellingen", settings)
        let toggle = settings.switches.firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 20), "geen schakelaar in Instellingen")
        if toggle.exists, (toggle.value as? String) != "1" {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
            sleep(2)
        }
        print("PROEF schakelaar: \(toggle.value ?? "?")")
        shot("4-aangezet")
        log("aangezet", settings)
        // Toestemming per website; hoe de regel heet, verschilt per iOS-versie.
        for name in ["All Websites", "www.instagram.com", "instagram.com", "Other Websites"] {
            let row = settings.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            guard row.exists, row.isHittable else { continue }
            row.tap()
            sleep(2)
            _ = tap(settings, ["Allow"], 3)
            sleep(1)
            print("PROEF toestemming gezet via: \(name)")
            if settings.navigationBars.buttons.firstMatch.exists, !toggle.isHittable { settings.navigationBars.buttons.firstMatch.tap() }
            break
        }
        shot("5-toestemming")

        app.activate()
        sleep(3)
        shot("6-proefapp-aan")
        log("proefapp", app)

        open("https://www.instagram.com/reels/")
        shot("7-safari-reels-met-extensie")
        log("safari", safari)
        print("PROEF met extensie: \(addressText)")
        let blocked = safari.staticTexts["Reels staan uit"].exists
        print("PROEF melding zichtbaar: \(blocked)")

        // Strenger zetten in de app moet in Safari aankomen.
        app.activate()
        app.buttons["Instellingen"].tap()
        let only = app.switches["Alleen berichten"]
        XCTAssertTrue(only.waitForExistence(timeout: 10))
        only.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        sleep(1)
        shot("8-alleen-berichten")
        open("https://www.instagram.com/")
        sleep(8)
        shot("9-safari-alleen-berichten")
        print("PROEF alleen berichten: \(addressText)")
        log("safari-berichten", safari)
    }
}
