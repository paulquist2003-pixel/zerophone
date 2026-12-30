import Foundation

/// De vriendenlijst. Wederzijdse volgers komen er direct op; elk ander account pas na de
/// bedenktijd. Verwijderen gaat direct. Tijden zijn seconden sinds 1970.
struct FriendsState: Codable, Equatable {
    /// Gebruikersnaam (kleine letters) -> kwam erop als wederzijdse volger (anders zelf gekozen).
    var friends: [String: Bool] = [:]
    /// Gebruikersnaam -> moment waarop de bedenktijd om is.
    var pending: [String: Double] = [:]
    /// Zelf verwijderd: een volgende keer ophalen zet diegene niet ongevraagd terug.
    var removed: [String: Double] = [:]
    /// Je eigen gebruikersnaam: alleen je eigen lijsten worden gelezen.
    var selfName: String?

    /// Dezelfde vorm als in friends.js: kleine letters, zonder @. Nil als het geen naam kan zijn.
    static func clean(_ raw: String) -> String? {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if name.hasPrefix("@") { name.removeFirst() }
        return name.range(of: "^[a-z0-9._]{1,30}$", options: .regularExpression) == nil ? nil : name
    }

    enum RequestResult: Equatable { case already, now, waits(Double) }

    /// `setup`: "Alleen vrienden" heeft nog nooit aangestaan. Er is dan niets om te omzeilen.
    mutating func request(_ name: String, delayHours: Int, setup: Bool, now: Double) -> RequestResult {
        if friends[name] != nil || name == selfName { return .already }
        // Per ongeluk verwijderd: tien minuten lang direct terug, net als bij de schakelaars.
        let undo = removed[name].map { now >= $0 && now - $0 < ZerophoneSettings.undoWindow } ?? false
        if setup || undo || delayHours == 0 {
            friends[name] = false
            pending[name] = nil
            removed[name] = nil
            return .now
        }
        let at = pending[name] ?? now + Double(delayHours) * 3600
        pending[name] = at
        return .waits(at)
    }

    mutating func remove(_ name: String, now: Double) {
        guard friends.removeValue(forKey: name) != nil else { return }
        removed[name] = now
    }

    mutating func addMutual(_ names: Set<String>) {
        for name in names where friends[name] == nil && removed[name] == nil && name != selfName {
            friends[name] = true
            pending[name] = nil
        }
    }

    mutating func applyDue(now: Double) {
        for (name, at) in pending where at <= now {
            pending[name] = nil
            removed[name] = nil
            friends[name] = false
        }
    }
}

/// Bewaart de lijst in de sleutelhanger, naast de instellingen: opnieuw installeren is dan geen
/// omweg langs de bedenktijd. De lijst gaat nooit naar een server.
@MainActor
final class FriendsStore: ObservableObject {
    static let shared = FriendsStore()

    @Published private(set) var state: FriendsState
    /// Hoger bij elke wijziging die de open pagina raakt; ContentView geeft die door.
    @Published private(set) var revision = 0
    /// De gebruiker loopt nu zijn lijsten Volgers en Volgend door.
    @Published private(set) var reading = false
    /// Wat er tijdens het ophalen langskwam. Alleen in het geheugen; bewaard wordt alleen de lijst.
    @Published private(set) var followers: Set<String> = []
    @Published private(set) var following: Set<String> = []

    private static let account = "friends"
    private static let fallbackKey = "zerophone.friends"
    private let persists: Bool
    private var waitsForKeychain = false
    private let settings: ZerophoneSettings

    private init() {
        settings = .shared
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "zerophone.testFriends") {   // schermafdruk in de UI-test
            persists = false
            var sample = FriendsState()
            sample.selfName = "voorbeeld"
            sample.friends = ["anna.voorbeeld": true, "bram_voorbeeld": true, "kantoor.voorbeeld": false]
            sample.pending = ["winkel.voorbeeld": Date().timeIntervalSince1970 + 40 * 3600]
            state = sample
            following = ["anna.voorbeeld", "bram_voorbeeld", "krant.voorbeeld"]
            return
        }
        #endif
        persists = true
        let loaded = Self.load()
        state = loaded ?? FriendsState()
        waitsForKeychain = loaded == nil
        applyDue()
    }

    /// Voor tests: begint met deze stand en slaat niets op.
    init(testState: FriendsState, settings: ZerophoneSettings) {
        state = testState
        self.settings = settings
        persists = false
    }

    /// Nil als de sleutelhanger op slot zit of een fout geeft: dan later opnieuw proberen en tot
    /// die tijd niets opslaan, anders overschrijft een lege lijst de echte.
    private static func load() -> FriendsState? {
        let decoder = JSONDecoder()
        // Staat hier iets, dan mislukte de laatste keer opslaan in de sleutelhanger: dit is nieuwer.
        if let data = UserDefaults.standard.data(forKey: fallbackKey),
           let state = try? decoder.decode(FriendsState.self, from: data) { return state }
        switch KeychainBox.read(account) {
        // Beschadigd: opnieuw beginnen. Er is dan niets te redden, en nooit meer opslaan is erger.
        case .found(let data): return (try? decoder.decode(FriendsState.self, from: data)) ?? FriendsState()
        case .missing: return FriendsState()
        case .locked, .failed: return nil
        }
    }

    var names: [String] { state.friends.keys.sorted() }
    struct Waiting: Identifiable {
        let name: String
        let at: Double
        var id: String { name }
        var date: Date { Date(timeIntervalSince1970: at) }
    }

    var pending: [Waiting] {
        state.pending.map { Waiting(name: $0.key, at: $0.value) }.sorted { ($0.at, $0.name) < ($1.at, $1.name) }
    }
    /// Volg je wel, maar staat niet op de lijst. Alleen bekend na het ophalen.
    var candidates: [String] {
        following.filter { state.friends[$0] == nil && state.pending[$0] == nil }.sorted()
    }
    private var setup: Bool { !settings.state.friendsEverOn }

    // MARK: Wijzigen

    /// Zet een account op de lijst en geeft de tekst voor de melding terug.
    @discardableResult
    func request(_ raw: String, now: Date = Date()) -> String {
        guard let name = FriendsState.clean(raw) else { return "Dat is geen gebruikersnaam" }
        var next = state
        let result = next.request(name, delayHours: settings.delayHours, setup: setup, now: now.timeIntervalSince1970)
        store(next)
        switch result {
        case .already: return "\(name) staat al op je lijst"
        case .now: return "\(name) staat op je vriendenlijst"
        case .waits(let at): return "\(name) staat vanaf \(Self.label(at)) op je vriendenlijst"
        }
    }

    /// De knop op een afgeschermd profiel. Met een pincode kan dat alleen in de tab Zerophone.
    func requestFromPage(_ raw: String, now: Date = Date()) -> String {
        settings.hasPin ? "Toevoegen kan in de tab Zerophone, met je pincode" : request(raw, now: now)
    }

    func remove(_ name: String, now: Date = Date()) {
        var next = state
        next.remove(name, now: now.timeIntervalSince1970)
        store(next)
    }

    func cancel(_ name: String) {
        var next = state
        next.pending[name] = nil
        store(next)
    }

    func applyDue(now: Date = Date()) {
        if waitsForKeychain, let stored = Self.load() {
            waitsForKeychain = false
            if stored != state {
                state = stored
                revision += 1
            }
        }
        var next = state
        next.applyDue(now: now.timeIntervalSince1970)
        store(next)
    }

    func nextDue(after now: Date = Date()) -> Date? {
        state.pending.values.filter { $0 > now.timeIntervalSince1970 }.min().map { Date(timeIntervalSince1970: $0) }
    }

    // MARK: Ophalen

    func startReading() {
        followers = []
        following = []
        reading = true
        revision += 1
    }

    func stopReading() {
        guard reading else { return }
        reading = false
        revision += 1
    }

    func setSelf(_ raw: String) {
        guard let name = FriendsState.clean(raw), name != state.selfName else { return }
        // Ander account: de namen van daarnet horen daar niet bij.
        followers = []
        following = []
        var next = state
        next.selfName = name
        store(next)
    }

    /// Namen die langskwamen terwijl de gebruiker door een van de lijsten scrolde.
    func seen(_ raw: [String], inFollowers: Bool) {
        guard reading else { return }
        let names = Set(raw.compactMap(FriendsState.clean))
        if inFollowers { followers.formUnion(names) } else { following.formUnion(names) }
        var next = state
        next.addMutual(followers.intersection(following))
        store(next)
    }

    // MARK: Naar de pagina

    private struct Page: Encodable {
        let on: Bool
        let me: String?
        let names: [String]
        let pending: [String: String]
        let sync: Bool

        enum CodingKeys: String, CodingKey {
            case on, me = "self", names, pending, sync
        }
    }

    var pageJSON: String {
        let page = Page(on: settings.current.friendsOnly, me: state.selfName, names: names,
                        pending: state.pending.mapValues(Self.label), sync: reading)
        guard let data = try? JSONEncoder().encode(page) else { return "null" }
        return String(decoding: data, as: UTF8.self)
    }

    static func label(_ at: Double) -> String {
        Date(timeIntervalSince1970: at)
            .formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
    }

    private func store(_ next: FriendsState) {
        guard next != state else { return }
        state = next
        revision += 1
        guard persists, !waitsForKeychain, let data = try? JSONEncoder().encode(next) else { return }
        if KeychainBox.write(Self.account, data) {
            UserDefaults.standard.removeObject(forKey: Self.fallbackKey)
        } else {
            UserDefaults.standard.set(data, forKey: Self.fallbackKey)
        }
    }
}
