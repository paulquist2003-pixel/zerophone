import SwiftUI
import UIKit
import WebKit

/// Eén gefilterde browser per platform. Bevat alle beslislogica:
/// - volledige paginaladingen worden gecontroleerd in `decidePolicyFor`
/// - routewissels binnen de single-page app meldt filter.js via `handleRoute`
/// - een losse gedeelde video mag, doorswipen naar de volgende niet
@MainActor
final class WebViewStore: NSObject, ObservableObject {
    static let swipeBlockedText = String(localized: "Eén video bekijken mag, doorswipen niet")

    /// De enige webview van de app. Wordt gemaakt zodra het venster er staat en begint dan
    /// meteen te laden (zie ZerophoneApp). Nooit eerder aanroepen: een webview van vóór het
    /// venster laat de app crashen bij de eerste tik.
    static let instagram = WebViewStore(platform: .instagram)

    /// Zo lang blijft het eigen laadscherm hooguit staan na de eerste paginalading, als het
    /// klaar-signaal uit filter.js niet komt.
    static let readyFallbackSeconds: Double = 8

    /// Eigen JavaScript-wereld voor filter.js: zelfde DOM, maar de scripts van de site zien het
    /// filter niet en kunnen geen berichten aan de app sturen.
    static let filterWorld = WKContentWorld.world(name: "zerophone")

    /// Zo lang na een tik mag een pagina Safari, Mail of Telefoon openen. Ruim genoeg voor de
    /// tussenpagina van Instagram (l.instagram.com) bij een link in een bericht.
    static let tapWindow: TimeInterval = 15

    let platform: Platform
    let webView: WKWebView
    /// Opent een link buiten de app. Vervangbaar in tests.
    var openOutside: (URL) -> Void = { UIApplication.shared.open($0) }
    private var lastTapAt = Date.distantPast
    /// Recente momenten waarop het webproces stopte, om een kringetje van herladen te herkennen.
    private var terminations: [Date] = []

    static let inboxURL = URL(string: "https://www.instagram.com/direct/inbox/")!
    /// Alleen voor "Alleen berichten" zonder ingelogd te zijn: de voorpagina stuurt dan door naar de
    /// inbox. `next` is van de site zelf en brengt je na het inloggen naar de inbox.
    static let loginURL = URL(string: "https://www.instagram.com/accounts/login/?next=%2Fdirect%2Finbox%2F")!
    private static let signedInKey = "zerophone.signedIn"
    private var sentToLogin = false
    private var justSignedIn = false
    /// Lukte de laatste sprong naar feed of berichten zonder herladen? Staat in "Deel controle".
    private var lastVisitInPlace: Bool?
    /// Na zo lang weg te zijn geweest begin je weer in de inbox (als je dat zo hebt gekozen).
    static let awayLimit: TimeInterval = 30 * 60

    /// Startpagina; met "Alleen berichten" of "Begin bij: Berichten" is dat de inbox.
    var startURL: URL {
        let settings = ZerophoneSettings.shared
        if platform == .instagram, settings.current.messagesOnly || settings.startInMessages {
            return messagesURL
        }
        return platform.startURL
    }

    /// De inbox. Uitgelogd toont Instagram daar een lege pagina; dan de voorpagina, met "Log in".
    private var messagesURL: URL {
        let messagesOnly = ZerophoneSettings.shared.current.messagesOnly
        let known = UserDefaults.standard.object(forKey: Self.signedInKey) as? Bool
        // Nog niet eerder gekeken: met "Alleen berichten" is dit een bestaande gebruiker.
        return Self.messagesURL(signedIn: known ?? messagesOnly, messagesOnly: messagesOnly)
    }

    static func messagesURL(signedIn: Bool, messagesOnly: Bool) -> URL {
        if signedIn { return inboxURL }
        return messagesOnly ? loginURL : Platform.instagram.startURL
    }

    static func needsLogin(path: String, signedIn: Bool) -> Bool {
        !signedIn && PlatformRules.normalized(path).hasPrefix("/direct/")
    }

    /// Kijkt alleen of er een inlogcookie van Instagram is, nooit naar de inhoud ervan. Staat er
    /// uitgelogd toch een berichtenpagina, dan één keer per start door naar waar je kunt inloggen.
    private func checkSignIn() {
        guard platform == .instagram else { return }
        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
            let signedIn = cookies.contains {
                $0.name == "sessionid" && !$0.value.isEmpty && $0.domain.hasSuffix("instagram.com")
            }
            Task { @MainActor [weak self] in
                let before = UserDefaults.standard.object(forKey: Self.signedInKey) as? Bool
                UserDefaults.standard.set(signedIn, forKey: Self.signedInKey)
                if before == false, signedIn { self?.justSignedIn = true }
                if let url = self?.webView.url, self?.platform.isOtherHost(url.host) == false {
                    self?.applyLoginChoice(path: url.path)
                }
                guard let self, !self.sentToLogin, let url = self.webView.url,
                      self.currentRules?.isAllowedHost(url.host) == true,
                      Self.needsLogin(path: url.path, signedIn: signedIn) else { return }
                self.sentToLogin = true
                self.webView.load(URLRequest(url: self.messagesURL))
            }
        }
    }

    enum AfterLogin { case wait, openInbox, stay }

    /// Net ingelogd: op de feed beland, dan naar de inbox als dat de keuze is. Tijdens het inloggen
    /// nog wachten; is iemand zelf al ergens anders, dan niet ingrijpen.
    static func afterLogin(path: String) -> AfterLogin {
        let p = PlatformRules.normalized(path)
        if ["/accounts/", "/challenge/", "/oauth/"].contains(where: { p.hasPrefix($0) }) { return .wait }
        return p == "/" ? .openInbox : .stay
    }

    private func applyLoginChoice(path: String) {
        guard justSignedIn else { return }
        switch Self.afterLogin(path: path) {
        case .wait: return
        case .stay: justSignedIn = false
        case .openInbox:
            justSignedIn = false
            if startURL == Self.inboxURL { openMessages() }
        }
    }

    @Published var bannerText: String?
    /// Laadstatus voor de balk bovenin en het scherm bij de eerste lading.
    @Published private(set) var isLoading = false
    @Published private(set) var progress: Double = 0
    /// Pas waar zodra er een pagina in beeld staat; tot dan toont de app een laadscherm.
    @Published private(set) var hasCommittedPage = false
    /// Gezet als de eerste pagina niet laadt; de app toont dan een foutscherm met "Opnieuw".
    @Published private(set) var loadProblem: LoadProblem?
    /// Pas waar als de site echt iets toont (bericht 'ready' uit filter.js, of na een maximum).
    /// Tot dan staat het eigen laadscherm van Zerophone erover, in plaats van eerst een leeg
    /// scherm en daarna het opstartscherm van de site.
    @Published private(set) var isReady = false
    /// Schermafdruk van vlak voor de app naar de achtergrond ging. Stopt iOS intussen het
    /// webproces, dan staat deze in beeld tijdens het herladen in plaats van een leeg scherm.
    @Published private(set) var resumeSnapshot: UIImage?

    private var currentRules: PlatformRules?
    private var lastPath = "/"
    private var lastHandledPath: String?
    private var lastWasSingleView = false
    private var didLoad = false
    private var bannerTask: Task<Void, Never>?
    private var urlObservation: NSKeyValueObservation?
    private var progressObservation: NSKeyValueObservation?
    private var loadingObservation: NSKeyValueObservation?
    private var refreshControl: UIRefreshControl?
    private var refreshTask: Task<Void, Never>?
    private var readyFallbackTask: Task<Void, Never>?
    private var lastSnapshot: UIImage?
    private var reportedStart = false
    /// Zoeken zonder herladen lukte niet (geen zoekveld gevonden): tot de volgende start van de app
    /// weer via een volledige lading.
    private var searchInPlaceFailed = false
    /// De regels zijn veranderd terwijl je in een chat zat; verversen zodra je die verlaat.
    private var refreshAfterChat = false

    init(platform: Platform) {
        self.platform = platform

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()          // inlogcookies blijven bewaard
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = .all   // geen autoplay
        config.applicationNameForUserAgent = platform.applicationNameForUserAgent
        if platform.usesDesktopSite {
            config.defaultWebpagePreferences.preferredContentMode = .desktop
        }

        webView = WKWebView(frame: .zero, configuration: config)
        super.init()

        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = false
        if let ua = platform.customUserAgent {
            webView.customUserAgent = ua
        }

        // Geen witte flits bij laden of terugkomen uit de achtergrond.
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .systemBackground
        webView.underPageBackgroundColor = .systemBackground

        // Safari > Ontwikkel > [iPhone] > Zerophone. Alleen in Debug en in TestFlight-builds die
        // met de schakelaar "Web Inspector aan" zijn gemaakt (vlag ZEROPHONE_INSPECTABLE, zie
        // testflight.yml). Standaard uit: wie het toestel en een vertrouwde Mac heeft, kan anders
        // de inlogcookies en DM's uitlezen. Een build met de vlag nooit naar de App Store sturen.
        #if DEBUG || ZEROPHONE_INSPECTABLE
        webView.isInspectable = true
        #endif

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.configuration.userContentController.add(
            WeakScriptMessageHandler(self), contentWorld: Self.filterWorld, name: "sv")

        // Elke routewissel die de pagina zelf niet meldt (bijv. een link of terugswipen)
        // komt hier alsnog langs de routelogica.
        urlObservation = webView.observe(\.url, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self, let url = self.webView.url else { return }
                self.urlChanged(url)
            }
        }

        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                // De balk staat er pas na het laadscherm. Elke wijziging tekent het scherm opnieuw,
                // dus tijdens het laden alleen doorgeven wat zichtbaar verschil maakt.
                guard let self, self.isReady else { return }
                let value = self.webView.estimatedProgress
                if value >= 1 || abs(value - self.progress) >= 0.05 { self.progress = value }
            }
        }
        loadingObservation = webView.observe(\.isLoading, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self, self.isLoading != self.webView.isLoading else { return }
                self.isLoading = self.webView.isLoading
                if self.isLoading { self.progress = 0 }
            }
        }

        setUpPullToRefresh()
        installScripts(RulesStore.shared.rules)
    }

    /// De site toont echte inhoud: laadscherm weg.
    private func markReady() {
        readyFallbackTask?.cancel()
        readyFallbackTask = nil
        if !isReady { isReady = true }
        resumeSnapshot = nil
        if !reportedStart {
            reportedStart = true
            SpeedStore.shared.recordStartReady()
        }
    }

    /// Schermafdruk bewaren voor als iOS het webproces stopt terwijl de app weg is.
    func captureSnapshot() {
        guard isReady, webView.window != nil, webView.bounds.width > 0 else { return }
        // Halve breedte: een kwart van het geheugen. Hoe minder geheugen de app op de achtergrond
        // vasthoudt, hoe minder snel iOS hem stopt. Hij staat alleen even in beeld tijdens het herladen.
        let config = WKSnapshotConfiguration()
        config.snapshotWidth = NSNumber(value: Double(webView.bounds.width / 2))
        config.afterScreenUpdates = false
        webView.takeSnapshot(with: config) { [weak self] image, _ in
            Task { @MainActor [weak self] in
                if let image { self?.lastSnapshot = image }
            }
        }
    }

    /// Knop "Opnieuw" op het foutscherm en op een laadscherm dat lang blijft staan. Geen `reload()`:
    /// dat doet niets zolang er nog nooit een pagina binnen is.
    func retry() {
        loadProblem = nil
        webView.load(URLRequest(url: webView.url ?? startURL))
    }

    /// Terug in de app na bijvoorbeeld Instellingen: een foutscherm lost zichzelf dan op.
    func retryIfFailed() {
        if loadProblem != nil { retry() }
    }

    /// Uitloggen en alles van Instagram van dit toestel halen: cookies, cache en opgeslagen gegevens.
    func clearWebsiteData() async {
        await webView.configuration.websiteDataStore.removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        UserDefaults.standard.set(false, forKey: Self.signedInKey)
        lastSnapshot = nil
        resumeSnapshot = nil
        sentToLogin = false
        justSignedIn = false
        lastWasSingleView = false
        lastHandledPath = nil
        loadProblem = nil
        didLoad = true
        webView.load(URLRequest(url: startURL))
    }

    /// Een pagina laadt niet. Zolang er nog niets in beeld stond: foutscherm. Anders blijft de
    /// oude pagina staan en volstaat een korte melding.
    private func handleLoadFailure(_ error: Error) {
        endRefreshing()
        let ns = error as NSError
        // Geannuleerd (eigen blokkade of een nieuwe navigatie) is geen fout.
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        if ns.domain == "WebKitErrorDomain" && ns.code == 102 { return }

        let offline = [NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost,
                       NSURLErrorTimedOut, NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost,
                       NSURLErrorDNSLookupFailed, NSURLErrorDataNotAllowed,
                       NSURLErrorInternationalRoamingOff]
        let problem: LoadProblem
        if ns.domain == "WebKitErrorDomain" && (ns.code == 104 || ns.code == 105) {
            // Ongedocumenteerde codes; volgens Apple DTS het gevolg van Schermtijd-webbeperkingen.
            problem = .screenTime
        } else if ns.domain == NSURLErrorDomain && offline.contains(ns.code) {
            problem = .offline
        } else {
            problem = .other
        }
        show(problem)
    }

    private func show(_ problem: LoadProblem) {
        if hasCommittedPage {
            markReady()   // de oude pagina blijft staan; geen laadscherm eroverheen houden
            showBanner(problem.title)
        } else {
            loadProblem = problem
        }
    }

    /// Laadt de startpagina één keer, bij de eerste keer dat de tab in beeld komt.
    func loadIfNeeded() {
        guard !didLoad else { return }
        didLoad = true
        webView.load(URLRequest(url: startURL))
    }

    /// Injecteert filter.js met de regels van dit platform. Werkt vanaf de
    /// volgende paginalading.
    func installScripts(_ rules: FilterRules) {
        let controller = webView.configuration.userContentController
        controller.removeAllUserScripts()

        guard let baseRules = rules.rules(for: platform),
              let jsURL = Bundle.main.url(forResource: "filter", withExtension: "js"),
              let js = try? String(contentsOf: jsURL, encoding: .utf8) else {
            assertionFailure("Filterscript of regels niet gevonden voor \(platform)")
            return
        }

        // Instellingen van de gebruiker (schakelaars per onderdeel) gelden voor Instagram.
        var platformRules = platform == .instagram
            ? baseRules.applying(ZerophoneSettings.shared.current)
            : baseRules
        if searchInPlaceFailed { platformRules.searchInPlace = nil }
        guard let configData = try? JSONEncoder().encode(platformRules),
              let configJSON = String(data: configData, encoding: .utf8) else {
            assertionFailure("Regels niet te coderen voor \(platform)")
            return
        }

        currentRules = platformRules
        let hosts = platform.otherHosts.map { "\"\($0)\"" }.joined(separator: ",")
        let env = "window.__SV_ENV = {\"lockZoom\":\(platform.locksZoom),\"otherHosts\":[\(hosts)]};\n"
        let source = "window.__SV_CONFIG = \(configJSON);\n" + env + js
        controller.addUserScript(
            WKUserScript(source: source, injectionTime: .atDocumentStart,
                         forMainFrameOnly: true, in: Self.filterWorld)
        )
    }

    /// De gebruiker heeft een schakelaar omgezet: regels opnieuw injecteren en de pagina verversen,
    /// zodat het meteen geldt (een nu geblokkeerde pagina wordt dan alsnog tegengehouden).
    /// Komt de wijziging van de klok (een tijdelijke opening is voorbij) terwijl je in een chat zit,
    /// dan wacht het verversen tot je de chat verlaat: anders ben je kwijt wat je aan het typen was.
    func settingsChanged(byClock: Bool = false) {
        installScripts(RulesStore.shared.rules)
        lastHandledPath = nil
        refreshAfterChat = false
        guard didLoad, let url = webView.url else { return }
        if byClock, PlatformRules.normalized(url.path).hasPrefix("/direct/") {
            refreshAfterChat = true
            return
        }
        // Staat er nu een pagina open die net dicht is gezet, dan houdt het filter het herladen
        // zelf tegen en zou de pagina blijven staan: ga dan naar de startpagina.
        if let rules = currentRules, !platform.isOtherHost(url.host),
           rules.isBlocked(path: url.path) || rules.redirect(for: url.path) != nil {
            webView.load(URLRequest(url: startURL))
        } else {
            webView.reload()
        }
    }

    // MARK: - Routelogica

    private func urlChanged(_ url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              currentRules?.isAllowedHost(url.host) == true else { return }
        // Binnen een beperkte host (facebook.com) doorgeklikt naar iets anders dan inloggen.
        if currentRules?.isAllowedPath(host: url.host, path: url.path) == false {
            webView.load(URLRequest(url: startURL))
            showBanner(String(localized: "Deze pagina opent niet in Zerophone"))
            return
        }
        if platform.isOtherHost(url.host) { return }
        applyLoginChoice(path: url.path)
        handleRoute(url.path)
        // filter.js ziet pushState van de site niet zelf (eigen JavaScript-wereld).
        webView.evaluateJavaScript("window.__SV_route && window.__SV_route(); null", in: nil, in: Self.filterWorld)
    }

    // MARK: - Naar de berichten

    /// Na een tik op een herinnering.
    func openMessages() {
        didLoad = true
        if let path = webView.url?.path, PlatformRules.normalized(path).hasPrefix("/direct/") { return }
        lastWasSingleView = false
        visit(messagesURL)
    }

    /// Wie in de berichten begint, moet ook zonder knop van de site zelf naar de feed kunnen.
    func openFeed() {
        didLoad = true
        lastWasSingleView = false
        visit(platform.startURL)
    }

    /// Opent een pagina bij voorkeur via de eigen knop van de site: dan wisselt alleen de inhoud en
    /// hoeft niet heel Instagram opnieuw te laden. Staat die knop er niet of doet hij niets, dan
    /// gewoon een volledige lading. Of de knoppen er ingelogd zo staan, is niet gecontroleerd.
    private func visit(_ target: URL) {
        lastVisitInPlace = false
        guard isReady, loadProblem == nil, let from = webView.url, from.host == target.host else {
            webView.load(URLRequest(url: target))
            return
        }
        let path = PlatformRules.normalized(target.path)
        if PlatformRules.normalized(from.path) == path {
            scrollToTop()
            return
        }
        let js = """
        for (const a of document.querySelectorAll('a[href]')) {
          if (a.getAttribute('href').split('?')[0] === path) { a.click(); return true; }
        }
        return false;
        """
        Task { [weak self] in
            guard let self else { return }
            let clicked = try? await self.webView.callAsyncJavaScript(
                js, arguments: ["path": path], in: nil, contentWorld: Self.filterWorld)
            if (clicked as? Bool) == true {
                for _ in 0..<12 {
                    // Ergens anders beland (ook als de gebruiker zelf tikte): niet meer ingrijpen.
                    if let now = self.webView.url?.path, now != from.path {
                        self.lastVisitInPlace = PlatformRules.normalized(now) == path
                        return
                    }
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
            }
            guard self.webView.url?.path == from.path else { return }
            self.webView.load(URLRequest(url: target))
        }
    }

    /// iOS houdt de app vaak uren in het geheugen; zonder dit zou "Begin bij: Berichten" dan bijna
    /// nooit gelden. Niet tijdens inloggen, in een chat, of als er tekst in een invoerveld staat.
    func returned(afterSeconds seconds: TimeInterval) {
        guard seconds >= Self.awayLimit, didLoad, startURL == Self.inboxURL,
              let url = webView.url, Self.mayLeave(url) else { return }
        let js = """
        var fields = document.querySelectorAll('textarea,input:not([type=hidden]),[contenteditable="true"]');
        for (var i = 0; i < fields.length; i++) {
          if ((fields[i].value || fields[i].textContent || '').trim()) return true;
        }
        return false;
        """
        Task { [weak self] in
            guard let self else { return }
            let typing = try? await self.webView.callAsyncJavaScript(js, arguments: [:], in: nil, contentWorld: Self.filterWorld)
            if (typing as? Bool) == false, self.webView.url == url { self.openMessages() }
        }
    }

    static func mayLeave(_ url: URL) -> Bool {
        let host = url.host?.lowercased() ?? ""
        guard host == "instagram.com" || host.hasSuffix(".instagram.com") else { return false }
        let path = PlatformRules.normalized(url.path)
        return !["/direct/", "/accounts/", "/challenge/", "/create/", "/oauth/"].contains { path.hasPrefix($0) }
    }

    // MARK: - Link plakken, naar boven, controle

    /// Opent een geplakte Instagram-link (bijv. uit WhatsApp) in Zerophone, langs dezelfde regels
    /// als elke andere pagina. Geeft false terug als het geen Instagram-link is.
    func openPasted(_ text: String) -> Bool {
        guard let url = Self.instagramLink(in: text) else { return false }
        didLoad = true
        // Een geplakte link is een bewuste keuze, geen doorswipen vanaf de vorige video.
        lastWasSingleView = false
        lastHandledPath = nil
        webView.load(URLRequest(url: url))
        return true
    }

    /// De eerste link naar instagram.com in een stuk tekst.
    static func instagramLink(in text: String) -> URL? {
        for word in text.components(separatedBy: .whitespacesAndNewlines) {
            let lower = word.lowercased()
            let candidate = lower.hasPrefix("instagram.com/") || lower.hasPrefix("www.instagram.com/")
                ? "https://" + word : word
            guard var parts = URLComponents(string: candidate),
                  let scheme = parts.scheme?.lowercased(), scheme == "https" || scheme == "http",
                  let host = parts.host?.lowercased(),
                  host == "instagram.com" || host.hasSuffix(".instagram.com"),
                  parts.user == nil else { continue }
            parts.scheme = "https"
            if let url = parts.url { return url }
        }
        return nil
    }

    /// Nog eens op de tab tikken: naar boven, zoals in andere apps.
    func scrollToTop() {
        let scroll = webView.scrollView
        let top = -scroll.adjustedContentInset.top
        guard scroll.isScrollEnabled, scroll.contentOffset.y > top + 1 else { return }
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: top), animated: true)
    }

    private func recordHealth(_ area: HealthArea, _ result: HealthResult) {
        guard HealthStore.shared.record(area, result) else { return }
        showBanner(String(localized: "Het filter mist misschien iets. Kijk in de tab Zerophone."))
    }

    /// Loopt filter.js vast voordat het klaar is met opstarten, dan kan het dat zelf niet melden.
    /// Swift vraagt het daarom na elke lading na. Niet op facebook.com en de tussenpagina's: daar hoort
    /// het niet te draaien.
    private func checkFilterLoaded() {
        guard let host = webView.url?.host?.lowercased(),
              host == "instagram.com" || host.hasSuffix(".instagram.com"),
              !platform.isOtherHost(host) else { return }
        Task { [weak self] in
            guard let self,
                  let loaded = try? await self.webView.callAsyncJavaScript(
                    "return window.__SV_LOADED === true", arguments: [:], in: nil,
                    contentWorld: Self.filterWorld) as? Bool, !loaded,
                  self.webView.url?.host?.lowercased() == host else { return }   // intussen doorgestuurd
            self.recordHealth(.script, .fail)
        }
    }

    /// Wat het filter nu op de pagina herkent: alleen aantallen en vaste woorden.
    func diagnosis() async -> String {
        let js = "return window.__SV_diagnose ? JSON.stringify(window.__SV_diagnose()) : ''"
        let value = try? await webView.callAsyncJavaScript(js, arguments: [:], in: nil, contentWorld: Self.filterWorld)
        guard let text = value as? String, let data = text.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return String(localized: "geen pagina geladen")
        }
        let yesNo = { (value: Bool) in value ? String(localized: "ja") : String(localized: "nee") }
        let visit = lastVisitInPlace.map(yesNo) ?? String(localized: "nog niet geprobeerd")
        return String(localized: "sprong zonder herladen: \(visit)") + "\n" + dict.sorted { $0.key < $1.key }
            .map { key, value in
                if let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() {
                    return "\(key): \(yesNo(number.boolValue))"
                }
                return "\(key): \(value)"
            }
            .joined(separator: "\n")
    }

    /// Alleen na een tik van de gebruiker, en één keer per tik: een pagina mag niet uit zichzelf
    /// Safari of een andere app openen. Links in berichten lopen via een tussenpagina, vandaar de
    /// tijd na de tik. `navigationType == .linkActivated` is geen bewijs van een tik: WebKit geeft
    /// dat ook aan `a.click()` vanuit een script.
    private func openAfterTap(_ url: URL) {
        guard useTap() else { return }
        if platform.isOwnAppStorePage(url) {
            showBanner(String(localized: "De \(platform.displayName)-app openen staat uit"))
            return
        }
        openOutside(url)
    }

    /// Waar als er net getikt is; die tik is daarna verbruikt.
    private func useTap() -> Bool {
        guard tappedRecently else { return false }
        lastTapAt = .distantPast
        return true
    }

    private var tappedRecently: Bool { Date().timeIntervalSince(lastTapAt) < Self.tapWindow }

    /// Een echte tik in de pagina (bericht 'tap' uit filter.js, alleen bij `isTrusted`).
    func noteTap() { lastTapAt = Date() }

    func handleRoute(_ path: String) {
        guard let rules = currentRules else { return }

        // Dezelfde route komt van filter.js én van de URL-observer; één keer verwerken.
        let normalizedPath = PlatformRules.normalized(path)
        if normalizedPath == lastHandledPath { return }
        if refreshAfterChat, !normalizedPath.hasPrefix("/direct/") {
            settingsChanged()
            return
        }
        lastHandledPath = normalizedPath
        updatePullToRefresh(for: normalizedPath)

        if rules.opensInPlace(path: path) {   // filter.js houdt het raster onzichtbaar
            lastPath = path
            lastWasSingleView = false
            return
        }
        if let target = rules.redirect(for: path) {
            load(path: target)
            return
        }
        if rules.isBlocked(path: path) {
            block(message: platform.blockMessage(forPath: path), kind: .forPath(path))
            return
        }

        let isSingle = rules.isSingleView(path: path)
        if isSingle && lastWasSingleView && PlatformRules.normalized(path) != PlatformRules.normalized(lastPath) {
            block(message: Self.swipeBlockedText, kind: .swipe)
            return
        }

        lastPath = path
        lastWasSingleView = isSingle
    }

    // MARK: - Pull-to-refresh

    private func setUpPullToRefresh() {
        guard platform.supportsPullToRefresh else { return }
        let control = UIRefreshControl()
        control.addTarget(self, action: #selector(handlePullToRefresh), for: .valueChanged)
        refreshControl = control
        webView.scrollView.refreshControl = control
    }

    /// In chats (bijv. /direct/) staat verversen uit, anders botst het met scrollen.
    private func updatePullToRefresh(for normalizedPath: String) {
        guard let control = refreshControl else { return }
        let excluded = platform.pullToRefreshExcludedPrefixes.contains { normalizedPath.hasPrefix($0) }
        let desired: UIRefreshControl? = excluded ? nil : control
        if webView.scrollView.refreshControl !== desired {
            webView.scrollView.refreshControl = desired
        }
    }

    @objc private func handlePullToRefresh() {
        webView.reload()
        refreshTask?.cancel()
        // Vangnet: de spinner mag nooit blijven hangen.
        refreshTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled else { return }
            self?.endRefreshing()
        }
    }

    private func endRefreshing() {
        refreshTask?.cancel()
        refreshTask = nil
        if refreshControl?.isRefreshing == true {
            refreshControl?.endRefreshing()
        }
    }

    private func block(message: String, kind: StopKind) {
        StatsStore.shared.record(kind)
        if webView.canGoBack {
            webView.goBack()
        } else {
            webView.load(URLRequest(url: startURL))
        }
        showBanner(message)
    }

    /// Altijd op de site zelf, niet op de host van de huidige pagina: na inloggen via facebook.com
    /// zou een omleiding anders op facebook.com uitkomen en daar vastlopen.
    private func load(path: String) {
        var components = URLComponents(url: platform.startURL, resolvingAgainstBaseURL: false)
        components?.path = path
        if let url = components?.url {
            webView.load(URLRequest(url: url))
        }
    }

    func showBanner(_ text: String) {
        bannerText = text
        AccessibilityNotification.Announcement(text).post()   // VoiceOver ziet de melding anders niet
        bannerTask?.cancel()
        // Met VoiceOver of grote letters kost lezen meer tijd.
        let slowReading = UIAccessibility.isVoiceOverRunning
            || UIApplication.shared.preferredContentSizeCategory.isAccessibilityCategory
        bannerTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: slowReading ? 10_000_000_000 : 4_000_000_000)
            guard !Task.isCancelled else { return }
            self?.bannerText = nil
        }
    }

    func dismissBanner() {
        bannerTask?.cancel()
        bannerText = nil
    }
}

/// Waarom de eerste pagina niet laadt, met de tekst voor het foutscherm.
enum LoadProblem {
    case offline, screenTime, other
    /// De naam van de site die weigert: Instagram, of Facebook tijdens het inloggen.
    case refused(String)

    /// Te veel verzoeken (429) of een storing bij Instagram. Zulke antwoorden zijn vaak een lege
    /// pagina. Andere foutcodes, zoals 404, hebben een eigen pagina van de site.
    static func isRefusal(status: Int) -> Bool { status == 429 || (500...599).contains(status) }

    var title: String {
        switch self {
        case .offline: return String(localized: "Geen verbinding")
        case .screenTime: return String(localized: "Geblokkeerd door Schermtijd")
        case .refused(let site): return String(localized: "\(site) geeft geen antwoord")
        case .other: return String(localized: "Instagram laadt niet")
        }
    }

    var text: String {
        switch self {
        case .offline: return String(localized: "Controleer je internet en probeer het opnieuw.")
        case .screenTime: return String(localized: "Een limiet op Instagram in Schermtijd kan ook de website blokkeren, en die gebruikt Zerophone. Haal de limiet weg. Je kunt ook de Instagram-app verwijderen, dan is de limiet niet nodig.")
        case .refused(let site): return String(localized: "\(site) heeft een storing of laat je verbinding even niet toe. Wacht een paar minuten. Gebruik je een VPN, zet die dan uit.")
        case .other: return String(localized: "Probeer het over een tijdje opnieuw.")
        }
    }

    var icon: String {
        switch self {
        case .offline: return "wifi.slash"
        case .screenTime: return "hourglass"
        case .refused, .other: return "exclamationmark.triangle"
        }
    }
}

// MARK: - Berichten uit filter.js

extension WebViewStore: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame,
              let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }

        switch type {
        case "route":
            if let path = body["path"] as? String { handleRoute(path) }
        case "blockedClick":
            let path = body["path"] as? String ?? ""
            StatsStore.shared.record(.forPath(path))
            showBanner(platform.blockMessage(forPath: path))
        case "swipeBlocked":
            if (body["leave"] as? Bool) == true {
                block(message: Self.swipeBlockedText, kind: .swipe)
            } else {
                StatsStore.shared.record(.swipe)
                showBanner(Self.swipeBlockedText)
            }
        case "tap":
            noteTap()
        case "health":
            if let area = (body["area"] as? String).flatMap(HealthArea.init(rawValue:)),
               let ok = body["ok"] as? Bool {
                recordHealth(area, body["quiet"] as? Bool == true ? .quiet : ok ? .ok : .fail)
            }
        case "feedEnd":
            StatsStore.shared.record(.feedEnd)
        case "feedEndShown":   // de eindkaart komt in beeld
            if body["code"] as? String == "endText", let text = currentRules?.feedFilter?.endText {
                VoiceOver.say(text)
            }
        case "ready":
            markReady()
        case "searchFallback":
            guard !searchInPlaceFailed, let rules = currentRules,
                  let path = webView.url?.path, rules.opensInPlace(path: path),
                  let target = rules.redirect(for: path) else { return }
            searchInPlaceFailed = true
            installScripts(RulesStore.shared.rules)
            load(path: target)
        default:
            break
        }
    }
}

// MARK: - Navigatie (volledige paginaladingen)

extension WebViewStore: WKNavigationDelegate {
    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url else { return .cancel }
        let scheme = url.scheme?.lowercased() ?? ""

        if scheme == "about" { return .allow }
        // Zelfgemaakte pagina's (data:, blob:) alleen binnen een iframe. In het hoofdvenster zou een
        // kwaadaardig script er een nagemaakt inlogscherm mee kunnen tonen; de app heeft geen adresbalk.
        if scheme == "data" || scheme == "blob" {
            return navigationAction.targetFrame?.isMainFrame == false ? .allow : .cancel
        }

        // instagram://, snapchat://, itms-apps:// zouden je terugsturen naar de echte app.
        guard scheme == "https" || scheme == "http" else {
            if ["mailto", "tel", "sms"].contains(scheme) {
                openAfterTap(url)
            } else if useTap() {
                // Alleen bij een tik: anders voelt de knop kapot. Pogingen van de pagina zelf blijven
                // stil. De tik is hiermee op: de vervolgpoging van "Open Instagram" is de App Store.
                showBanner(String(localized: "De \(platform.displayName)-app openen staat uit"))
            }
            return .cancel
        }

        // Iframes (inlogschermen, media) laten we met rust.
        let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
        guard isMainFrame, let rules = currentRules else { return .allow }

        if !rules.isAllowedHost(url.host) {
            openAfterTap(url)   // externe links naar Safari
            return .cancel
        }

        // facebook.com mag alleen voor inloggen; de rest (video's, feed) hoort niet in Zerophone.
        if !rules.isAllowedPath(host: url.host, path: url.path) {
            openAfterTap(url)
            return .cancel
        }

        if platform.isOtherHost(url.host) { return .allow }

        if let target = rules.redirect(for: url.path) {
            DispatchQueue.main.async { [weak self] in self?.load(path: target) }
            return .cancel
        }

        if rules.isBlocked(path: url.path) {
            StatsStore.shared.record(.forPath(url.path))
            showBanner(platform.blockMessage(forPath: url.path))
            if webView.url == nil {
                // Eerste lading van een geblokkeerde pagina: ga naar de startpagina.
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.webView.load(URLRequest(url: self.startURL))
                }
            }
            return .cancel
        }

        return .allow
    }

    func handleRefusal(_ response: HTTPURLResponse) -> Bool {
        guard LoadProblem.isRefusal(status: response.statusCode) else { return false }
        endRefreshing()
        let host = response.url?.host?.lowercased() ?? ""
        show(.refused(host.hasSuffix("facebook.com") ? "Facebook" : platform.displayName))
        return true
    }

    /// Weigert Instagram de pagina, dan geen leeg wit scherm maar uitleg.
    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        if navigationResponse.isForMainFrame,
           let http = navigationResponse.response as? HTTPURLResponse,
           handleRefusal(http) {
            return .cancel
        }
        return navigationResponse.canShowMIMEType ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        hasCommittedPage = true
        loadProblem = nil
        SpeedStore.shared.recordFullLoad()
        if !isReady { SpeedStore.shared.recordFirstCommit() }
        if !isReady && readyFallbackTask == nil {
            readyFallbackTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(Self.readyFallbackSeconds * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self?.markReady()
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        endRefreshing()
        checkSignIn()
        checkFilterLoaded()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleLoadFailure(error)
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        handleLoadFailure(error)
    }

    /// iOS beëindigt het webproces in de achtergrond; zonder reload blijft het scherm wit.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        SpeedStore.shared.recordRestart()
        // Laadscherm terug (met de laatste schermafdruk als die er is) tot de site weer staat.
        readyFallbackTask?.cancel()
        readyFallbackTask = nil
        isReady = false
        hasCommittedPage = false   // lukt het herladen niet (offline), dan het foutscherm met Opnieuw
        resumeSnapshot = lastSnapshot
        // Drie keer binnen een minuut: de pagina zelf laat het webproces stoppen. Dan niet blijven
        // herladen (warm toestel, lege batterij), maar het foutscherm met "Opnieuw".
        terminations = terminations.filter { Date().timeIntervalSince($0) < 60 } + [Date()]
        if terminations.count >= 3 {
            terminations = []
            loadProblem = .other
            return
        }
        if webView.url != nil {
            webView.reload()
        } else if didLoad {
            webView.load(URLRequest(url: startURL))
        }
    }
}

// MARK: - Nieuwe vensters en camera/microfoon

extension WebViewStore: WKUIDelegate {
    /// Links met target="_blank" openen in dezelfde webview (en gaan dus ook door het filter).
    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url,
           ["https", "http"].contains(url.scheme?.lowercased()) {
            webView.load(URLRequest(url: url))
        }
        return nil
    }

    func webView(_ webView: WKWebView,
                 decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
                 initiatedBy frame: WKFrameInfo,
                 type: WKMediaCaptureType) async -> WKPermissionDecision {
        currentRules?.isAllowedHost(origin.host) == true ? .prompt : .deny
    }
}

/// WKUserContentController houdt zijn handlers sterk vast; deze proxy voorkomt
/// een retain cycle tussen webview en store.
final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?

    init(_ target: WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}
