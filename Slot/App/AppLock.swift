import Combine
import DeviceActivity
import FamilyControls
import Foundation
import ManagedSettings

/// Het slot op de gewone Instagram-app. Of het slot aan staat, met bedenktijd en pincode, regelt
/// ZerophoneSettings (onderdeel `lockApp`); hier staat alleen de vertaling naar Schermtijd van iOS.
@MainActor
final class AppLock: ObservableObject {
    static let shared = AppLock()
    static let maxApps = 50   // grens van Apple voor losse apps
    private static let activity = DeviceActivityName("slot.open")

    @Published private(set) var allowed = false
    @Published private(set) var tokens = LockBox.tokens
    @Published private(set) var problem: String?
    /// Bij de start meldt iOS soms even "geen toestemming" terwijl die er wel is; pas daarna oordelen.
    @Published private var settled = false
    /// Geen toestemming of geen keuze: een slot dat aan staat, werkt dan niet. Komt de toestemming
    /// terug, dan gaat dit vanzelf weg en doet `sync` het slot weer dicht.
    var needsRepair: Bool {
        !demo && settled && ZerophoneSettings.shared.isOn(.lockApp) && (!allowed || tokens.isEmpty)
    }

    private var watcher: AnyCancellable?
    /// Voor schermafdrukken: in de simulator geeft iOS deze toestemming nooit.
    let demo: Bool

    private init() {
        #if DEBUG
        demo = UserDefaults.standard.bool(forKey: "zerophone.testSlot")
        #else
        demo = false
        #endif
        guard !demo else { allowed = true; return }
        watcher = AuthorizationCenter.shared.$authorizationStatus
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                self?.allowed = status != .notDetermined && status != .denied
                self?.sync(ZerophoneSettings.shared.state)
            }
    }

    var hasChoice: Bool { demo || !tokens.isEmpty }

    /// Staat het slot aan, dan komt een keuze erbij en gaat er nooit iets af: anders haal je
    /// Instagram er zo uit, zonder bedenktijd of pincode.
    nonisolated static func merged<T>(_ old: Set<T>, _ new: Set<T>, locked: Bool) -> Set<T> {
        locked ? old.union(new) : new
    }

    func requestAccess() async {
        problem = nil
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
        } catch FamilyControlsError.authorizationCanceled {
            problem = "Je hebt nog geen toestemming gegeven."
        } catch {
            problem = "iOS gaf geen toestemming. \(error.localizedDescription)"
        }
    }

    func choose(_ selection: FamilyActivitySelection) {
        guard !selection.applicationTokens.isEmpty else {
            // Niets gekozen is gewoon annuleren.
            if !selection.categoryTokens.isEmpty { problem = "Kies de app Instagram zelf, niet een hele categorie." }
            return
        }
        let chosen = Self.merged(tokens, selection.applicationTokens, locked: ZerophoneSettings.shared.isOn(.lockApp))
        guard chosen.count <= Self.maxApps else {
            problem = "Kies hooguit \(Self.maxApps) apps."
            return
        }
        problem = nil
        tokens = chosen
        LockBox.tokens = chosen
        sync(ZerophoneSettings.shared.state)
    }

    /// Aanroepen als de app actief wordt.
    func checkAccess() async {
        try? await Task.sleep(nanoseconds: 3_000_000_000)
        guard !Task.isCancelled else { return }
        settled = true
        sync(ZerophoneSettings.shared.state)   // ook als de instellingen pas later te lezen waren
    }

    enum Action: Equatable { case close, open, openUntil(Double), wait }

    /// Dichtdoen mag altijd; opendoen alleen als de instellingen zeker gelezen zijn.
    nonisolated static func action(for state: StoredState, certain: Bool) -> Action {
        if state.lockApp { return .close }
        guard certain else { return .wait }
        return state.openUntil[FilterSection.lockApp.rawValue].map { .openUntil($0) } ?? .open
    }

    /// Brengt iOS in de stand die de instellingen voorschrijven. Vaker aanroepen kan geen kwaad.
    func sync(_ state: StoredState) {
        guard allowed, !demo else { return }   // zonder toestemming kan iOS om een toegangscode vragen
        switch Self.action(for: state, certain: ZerophoneSettings.shared.isCertain) {
        case .wait:
            break
        case .close:
            LockBox.openUntil = nil
            LockBox.close()
            DeviceActivityCenter().stopMonitoring([Self.activity])
        case .openUntil(let until):
            if LockBox.openUntil != until {
                LockBox.openUntil = until
                watchEnd(Date(timeIntervalSince1970: until))
            }
            LockBox.open()
        case .open:
            LockBox.openUntil = nil
            LockBox.open()
            DeviceActivityCenter().stopMonitoring([Self.activity])
        }
    }

    private func watchEnd(_ until: Date) {
        let parts: Set<Calendar.Component> = [.hour, .minute, .second]
        let calendar = Calendar.current
        let schedule = DeviceActivitySchedule(
            intervalStart: calendar.dateComponents(parts, from: Self.scheduleStart(now: Date(), until: until)),
            intervalEnd: calendar.dateComponents(parts, from: until),
            repeats: false)
        do {
            try DeviceActivityCenter().startMonitoring(Self.activity, during: schedule)
        } catch {
            problem = "iOS kan het slot niet vanzelf dichtdoen. Het gaat dicht zodra je Zerophone opent."
        }
    }

    /// iOS weigert een periode korter dan 15 minuten en schuift een begin van "nu" soms een dag op.
    /// Daarom ligt het begin iets in het verleden, maar minder dan een dag voor het einde (iOS krijgt
    /// alleen kloktijden).
    nonisolated static func scheduleStart(now: Date, until: Date) -> Date {
        let start = min(now.addingTimeInterval(-60), until.addingTimeInterval(-16 * 60))
        return max(start, until.addingTimeInterval(-24 * 3600 + 60))
    }
}
