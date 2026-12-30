import SwiftUI
import UserNotifications

/// Vaste kijkmomenten: een lokale herinnering op tijden die je zelf kiest. Zerophone weet niet of er
/// nieuwe berichten zijn (er is geen server en geen achtergrondcontrole), en zegt dat er ook bij.
/// Alles blijft op het toestel (UserDefaults).
@MainActor
final class ReminderStore: NSObject, ObservableObject {
    static let shared = ReminderStore()

    static let maxTimes = 4
    /// 12:30 en 20:00, in minuten sinds middernacht.
    static let defaultTimes = [750, 1200]

    @Published private(set) var isOn: Bool
    @Published private(set) var times: [Int]
    /// iOS geeft geen toestemming voor meldingen.
    @Published private(set) var denied = false
    /// Er is op een herinnering getikt; ContentView opent dan de berichten.
    @Published private(set) var openMessages = false

    private let defaults: UserDefaults
    private static let onKey = "zerophone.reminders.on"
    private static let timesKey = "zerophone.reminders.times"
    nonisolated static let idPrefix = "zerophone.reminder."

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isOn = defaults.bool(forKey: Self.onKey)
        times = Self.cleaned(defaults.array(forKey: Self.timesKey) as? [Int] ?? Self.defaultTimes)
        super.init()
    }

    /// Opnieuw lezen zodra de app in beeld is. iOS kan de app al starten voordat de iPhone voor het
    /// eerst is ontgrendeld; UserDefaults lijkt dan leeg, en een wijziging zou je tijden overschrijven.
    func reload() {
        let on = defaults.bool(forKey: Self.onKey)
        let stored = Self.cleaned(defaults.array(forKey: Self.timesKey) as? [Int] ?? Self.defaultTimes)
        if on != isOn { isOn = on }
        if stored != times { times = stored }
    }

    /// Aanroepen tijdens de start van de app, zodat een tik op een herinnering ook aankomt als de
    /// app nog niet draaide.
    func start() {
        UNUserNotificationCenter.current().delegate = self
    }

    func handled() { openMessages = false }

    /// Geldige tijden, op volgorde en zonder dubbele.
    static func cleaned(_ times: [Int]) -> [Int] {
        Array(Set(times.filter { (0..<1440).contains($0) }).sorted().prefix(maxTimes))
    }

    static func requests(for times: [Int]) -> [UNNotificationRequest] {
        cleaned(times).map { minutes in
            let content = UNMutableNotificationContent()
            // iOS vertaalt pas als de melding verschijnt; anders houdt hij de taal van het inplannen.
            content.title = NSString.localizedUserNotificationString(forKey: "Even je berichten bekijken?", arguments: nil)
            content.body = NSString.localizedUserNotificationString(
                forKey: "Dit is je vaste moment. Of er iets nieuws is, zie je in Zerophone.", arguments: nil)
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(
                dateMatching: DateComponents(hour: minutes / 60, minute: minutes % 60), repeats: true)
            return UNNotificationRequest(identifier: idPrefix + "\(minutes)", content: content, trigger: trigger)
        }
    }

    func setOn(_ on: Bool) async {
        if on {
            let granted = (try? await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound])) ?? false
            denied = !granted
            isOn = granted
        } else {
            isOn = false
            denied = false
        }
        save()
    }

    func setTime(at index: Int, to minutes: Int) {
        guard times.indices.contains(index) else { return }
        times[index] = minutes   // niet sorteren: de rij zou onder je vinger verspringen
        save()
    }

    func addTime() {
        guard times.count < Self.maxTimes else { return }
        // Eerste hele uur vanaf 9:00 dat nog vrij is.
        guard let free = (9..<24).map({ $0 * 60 }).first(where: { !times.contains($0) }) else { return }
        times = Self.cleaned(times + [free])
        save()
    }

    func removeTimes(at offsets: IndexSet) {
        times.remove(atOffsets: offsets)
        if times.isEmpty {
            times = Self.defaultTimes
            isOn = false
        }
        save()
    }

    private func save() {
        defaults.set(isOn, forKey: Self.onKey)
        defaults.set(times, forKey: Self.timesKey)
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()   // de app plant alleen deze herinneringen
        guard isOn else { return }
        for request in Self.requests(for: times) { center.add(request) }
    }

    /// Meldingen kunnen intussen in Instellingen zijn uitgezet; dan niet doen alsof het werkt.
    func refreshPermission() async {
        guard isOn else { return }
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        denied = status == .denied
    }
}

extension ReminderStore: UNUserNotificationCenterDelegate {
    // Bewust niet de async-variant: die meldt zich op een achtergrondthread af, en dan breekt UIKit
    // de app af zodra iemand op een herinnering tikt (gezien in de simulator, iOS 27.2).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let ours = response.notification.request.identifier.hasPrefix(Self.idPrefix)
            && response.actionIdentifier == UNNotificationDefaultActionIdentifier
        Self.finishTap(ours: ours, done: completionHandler)
    }

    /// Op welke thread iOS ons ook aanroept: afronden gebeurt op de hoofdthread.
    nonisolated static func finishTap(ours: Bool, done: @escaping () -> Void) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { if ours { ReminderStore.shared.openMessages = true } }
            done()
        }
    }
}

/// Het blok in de tab Zerophone.
struct ReminderSection: View {
    @ObservedObject private var reminders = ReminderStore.shared

    var body: some View {
        Section {
            Toggle("Herinner me", isOn: Binding(get: { reminders.isOn },
                                                set: { on in Task { await reminders.setOn(on) } }))
            if reminders.isOn {
                ForEach(Array(reminders.times.enumerated()), id: \.offset) { index, minutes in
                    AdaptiveRow {
                        DatePicker("Moment \(index + 1)", selection: Binding(
                            get: { Self.date(minutes) },
                            set: { reminders.setTime(at: index, to: Self.minutes($0)) }),
                            displayedComponents: .hourAndMinute)
                        // Vegen werkt ook, maar is niet te zien en niet voor iedereen te doen.
                        Button { reminders.removeTimes(at: IndexSet(integer: index)) } label: {
                            Image(systemName: "minus.circle.fill")
                                .foregroundStyle(.red)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Verwijder moment \(index + 1)")
                    }
                }
                .onDelete { reminders.removeTimes(at: $0) }
                if reminders.times.count < ReminderStore.maxTimes {
                    Button("Moment toevoegen") { reminders.addTime() }
                }
            }
            if reminders.denied, let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                Text("Meldingen staan uit voor Zerophone.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Link("Open Instellingen", destination: url)
            }
        } header: {
            Text("Vaste kijkmomenten")
        } footer: {
            Text("Een herinnering om je berichten te bekijken. Zerophone kan niet zien of er iets nieuws is.")
        }
        .task { await reminders.refreshPermission() }
        // Zonder toestemming springt de schakelaar terug; VoiceOver hoort anders niet waarom.
        .onChange(of: reminders.denied) { _, denied in
            if denied { VoiceOver.say(String(localized: "Meldingen staan uit voor Zerophone.")) }
        }
    }

    static func date(_ minutes: Int) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
    }

    static func minutes(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
}
