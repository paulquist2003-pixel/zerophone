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
    private static let repairKey = "zerophone.slot.repair"
    private static let activity = DeviceActivityName("slot.open")

    @Published private(set) var allowed = false
    @Published private(set) var tokens = LockBox.tokens
    @Published private(set) var problem: String?
    /// Het slot staat aan, maar iOS geeft geen toestemming meer: opnieuw toestaan en kiezen.
    @Published private(set) var needsRepair = UserDefaults.standard.bool(forKey: repairKey)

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

    /// Kiezen kan niet zolang het slot werkt: anders haal je Instagram er zo weer uit.
    var canChoose: Bool { !ZerophoneSettings.shared.isOn(.lockApp) || tokens.isEmpty || needsRepair }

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
        guard canChoose else { return }
        let chosen = selection.applicationTokens
        guard !chosen.isEmpty else {
            problem = "Kies de app Instagram zelf, niet een hele categorie."
            return
        }
        guard chosen.count <= Self.maxApps else {
            problem = "Kies hooguit \(Self.maxApps) apps."
            return
        }
        problem = nil
        tokens = chosen
        LockBox.tokens = chosen
        setRepair(false)
        sync(ZerophoneSettings.shared.state)
    }

    /// Bij de start meldt iOS soms even "geen toestemming" terwijl die er wel is. Daarom wachten.
    func checkAccess() async {
        guard !demo, ZerophoneSettings.shared.isOn(.lockApp) else { return }
        try? await Task.sleep(nanoseconds: 3_000_000_000)
        guard !Task.isCancelled, ZerophoneSettings.shared.isOn(.lockApp) else { return }
        if !allowed || tokens.isEmpty { setRepair(true) }
    }

    /// Brengt iOS in de stand die de instellingen voorschrijven. Vaker aanroepen kan geen kwaad.
    func sync(_ state: StoredState) {
        guard allowed, !demo else { return }   // zonder toestemming kan iOS om een toegangscode vragen
        if state.lockApp {
            LockBox.openUntil = nil
            LockBox.close()
            DeviceActivityCenter().stopMonitoring([Self.activity])
        } else if let until = state.openUntil[FilterSection.lockApp.rawValue] {
            if LockBox.openUntil != until {
                LockBox.openUntil = until
                watchEnd(Date(timeIntervalSince1970: until))
            }
            LockBox.open()
        } else {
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

    private func setRepair(_ on: Bool) {
        needsRepair = on
        UserDefaults.standard.set(on, forKey: Self.repairKey)
    }
}
