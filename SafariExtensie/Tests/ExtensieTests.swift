import WebKit
import XCTest
@testable import ZerophoneSafari

/// De extensie zelf in WebKit op iOS, op eigen HTML met instagram.com als adres; en de weg van de
/// instellingen in de app naar de regels van de extensie.
@MainActor
final class ExtensieTests: XCTestCase {
    private var webView: WKWebView!
    private var window: UIWindow!

    // MARK: Instellingen

    private func config(_ change: (inout StoredState) -> Void, result: KeychainBox.ReadResult? = nil) throws -> [String: Any]? {
        var state = StoredState()
        change(&state)
        let data = try JSONEncoder().encode(state)
        let defaults = UserDefaults(suiteName: "extensietest")!
        defaults.removePersistentDomain(forName: "extensietest")
        let storage = StateStorage(read: { result ?? .found(data) }, write: { _ in XCTFail("schrijft"); return false }, defaults: defaults)
        guard let text = SafariRegels.configJSON(storage: storage) else { return nil }
        return try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
    }

    func testInstellingenNaarRegels() throws {
        let now = Date().timeIntervalSince1970
        func blocked(_ c: [String: Any]?) -> [String] { c?["blockedPathPrefixes"] as? [String] ?? [] }
        XCTAssertTrue(blocked(try config { _ in }).contains("/reels/"))
        // In de wacht of wachtend op antwoord: nog dicht.
        XCTAssertTrue(blocked(try config { $0.pendingOpen["blockReels"] = now - 60 }).contains("/reels/"))
        // Een kwartier open, en dat kwartier voorbij zonder dat de app open was.
        XCTAssertFalse(blocked(try config { $0.blockReels = false; $0.openUntil["blockReels"] = now + 600 }).contains("/reels/"))
        XCTAssertTrue(blocked(try config { $0.blockReels = false; $0.openUntil["blockReels"] = now - 1 }).contains("/reels/"))
        let inbox = try config { $0.messagesOnly = true }
        XCTAssertEqual((inbox?["redirects"] as? [String: String])?["/"], "/direct/inbox/")
        XCTAssertNil(try config({ _ in }, result: .locked))
        XCTAssertNil(try config({ _ in }, result: .failed))
    }

    // MARK: In WebKit

    private func js(_ script: String) async -> Any? {
        try? await webView.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .page)
    }

    private func wait(_ what: String, seconds: Double = 30, _ test: () async -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if await test() { return }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        let state = await js("return location.href + ' ' + document.documentElement.outerHTML.slice(0, 1500)")
        XCTFail("Niet gebeurd: \(what). Pagina: \(state ?? "geen")")
    }

    func testExtensieInWebKit() async throws {
        executionTimeAllowance = 600
        let url = try XCTUnwrap(Bundle.main.builtInPlugInsURL?.appendingPathComponent("ZerophoneExtensie.appex"))
        let ext = try await WKWebExtension(appExtensionBundle: try XCTUnwrap(Bundle(url: url)))
        print("PROEF manifestfouten: \(ext.errors)")
        XCTAssertTrue(ext.hasInjectedContent)
        let context = WKWebExtensionContext(for: ext)
        for permission in ext.requestedPermissions { context.setPermissionStatus(.grantedExplicitly, for: permission) }
        for pattern in ext.allRequestedMatchPatterns { context.setPermissionStatus(.grantedExplicitly, for: pattern) }
        // Een WebView zonder blijvende opslag telt als privévenster; daar werkt een extensie alleen met toestemming.
        context.hasAccessToPrivateData = true
        let controller = WKWebExtensionController(configuration: .nonPersistent())
        try controller.load(context)

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.isHidden = false
        let setup = WKWebViewConfiguration()
        setup.webExtensionController = controller
        setup.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: setup)
        window.rootViewController?.view.addSubview(webView)

        let html = """
        <!doctype html><html><body><main><article id="a"><button>Volgend</button><p>vriend</p></article>
        <article id="b"><button>Volgen</button><p>onbekende</p></article></main><a id="r" href="/reels/">Reels</a></body></html>
        """
        _ = webView.loadSimulatedRequest(URLRequest(url: URL(string: "https://www.instagram.com/")!), responseHTML: html)
        print("PROEF toegang: \(context.hasAccess(to: URL(string: "https://www.instagram.com/")!)), scripts: \(context.hasInjectedContent(for: URL(string: "https://www.instagram.com/")!))")
        await wait("voorgestelde post verborgen en pagina zichtbaar") {
            await self.js("return getComputedStyle(document.getElementById('b')).display + getComputedStyle(document.documentElement).visibility") as? String == "nonevisible"
        }
        let rest = await js("return getComputedStyle(document.getElementById('a')).display + ' ' + getComputedStyle(document.getElementById('r')).display + ' ' + typeof window.__SV_CONFIG + ' ' + typeof window.__ZP_RULES")
        XCTAssertEqual(rest as? String, "block none undefined undefined")

        _ = await js("window.zelfde = 1; history.pushState({}, '', '/reels/'); document.querySelector('main').innerHTML = 'REELS'; return 1")
        await wait("terug van /reels/ zonder nieuwe lading, met melding") {
            await self.js("return location.pathname + window.zelfde + (document.getElementById('zp-melding') || {}).textContent") as? String == "/1Reels staan uit"
        }
        print("PROEF fouten van de extensie: \(context.errors)")
    }
}
