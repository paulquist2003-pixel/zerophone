#if DEBUG
import Combine
import UIKit
import UserNotifications
import WebKit

/// Alleen op de branch demo/opnames en alleen in Debug: laadt een nagemaakte voorbeeldpagina
/// (Resources/demo.html, verzonnen accounts) op het adres van Instagram, zodat het echte filter en
/// de echte app op te nemen zijn zonder account. Er gaat niets naar Instagram. Niet mergen.
@MainActor
enum Demo {
    static var path: String? { UserDefaults.standard.string(forKey: "zerophone.demo") }
    /// Een lading die de voorbeeldpagina zelf neerzet; die mag door.
    private static var expecting = false
    private static var watch: AnyCancellable?
    private static var watchClock: AnyCancellable?

    /// Vóór alles: begin elke scène met verse instellingen (niets van de vorige opname).
    static func prepare() {
        guard path != nil, let id = Bundle.main.bundleIdentifier else { return }
        UserDefaults.standard.removePersistentDomain(forName: id)
        UserDefaults.standard.set(true, forKey: "zerophone.signedIn")
        var fresh = StoredState()
        if UserDefaults.standard.bool(forKey: "zerophone.demoAsked") {
            // Alsof de bedenktijd van 48 uur net om is.
            fresh.pendingOpen[FilterSection.blockReels.rawValue] = Date().timeIntervalSince1970 - 60
        }
        fresh.save()
    }

    static func load(into webView: WKWebView) -> Bool {
        guard let path else { return false }
        show(path, in: webView)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { showTouches() }
        watchReminders()
        watchQuarter()
        return true
    }

    /// Elke volledige lading van Instagram wordt de voorbeeldpagina op datzelfde pad.
    static func takesOver(_ url: URL, in webView: WKWebView) -> Bool {
        guard path != nil else { return false }
        if expecting { expecting = false; return false }
        DispatchQueue.main.async { show(url.path.hasSuffix("/") ? url.path : url.path + "/", in: webView) }
        return true
    }

    private static func show(_ path: String, in webView: WKWebView) {
        guard let file = Bundle.main.url(forResource: "demo", withExtension: "html"),
              let html = try? String(contentsOf: file, encoding: .utf8) else { return }
        expecting = true
        webView.loadHTMLString(html, baseURL: URL(string: "https://www.instagram.com" + path)!)
    }

    /// Zet je de herinnering aan, dan komt dezelfde melding na een paar tellen in plaats van om 12:30.
    private static func watchReminders() {
        watch = ReminderStore.shared.$isOn.removeDuplicates().sink { on in
            guard on, let real = ReminderStore.requests(for: [1200]).first else { return }
            let soon = UNNotificationRequest(identifier: ReminderStore.idPrefix + "demo", content: real.content,
                                             trigger: UNTimeIntervalNotificationTrigger(timeInterval: 9, repeats: false))
            // Na het opslaan van de app zelf, die eerst alle geplande meldingen weghaalt.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { UNUserNotificationCenter.current().add(soon) }
        }
    }

    /// Een kwartier duurt in de opname 20 tellen: daarna draait de echte klokcontrole met een tijd
    /// van een kwartier later.
    private static func watchQuarter() {
        watchClock = ZerophoneSettings.shared.$state.map { !$0.openUntil.isEmpty }.removeDuplicates().sink { open in
            guard open else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
                ZerophoneSettings.shared.applyDue(now: Date().addingTimeInterval(ZerophoneSettings.quarterSeconds + 1))
            }
        }
    }

    private static func showTouches() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { window.addGestureRecognizer(TouchDot()) }
        }
    }
}

/// Tekent een stip waar de vinger is; houdt zelf geen aanrakingen tegen.
private final class TouchDot: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private let dot = UIView(frame: CGRect(x: 0, y: 0, width: 46, height: 46))

    init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
        dot.backgroundColor = UIColor.systemGray.withAlphaComponent(0.55)
        dot.layer.cornerRadius = 23
        dot.layer.borderWidth = 2
        dot.layer.borderColor = UIColor.white.withAlphaComponent(0.9).cgColor
        dot.isUserInteractionEnabled = false
        dot.alpha = 0
    }

    private func move(_ touches: Set<UITouch>) {
        guard let window = view as? UIWindow, let touch = touches.first else { return }
        window.addSubview(dot)
        dot.layer.zPosition = 10_000
        dot.center = touch.location(in: window)
        dot.layer.removeAllAnimations()
        dot.alpha = 1
    }

    private func fade() { UIView.animate(withDuration: 0.3, delay: 0.12) { self.dot.alpha = 0 } }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { move(touches) }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) { move(touches) }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { fade(); state = .failed }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { fade(); state = .failed }
    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
    func gestureRecognizer(_ a: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool { true }
}
#endif
