#if DEBUG
import UIKit
import WebKit

/// Alleen op de branch demo/opnames en alleen in Debug: laadt een nagemaakte voorbeeldpagina
/// (Resources/demo.html, verzonnen accounts) op het adres van Instagram, zodat het echte filter en
/// de echte app op te nemen zijn zonder account. Er gaat niets naar Instagram. Niet mergen.
@MainActor
enum Demo {
    static var path: String? { UserDefaults.standard.string(forKey: "zerophone.demo") }

    static func load(into webView: WKWebView) -> Bool {
        guard let path, let file = Bundle.main.url(forResource: "demo", withExtension: "html"),
              let html = try? String(contentsOf: file, encoding: .utf8) else { return false }
        webView.loadHTMLString(html, baseURL: URL(string: "https://www.instagram.com" + path)!)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { showTouches() }
        return true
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
