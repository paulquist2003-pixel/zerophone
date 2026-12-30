import Foundation
import ManagedSettings

/// Wat de app en de extensies delen: welke app op slot staat, en tot wanneer hij tijdelijk open is.
/// Een ApplicationToken is een code van iOS; Zerophone kan er de naam van de app niet uit lezen.
enum LockBox {
    static let group = "group.nl.paulquist.zerophone"
    private static let tokensKey = "slot.tokens"
    private static let openUntilKey = "slot.openUntil"
    private static let openRequestKey = "slot.openRequest"

    private static var defaults: UserDefaults? { UserDefaults(suiteName: group) }
    private static var store: ManagedSettingsStore { ManagedSettingsStore(named: .init("slot")) }

    static var tokens: Set<ApplicationToken> {
        get {
            defaults?.data(forKey: tokensKey)
                .flatMap { try? JSONDecoder().decode(Set<ApplicationToken>.self, from: $0) } ?? []
        }
        set { defaults?.set(try? JSONEncoder().encode(newValue), forKey: tokensKey) }
    }

    /// Einde van een tijdelijke opening, in seconden sinds 1970. Leeg: niets om zelf te sluiten.
    static var openUntil: Double? {
        get { defaults?.object(forKey: openUntilKey) as? Double }
        set {
            if let newValue { defaults?.set(newValue, forKey: openUntilKey) } else { defaults?.removeObject(forKey: openUntilKey) }
        }
    }

    /// Alleen apps, nooit het webadres instagram.com: dat zou Zerophone zelf ook blokkeren.
    static func close() {
        let tokens = tokens
        // Leeg kan ook "nog niet te lezen" zijn, vlak na een herstart: dan laten staan wat er staat.
        if !tokens.isEmpty { store.shield.applications = tokens }
    }

    static func open() { store.shield.applications = nil }

    /// iOS meldt ook "einde" als de app het toezicht zelf stopt. Daarom telt alleen de afgesproken tijd.
    static func shouldRelock(openUntil: Double?, now: Date = Date()) -> Bool {
        guard let openUntil else { return false }
        return now.timeIntervalSince1970 >= openUntil - 5
    }

    // MARK: Van het blokkeerscherm naar Instagram in Zerophone

    static func requestOpen(now: Date = Date()) { defaults?.set(now.timeIntervalSince1970, forKey: openRequestKey) }

    /// Waar als er net op "Open Zerophone" is getikt; geldt één keer en een minuut lang.
    static func takeOpenRequest(now: Date = Date()) -> Bool {
        guard let at = defaults?.object(forKey: openRequestKey) as? Double else { return false }
        defaults?.removeObject(forKey: openRequestKey)
        return abs(now.timeIntervalSince1970 - at) < 60
    }
}
