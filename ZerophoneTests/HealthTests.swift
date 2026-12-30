import WebKit
import XCTest
@testable import Zerophone

/// Wanneer vindt de app dat het filter stuk is? Alleen het oordeel over de reeks; of filter.js een
/// wijziging herkent, staat in tests/wijzigingen.test.js en in HealthWebTests.
@MainActor
final class HealthTests: XCTestCase {
    private let suite = "zerophone.tests.health"
    private var defaults: UserDefaults!

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
    }

    private var off: Set<FilterSection> = []

    private func store(version: String = "1") -> HealthStore {
        HealthStore(defaults: defaults, version: version, isOn: { [unowned self] in !self.off.contains($0) })
    }

    func testPasNaDrieKeerStuk() {
        let h = store()
        XCTAssertEqual(h.state(.feed), .unknown)
        XCTAssertFalse(h.record(.feed, .ok))
        XCTAssertEqual(h.state(.feed), .working)
        XCTAssertFalse(h.record(.feed, .fail))
        XCTAssertFalse(h.record(.feed, .fail))
        XCTAssertNil(h.warning)
        XCTAssertTrue(h.record(.feed, .fail), "de derde keer meldt")
        XCTAssertFalse(h.record(.feed, .fail), "daarna niet opnieuw")
        XCTAssertEqual(h.warning, .feed)
        XCTAssertEqual(store().state(.feed), .broken, "blijft bewaard")
        h.record(.feed, .ok)
        XCTAssertEqual(h.state(.feed), .working)
        XCTAssertNil(h.warning)
    }

    func testNietsGezienIsAlleenVerdachtAlsHetEerderWelWerkte() {
        let nieuw = store()
        for _ in 0..<20 { nieuw.record(.suggested, .quiet) }
        XCTAssertNil(nieuw.warning, "wie nooit voorgestelde posts zag, krijgt geen melding")

        defaults.removePersistentDomain(forName: suite)
        let h = store()
        for _ in 0..<HealthStore.baselineNeeded { h.record(.suggested, .ok) }
        for _ in 0..<(HealthStore.quietLimit - 1) { h.record(.suggested, .quiet) }
        XCTAssertNil(h.warning)
        XCTAssertTrue(h.record(.suggested, .quiet))
        XCTAssertEqual(h.state(.suggested), .suspect)
        h.record(.suggested, .ok)
        XCTAssertNil(h.warning)
    }

    func testNietsGezienWistEenMisserNiet() {
        let h = store()
        for result in [HealthResult.fail, .quiet, .fail, .quiet, .fail] { h.record(.suggested, result) }
        XCTAssertEqual(h.state(.suggested), .broken)
    }

    func testVerbergenTotHetWeerWerkteOfEenNieuweVersie() {
        let h = store()
        for _ in 0..<3 { h.record(.profile, .fail) }
        h.dismissWarnings()
        XCTAssertNil(h.warning)
        XCTAssertFalse(h.record(.profile, .fail))
        XCTAssertNil(store().warning)
        XCTAssertEqual(h.state(.profile), .broken, "Problemen oplossen blijft eerlijk")
        h.record(.profile, .ok)
        for _ in 0..<3 { h.record(.profile, .fail) }
        XCTAssertEqual(h.warning, .profile, "opnieuw stuk: opnieuw melden")
    }

    func testNieuweVersieBegintOpnieuwMaarOnthoudtDatHetWerkte() {
        let h = store()
        for _ in 0..<HealthStore.baselineNeeded { h.record(.suggested, .ok) }
        for _ in 0..<3 { h.record(.feed, .fail) }
        let next = store(version: "2")
        XCTAssertNil(next.warning)
        XCTAssertEqual(next.state(.feed), .unknown)
        for _ in 0..<HealthStore.quietLimit { next.record(.suggested, .quiet) }
        XCTAssertEqual(next.warning, .suggested)
    }

    func testOudeOordelenVervallen() {
        let h = store()
        let old = Date().addingTimeInterval(-HealthStore.maxAge - 60)
        for _ in 0..<3 { h.record(.search, .fail, now: old) }
        XCTAssertEqual(h.state(.search), .unknown)
        XCTAssertNil(h.warning)
    }

    /// Even openzetten wist niets en maakt "Verberg deze melding" niet ongedaan.
    func testUitgezetOnderdeelMeldtNiets() {
        let h = store()
        for _ in 0..<3 { h.record(.feed, .fail) }
        off = [.blockSuggested]
        XCTAssertNil(h.warning)
        off = []
        XCTAssertEqual(h.warning, .feed)
        h.dismissWarnings()
        off = [.blockSuggested]
        off = []
        XCTAssertNil(h.warning)
    }

    func testBelangrijksteEerst() {
        let h = store()
        for area in [HealthArea.profile, .language] { for _ in 0..<3 { h.record(area, .fail) } }
        XCTAssertEqual(h.warning, .language)
    }

    func testControleBevatAlleOnderdelen() {
        let h = store()
        h.record(.feed, .ok)
        h.record(.feed, .fail)
        h.record(.suggested, .quiet)
        let text = h.report(page: "pagina: feed")
        for area in HealthArea.allCases { XCTAssertTrue(text.contains(area.label), area.label) }
        // De simulator staat in het Engels; de controle volgt de taal van de app.
        XCTAssertTrue(text.contains("[\(String(localized: "ja")) \(String(localized: "nee"))]"), text)
        XCTAssertTrue(text.contains("[\(String(localized: "niets"))]"), text)
    }
}

/// De hele keten in een echte WKWebView: nagemaakte pagina, filter.js, bericht, HealthStore.
@MainActor
final class HealthWebTests: XCTestCase {
    private var store: WebViewStore!
    private var window: UIWindow!

    override func setUp() async throws {
        executionTimeAllowance = 300
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.rootViewController = UIViewController()
        window.isHidden = false
        store = WebViewStore(platform: .instagram)
        window.rootViewController?.view.addSubview(store.webView)
        store.webView.frame = window.bounds
        HealthStore.shared.startOver()
    }

    override func tearDown() async throws {
        HealthStore.shared.startOver()
        window.isHidden = true
        window = nil
        store = nil
    }

    private func load(_ path: String, _ body: String, host: String = "www.instagram.com") {
        store.webView.loadHTMLString("<!doctype html><html lang=\"nl\"><head><meta name=\"viewport\" content=\"width=device-width\"></head><body style=\"margin:0\">\(body)</body></html>",
                                     baseURL: URL(string: "https://" + host + path)!)
    }

    /// Een beeld in de pagina zelf, zodat er geen netwerk nodig is.
    private func image(_ style: String) -> String {
        "<img src=\"data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7\" style=\"display:block;\(style)\">"
    }

    private func posts(_ n: Int, button: String) -> String {
        (0..<n).map { "<article><a href=\"/naam\($0)/\">naam\($0)</a>\(button)\(image("width:100%;height:390px"))</article>" }.joined()
    }

    private func expect(_ area: HealthArea, _ result: HealthResult) async {
        let end = Date().addingTimeInterval(90)
        while HealthStore.shared.results(area).isEmpty && Date() < end {
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        XCTAssertEqual(HealthStore.shared.results(area).first, result, area.label)
    }

    func testGewoneFeedWerkt() async {
        load("/", "<main>" + posts(4, button: "") + posts(2, button: "<button>Volgen</button>") + "</main>")
        await expect(.feed, .ok)
        await expect(.suggested, .ok)
        await expect(.script, .ok)
    }

    /// Links in berichten lopen via l.instagram.com. Daar draait het filter niet, en dat is goed.
    func testTussenpaginaGeeftGeenAlarm() async {
        load("/", "<title>klaar</title><p>Je verlaat Instagram</p>", host: "l.instagram.com")
        let end = Date().addingTimeInterval(90)
        while store.webView.title != "klaar" && Date() < end { try? await Task.sleep(nanoseconds: 200_000_000) }
        XCTAssertEqual(store.webView.title, "klaar")
        try? await Task.sleep(nanoseconds: 3_000_000_000)
        XCTAssertEqual(HealthStore.shared.results(.script), [])
    }

    func testHernoemdeVolgenKnopValtOp() async {
        load("/", "<main>" + posts(2, button: "") + posts(8, button: "<button>Volg</button>") + "</main>")
        await expect(.suggested, .fail)
    }

    func testPostsZonderArticleVallenOp() async {
        load("/", "<main>" + posts(5, button: "").replacingOccurrences(of: "article>", with: "div>") + "</main>")
        await expect(.feed, .fail)
    }

    func testFotosOpAfgeschermdProfielVallenOp() async {
        let tile = "<a href=\"/post/a/\">\(image("width:100%;height:120px"))</a>"
        load("/vreemde/", "<main><button>Volgen</button><div style=\"display:grid;grid-template-columns:1fr 1fr 1fr\">"
             + String(repeating: tile, count: 9) + "</div></main>")
        await expect(.cover, .fail)
    }
}
