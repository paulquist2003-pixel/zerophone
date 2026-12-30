import WebKit
import XCTest
@testable import Zerophone

/// Draait filter.js in een echte WKWebView, op eigen HTML met instagram.com als adres.
/// Bewijst dat het filter in WebKit werkt, niet dat het de echte pagina's van Instagram herkent.
@MainActor
final class WebViewTests: XCTestCase {
    private var store: WebViewStore!
    private var window: UIWindow!
    private var opened: [URL] = []
    private var startedInMessages = false

    private static var warmedUp = false

    /// Op een verse simulator stond de derde WebView 28 tot 190 seconden stil, vermoedelijk omdat dan
    /// voor het eerst een nieuw webproces moet starten. Hier eerst met kale WebViews, zonder code van
    /// Zerophone: het log laat zien of die ook stilstaan, en de tests daarna meten het filter.
    private func warmUp() async {
        guard !Self.warmedUp else { return }
        Self.warmedUp = true
        executionTimeAllowance = 600
        for i in 1...4 {
            let start = Date()
            let plain = WKWebView(frame: window.bounds)
            window.rootViewController?.view.addSubview(plain)
            plain.loadHTMLString("<title>klaar</title>", baseURL: URL(string: "https://www.instagram.com/")!)
            while plain.title != "klaar" && Date().timeIntervalSince(start) < 240 {
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            NSLog("OPWARMEN kale WebView %d: %.1f s, %@", i, Date().timeIntervalSince(start), plain.title ?? "geen")
            plain.removeFromSuperview()
        }
    }

    override func setUp() async throws {
        opened = []
        // Zonder vorige pagina gaat een blokkade naar de startpagina; hier is dat de feed.
        startedInMessages = ZerophoneSettings.shared.startInMessages
        ZerophoneSettings.shared.setStartInMessages(false)
        // Zonder scene telt de WebView als onzichtbaar en mag iOS het webproces pauzeren.
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.rootViewController = UIViewController()
        window.isHidden = false
        await warmUp()
        store = WebViewStore(platform: .instagram)
        store.openOutside = { [weak self] in self?.opened.append($0) }
        window.rootViewController?.view.addSubview(store.webView)
        store.webView.frame = window.bounds
    }

    override func tearDown() async throws {
        ZerophoneSettings.shared.setStartInMessages(startedInMessages)
        window.isHidden = true
        window = nil
        store = nil
    }

    private func load(_ path: String, _ body: String) {
        store.webView.loadHTMLString("<!doctype html><html><head></head><body>\(body)</body></html>",
                                     baseURL: URL(string: "https://www.instagram.com" + path)!)
    }

    private func js(_ script: String, _ world: WKContentWorld = .page) async -> Any? {
        try? await store.webView.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: world)
    }

    private func wait(_ what: String, seconds: Double = 45, _ test: () async -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if await test() { return }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTFail("Niet gebeurd: \(what)")
    }

    private let feed = """
    <main><article id="a"><button>Volgend</button><p>vriend</p></article>
    <article id="b"><button>Volgen</button><p>onbekende</p></article></main>
    """

    func testFeedfilterEnKlaarSignaal() async {
        load("/", feed)
        await wait("voorgestelde post verborgen") {
            await self.js("return getComputedStyle(document.getElementById('b')).display") as? String == "none"
        }
        let friend = await js("return getComputedStyle(document.getElementById('a')).display") as? String
        XCTAssertEqual(friend, "block")
        await wait("klaar-signaal") { self.store.isReady }
    }

    func testSiteZietHetFilterNiet() async {
        load("/", feed)
        await wait("filter actief") { await self.js("return typeof window.__SV_state", WebViewStore.filterWorld) as? String == "function" }
        let page = await js("return [typeof window.__SV_CONFIG, typeof window.__SV_state, typeof (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.sv)].join()") as? String
        XCTAssertEqual(page, "undefined,undefined,undefined")
    }

    func testVolgpoortNaPushStateVanDeSite() async {
        load("/", feed)
        await wait("klaar") { self.store.isReady }
        _ = await js("history.pushState({}, '', '/vreemde/'); document.body.innerHTML = '<main><button>Volgen</button><a id=\"p\" href=\"/p/X/\">post</a></main>'; return 1")
        await wait("post afgeschermd met uitleg") {
            await self.js("return getComputedStyle(document.getElementById('p')).display + !!document.getElementById('sv-gate-card')") as? String == "nonetrue"
        }
        _ = await js("history.pushState({}, '', '/direct/inbox/'); return 1")
        await wait("poort open zonder dat de DOM verandert") {
            await self.js("return getComputedStyle(document.getElementById('p')).display + !!document.getElementById('sv-gate-card')") as? String == "inlinefalse"
        }
    }

    func testReelsViaPushStateGaatTerug() async {
        load("/", feed)
        await wait("klaar") { self.store.isReady }
        _ = await js("history.pushState({}, '', '/reels/'); return 1")
        await wait("melding en terug") {
            self.store.bannerText != nil && self.store.webView.url?.path == "/"
        }
    }

    /// Zoeken: de site wisselt zelf van pagina, zonder nieuwe lading, en het raster is onzichtbaar.
    func testVerkennenOpentZonderHerladen() async {
        load("/", feed)
        await wait("klaar") { self.store.isReady }
        _ = await js("window.zelfdePagina = 1; history.pushState({}, '', '/explore/'); document.body.innerHTML = '<main><input id=\"q\"><a id=\"p\" href=\"/p/X/\">post</a></main>'; return 1")
        await wait("raster onzichtbaar") {
            await self.js("return getComputedStyle(document.getElementById('p')).visibility") as? String == "hidden"
        }
        try? await Task.sleep(nanoseconds: 3_000_000_000)
        let same = await js("return window.zelfdePagina === 1 && location.pathname === '/explore/' && getComputedStyle(document.getElementById('q')).visibility === 'visible'") as? Bool
        XCTAssertEqual(same, true)
    }

    func testTweedeGeplakteReelIsGeenDoorswipen() async {
        store.handleRoute("/reel/AAA/")
        XCTAssertTrue(store.openPasted("https://www.instagram.com/reel/BBB/"))
        store.handleRoute("/reel/BBB/")
        XCTAssertNil(store.bannerText)
        store.handleRoute("/reel/CCC/")
        XCTAssertEqual(store.bannerText, WebViewStore.swipeBlockedText)
        store.webView.stopLoading()
    }

    /// Meting op de echte site (niet ingelogd), geen oordeel: wat gebeurt er na een tik op zoeken?
    /// "zelfde" is waar zolang de pagina niet opnieuw is geladen.
    func testMetingZoekenOpDeEchteSite() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ZEROPHONE_METING"] == "1", "alleen bij handmatig starten")
        store.loadIfNeeded()
        let end = Date().addingTimeInterval(45)
        while !store.isReady && Date() < end { try? await Task.sleep(nanoseconds: 200_000_000) }
        let home = await js("return [...document.querySelectorAll('a')].map(a => a.getAttribute('href')).join(' ')") as? String
        print("METING links op de startpagina: \(home ?? "geen")")
        let tik = await js("window.zelfde = 1; const a = document.querySelector('a[href^=\"/explore\"]'); if (!a) return 'geen link'; a.click(); return a.getAttribute('href')") as? String
        print("METING zoeken: tik op \(tik ?? "niets")")
        for second in stride(from: 0, through: 24, by: 3) {
            let state = await js("return [location.pathname, 'zelfde=' + (window.zelfde === 1), document.readyState, 'invoer=' + document.querySelectorAll('input').length, 'links=' + document.querySelectorAll('a').length, 'posts=' + document.querySelectorAll('a[href*=\"/p/\"],a[href*=\"/reel/\"]').length, 'tekst=' + (document.body ? document.body.innerText.length : -1)].join(' ')") as? String
            print("METING zoeken na \(second) s: \(state ?? "geen antwoord") laadt=\(store.webView.isLoading)")
            try? await Task.sleep(nanoseconds: 3_000_000_000)
        }
    }

    func testWeigeringVanDeSite() {
        for status in [429, 500, 503] { XCTAssertTrue(LoadProblem.isRefusal(status: status)) }
        for status in [200, 302, 401, 404] { XCTAssertFalse(LoadProblem.isRefusal(status: status)) }

        func answer(_ host: String, _ status: Int) -> HTTPURLResponse {
            HTTPURLResponse(url: URL(string: "https://\(host)/")!, statusCode: status, httpVersion: nil, headerFields: nil)!
        }
        XCTAssertFalse(store.handleRefusal(answer("www.instagram.com", 200)))
        XCTAssertNil(store.loadProblem)
        XCTAssertTrue(store.handleRefusal(answer("www.instagram.com", 429)))
        XCTAssertEqual(store.loadProblem?.title, String(localized: "\("Instagram") geeft geen antwoord"))
        XCTAssertTrue(store.handleRefusal(answer("m.facebook.com", 503)))
        XCTAssertEqual(store.loadProblem?.title, String(localized: "\("Facebook") geeft geen antwoord"))
    }

    /// Een link in een bericht loopt via l.instagram.com/?u=...; dat pad is "/", net als de feed.
    func testLinkInBerichtMetAlleenBerichten() async {
        ZerophoneSettings.shared.set(.messagesOnly, true)
        defer { ZerophoneSettings.shared.set(.messagesOnly, false) }   // binnen tien minuten: direct
        store.installScripts(RulesStore.shared.rules)
        load("/alice/", "<main><button>Volgend</button></main>")   // /direct/ zou uitgelogd naar inloggen gaan
        await wait("klaar") { self.store.isReady }
        store.noteTap()
        store.webView.loadHTMLString("<script>location.href = 'https://example.com/artikel'</script>",
                                     baseURL: URL(string: "https://l.instagram.com/?u=x")!)
        await wait("link geopend") { self.opened.count == 1 }
        XCTAssertEqual(opened.map(\.path), ["/artikel"])
        XCTAssertNotEqual(store.webView.url?.path, "/direct/inbox/")
    }

    func testNaHetInloggen() {
        XCTAssertEqual(WebViewStore.afterLogin(path: "/accounts/onetap/"), .wait)
        XCTAssertEqual(WebViewStore.afterLogin(path: "/challenge/1/"), .wait)
        XCTAssertEqual(WebViewStore.afterLogin(path: "/"), .openInbox)
        XCTAssertEqual(WebViewStore.afterLogin(path: "/alice/"), .stay)
        XCTAssertEqual(WebViewStore.afterLogin(path: "/direct/inbox/"), .stay)
    }

    /// Meting: is de lege inlogpagina van ons? Dezelfde pagina zonder Zerophone, met alleen onze
    /// user agent, en in Zerophone zelf. Alle drie leeg: dan ligt het aan de site of aan dit netwerk.
    func testMetingInlogpagina() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ZEROPHONE_METING"] == "1", "alleen bij handmatig starten")
        executionTimeAllowance = 300
        let url = URL(string: "https://www.instagram.com/accounts/login/")!
        let status = (try? await URLSession.shared.data(from: url))?.1 as? HTTPURLResponse
        print("METING inloggen: antwoord \(status?.statusCode ?? -1)")
        let kaal = WKWebViewConfiguration()
        kaal.websiteDataStore = .nonPersistent()
        let metAgent = WKWebViewConfiguration()
        metAgent.websiteDataStore = .nonPersistent()
        metAgent.applicationNameForUserAgent = Platform.instagram.applicationNameForUserAgent
        let views = [("kaal", WKWebView(frame: window.bounds, configuration: kaal)),
                     ("alleen user agent", WKWebView(frame: window.bounds, configuration: metAgent)),
                     ("Zerophone", store.webView)]
        for (name, view) in views {
            window.rootViewController?.view.addSubview(view)
            view.load(URLRequest(url: url))
            for second in [5, 10, 20] {
                try? await Task.sleep(nanoseconds: second == 20 ? 10_000_000_000 : 5_000_000_000)
                let state = try? await view.callAsyncJavaScript("return [location.pathname, document.readyState, 'invoer=' + document.querySelectorAll('input').length, 'html=' + document.documentElement.outerHTML.length, 'scripts=' + document.scripts.length, 'tekst=' + (document.body ? document.body.innerText.length : -1)].join(' ')", arguments: [:], in: nil, contentWorld: .page) as? String
                print("METING inloggen (\(name)) na \(second) s: \(state ?? "geen antwoord")")
            }
            view.stopLoading()
        }
    }

    func testPaginaOpentSafariNietUitZichzelf() async {
        load("/", feed)
        await wait("klaar") { self.store.isReady }
        _ = await js("location.href = 'https://example.com/'; return 1")
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        XCTAssertEqual(opened, [])
        XCTAssertEqual(store.webView.url?.host, "www.instagram.com")
    }

    /// WebKit noemt ook `a.click()` uit een script een aangetikte link.
    func testScriptKlikOpentSafariNiet() async {
        load("/", feed)
        await wait("klaar") { self.store.isReady }
        _ = await js("const a = document.createElement('a'); a.href = 'https://example.com/'; document.body.append(a); a.click(); return 1")
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        XCTAssertEqual(opened, [])
    }

    func testEenTikOpentEenKeerSafari() async {
        load("/", feed)
        await wait("klaar") { self.store.isReady }
        store.noteTap()
        _ = await js("location.href = 'https://example.com/een'; return 1")
        await wait("eerste link geopend") { self.opened.count == 1 }
        _ = await js("location.href = 'https://example.com/twee'; return 1")
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        XCTAssertEqual(opened.map(\.path), ["/een"])
    }

    /// "Open Instagram" probeert eerst de app en daarna de App Store: allebei niet vanuit Zerophone.
    func testOpenInstagramGaatNietNaarDeEchteApp() async {
        load("/", feed)
        await wait("klaar") { self.store.isReady }
        store.noteTap()
        _ = await js("location.href = 'instagram://app'; return 1")
        await wait("melding") { self.store.bannerText != nil }
        _ = await js("location.href = 'https://example.com/winkel'; return 1")
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        store.noteTap()
        _ = await js("location.href = 'https://apps.apple.com/app/instagram/id389801252'; return 1")
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        XCTAssertEqual(opened, [])
        XCTAssertFalse(Platform.instagram.isOwnAppStorePage(URL(string: "https://apps.apple.com/app/iets/id1")!))
    }

    /// Een nieuw venster met een zelfgemaakte pagina zou een nagemaakt inlogscherm kunnen zijn.
    func testNieuwVensterMetDataPaginaOpentNiet() async {
        load("/", feed)
        await wait("klaar") { self.store.isReady }
        store.noteTap()
        _ = await js("window.open('data:text/html,<h1>nep</h1>'); return 1")
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        XCTAssertEqual(store.webView.url?.host, "www.instagram.com")
        let still = await js("return !!document.getElementById('a')") as? Bool
        XCTAssertEqual(still, true)
    }

    /// Naar de feed via de knop van de site zelf: geen nieuwe lading.
    func testNaarDeFeedZonderHerladen() async {
        load("/alice/", "<main><button>Volgend</button><a id=\"home\" href=\"/\">home</a></main>")
        await wait("klaar") { self.store.isReady }
        _ = await js("window.zelfdePagina = 1; document.getElementById('home').addEventListener('click', e => { e.preventDefault(); history.pushState({}, '', '/'); }); return 1")
        store.openFeed()
        await wait("op de feed") { self.store.webView.url?.path == "/" }
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        let same = await js("return window.zelfdePagina === 1") as? Bool
        XCTAssertEqual(same, true)
    }

    func testDiagnose() async {
        load("/", feed)
        await wait("klaar") { self.store.isReady }
        let text = await store.diagnosis()
        XCTAssertTrue(text.contains("pagina: feed"), text)
        XCTAssertTrue(text.contains("posts: 2"), text)
        XCTAssertFalse(text.contains("vriend"), text)
    }
}
