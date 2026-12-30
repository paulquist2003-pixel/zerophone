import WebKit
import XCTest
@testable import Zerophone

@MainActor
final class FriendsTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func after(hours: Double) -> Date { t0.addingTimeInterval(hours * 3600) }

    private func make(on: Bool, delay: Int = 48) -> (FriendsStore, ZerophoneSettings) {
        var state = StoredState()
        state.delayHours = delay
        if on { state.setValue(.friendsOnly, true) }
        let settings = ZerophoneSettings(testState: state)
        return (FriendsStore(testState: FriendsState(), settings: settings), settings)
    }

    func testWederzijdseVolgersZijnDirectVriend() {
        let (f, _) = make(on: true)
        f.seen(["anna"], inFollowers: true)
        XCTAssertTrue(f.followers.isEmpty, "zonder ophalen wordt er niets gelezen")
        f.startReading()
        f.seen(["Anna", "fan", "geen naam!"], inFollowers: true)
        f.seen(["anna", "winkel"], inFollowers: false)
        XCTAssertEqual(f.names, ["anna"])
        XCTAssertEqual(f.candidates, ["winkel"])
    }

    func testAnderAccountPasNaDeBedenktijd() {
        let (f, _) = make(on: true)
        f.request("@Winkel", now: t0)
        XCTAssertEqual(f.names, [])
        XCTAssertEqual(f.nextDue(after: t0), after(hours: 48))
        f.request("winkel", now: after(hours: 40))
        XCTAssertEqual(f.pending.first?.date, after(hours: 48), "nog eens tikken verschuift niets")
        f.applyDue(now: after(hours: 47.9))
        XCTAssertEqual(f.names, [])
        f.applyDue(now: after(hours: 48))
        XCTAssertEqual(f.names, ["winkel"])
        XCTAssertTrue(f.pending.isEmpty)
    }

    func testEersteLijstEnGeenBedenktijdGaanDirect() {
        let (f, settings) = make(on: false)
        f.request("winkel", now: t0)
        XCTAssertEqual(f.names, ["winkel"])
        settings.set(.friendsOnly, true, now: t0)
        settings.set(.friendsOnly, false, now: t0)   // binnen de terugdraaitijd
        XCTAssertFalse(settings.isOn(.friendsOnly))
        f.request("krant", now: t0)
        XCTAssertEqual(f.names, ["winkel"], "aan en weer uit is geen omweg langs de bedenktijd")
        let (g, _) = make(on: true, delay: 0)
        g.request("krant", now: t0)
        XCTAssertEqual(g.names, ["krant"])
    }

    func testVerwijderdKomtNietVanzelfTerug() {
        let (f, _) = make(on: true)
        f.startReading()
        f.seen(["anna"], inFollowers: true)
        f.seen(["anna"], inFollowers: false)
        f.remove("anna", now: t0)
        XCTAssertEqual(f.names, [])
        f.seen(["anna"], inFollowers: true)
        XCTAssertEqual(f.names, [])
        f.request("anna", now: t0.addingTimeInterval(599))
        XCTAssertEqual(f.names, ["anna"], "tien minuten om je te bedenken")
        f.remove("anna", now: t0)
        f.request("anna", now: t0.addingTimeInterval(601))
        XCTAssertEqual(f.names, [])
        XCTAssertEqual(f.pending.count, 1)
    }

    func testUitzettenHeeftBedenktijdEnOudeInstellingenBlijvenWerken() throws {
        let (_, settings) = make(on: true)
        settings.set(.friendsOnly, false, now: t0)
        XCTAssertTrue(settings.isOn(.friendsOnly))
        XCTAssertEqual(settings.pendingDate(.friendsOnly), after(hours: 48))
        let old = try JSONDecoder().decode(StoredState.self, from: Data(#"{"blockReels":true}"#.utf8))
        XCTAssertFalse(old.friendsOnly)
        XCTAssertFalse(old.friendsEverOn)
    }

    func testMetPincodeNietVanafEenProfiel() {
        let (f, settings) = make(on: true, delay: 0)
        settings.setPin(hash: "x", salt: "y")
        XCTAssertTrue(f.requestFromPage("winkel", now: t0).contains("pincode"))
        XCTAssertEqual(f.names, [])
        settings.clearPin()
        _ = f.requestFromPage("winkel", now: t0)
        XCTAssertEqual(f.names, ["winkel"])
    }

    func testFeedfilterBlijftMetAlleenVrienden() {
        let base = RulesStore.shared.rules.rules(for: .instagram)!
        var s = SectionSettings()
        s.blockSuggested = false
        XCTAssertNil(base.applying(s).feedFilter)
        s.friendsOnly = true
        XCTAssertNotNil(base.applying(s).feedFilter)
        XCTAssertNotNil(base.applying(s).friendRule)
    }

    /// friends.js en filter.js samen in echt WebKit, op een nagebouwde feed, met de JSON uit Swift.
    func testFeedInWebKit() async throws {
        let (f, settings) = make(on: false)
        f.request("anna", now: t0)
        settings.set(.friendsOnly, true, now: t0)
        f.request("later", now: t0)
        let rules = RulesStore.shared.rules.rules(for: .instagram)!.applying(settings.current)
        let config = String(decoding: try JSONEncoder().encode(rules), as: UTF8.self)
        let sources = try ["friends", "filter"].map {
            try String(contentsOf: XCTUnwrap(Bundle.main.url(forResource: $0, withExtension: "js")), encoding: .utf8)
        }
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 700))
        web.configuration.userContentController.addUserScript(WKUserScript(
            source: "window.__SV_CONFIG = \(config);\nwindow.__SV_FRIENDS = \(f.pageJSON);\n" + sources.joined(separator: "\n"),
            injectionTime: .atDocumentStart, forMainFrameOnly: true, in: WebViewStore.filterWorld))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.isHidden = false
        window.rootViewController?.view.addSubview(web)
        defer { window.isHidden = true }
        web.loadHTMLString("""
        <!doctype html><meta name="viewport" content="width=device-width"><main>
        <article id="a"><a href="/anna/">anna</a><p>Post van een vriend</p></article>
        <article id="b"><a href="/winkel/">winkel</a><p>Post van een winkel</p></article></main>
        """, baseURL: URL(string: "https://www.instagram.com/")!)
        func value(_ js: String) async -> String? {
            try? await web.callAsyncJavaScript(js, arguments: [:], in: nil, contentWorld: .page) as? String
        }
        func wait(_ what: String, _ js: String, _ expected: String) async {
            let end = Date().addingTimeInterval(90)
            var last: String?
            while Date() < end {
                last = await value(js)
                if last == expected { return }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            XCTFail("Niet gebeurd: \(what), laatst: \(last ?? "niets")")
        }
        await wait("alleen de vriend in de feed",
                   "return ['a','b'].map(i => getComputedStyle(document.getElementById(i)).display).join()", "block,none")
        let page = await value("return typeof window.__SV_FRIENDS + typeof window.__SV_setFriends")
        XCTAssertEqual(page, "undefinedundefined", "de site kan de lijst niet lezen")

        _ = await value("history.pushState({}, '', '/later/'); document.body.innerHTML = '<main><h2>later</h2><a id=\"p\" href=\"/p/X/\">post</a></main>'; return ''")
        _ = try? await web.callAsyncJavaScript("window.__SV_route()", arguments: [:], in: nil, contentWorld: WebViewStore.filterWorld)
        await wait("profiel in de wacht is dicht, met kaart",
                   "return getComputedStyle(document.getElementById('p')).display + /staat klaar/.test((document.getElementById('sv-friend-card') || {}).textContent)", "nonetrue")
        _ = await value("history.pushState({}, '', '/winkel/'); return ''")
        _ = try? await web.callAsyncJavaScript("window.__SV_route()", arguments: [:], in: nil, contentWorld: WebViewStore.filterWorld)
        await wait("knop op een profiel buiten de lijst", "return document.querySelector('#sv-friend-card button').textContent", "Op vriendenlijst")
        let image = try await web.takeSnapshot(configuration: nil)
        let shot = XCTAttachment(image: image)
        shot.name = "21-kaart-op-profiel"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
