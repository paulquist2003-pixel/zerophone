import XCTest
@testable import Zerophone

/// Zitten beide talen echt in de app? tests/teksten.py controleert de catalogus zelf.
@MainActor
final class LanguageTests: XCTestCase {
    private func bundle(_ language: String) throws -> Bundle {
        let path = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj"), "geen \(language) in de app")
        return try XCTUnwrap(Bundle(path: path))
    }

    private func text(_ key: String, _ language: String) throws -> String {
        try bundle(language).localizedString(forKey: key, value: "ONTBREEKT", table: nil)
    }

    func testBeideTalenZittenInDeApp() throws {
        XCTAssertEqual(try text("Volgende", "nl"), "Volgende")
        XCTAssertEqual(try text("Volgende", "en"), "Next")
        XCTAssertEqual(try text("%@ geeft geen antwoord", "en"), "%@ isn't responding")
        for language in ["nl", "en"] {
            let camera = try bundle(language).localizedString(forKey: "NSCameraUsageDescription", value: "ONTBREEKT", table: "InfoPlist")
            XCTAssertTrue(camera.contains("Instagram"), "\(language): \(camera)")
        }
    }

    /// Een iPhone in een derde taal krijgt Engels, geen Nederlands.
    func testAndereTaalWordtEngels() {
        XCTAssertEqual(Bundle.main.developmentLocalization, "en")
        let known = Bundle.main.localizations.filter { $0 != "Base" }
        XCTAssertEqual(Set(known), ["nl", "en"])
        XCTAssertEqual(Bundle.preferredLocalizations(from: known, forPreferences: ["nl-BE"]).first, "nl")
    }

    func testEnkelvoudEnMeervoud() throws {
        let key = "Onjuiste pincode. Nog %lld pogingen."
        func filled(_ language: String, _ n: Int) throws -> String {
            String(format: try text(key, language), locale: Locale(identifier: language), n)
        }
        XCTAssertEqual(try filled("nl", 1), "Onjuiste pincode. Nog 1 poging.")
        XCTAssertEqual(try filled("nl", 2), "Onjuiste pincode. Nog 2 pogingen.")
        XCTAssertEqual(try filled("en", 1), "Wrong passcode. 1 attempt left.")
        XCTAssertEqual(try filled("en", 2), "Wrong passcode. 2 attempts left.")
    }

    /// De teksten op de webpagina staan in het Nederlands in rules.json en worden hier vertaald.
    func testTekstenOpDePagina() throws {
        let base = try XCTUnwrap(RulesStore.shared.rules.rules(for: .instagram))
        let applied = base.applying(SectionSettings())
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        XCTAssertEqual(applied.feedFilter?.endText, try text(XCTUnwrap(base.feedFilter?.endText), language))
        XCTAssertEqual(applied.followGate?.message, try text(XCTUnwrap(base.followGate?.message), language))
        XCTAssertNotEqual(applied.followGate?.message, "ONTBREEKT")
    }
}
