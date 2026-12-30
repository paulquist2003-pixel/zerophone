import Foundation
import CryptoKit
import Security

/// De onderdelen die de gebruiker per stuk aan of uit kan zetten (alleen Instagram).
/// Standaard: Reels, Verkennen en voorgestelde posts staan uit; Stories en de hoofdfeed aan.
struct SectionSettings: Equatable {
    var blockReels = true
    var blockExplore = true
    var blockSuggested = true
    var blockStories = false
    var messagesOnly = false
}

/// Eén schakelaar in de instellingen. Aan is altijd de strenge stand.
enum FilterSection: String, CaseIterable, Identifiable {
    case blockReels, blockExplore, blockSuggested, blockStories, messagesOnly
    /// Het slot op de gewone Instagram-app (concept, alleen in project-slot.yml te bedienen).
    case lockApp

    /// Wat de webpagina raakt; het slot op de andere app hoort daar niet bij.
    static let pageSections = allCases.filter(\.affectsPage)
    var affectsPage: Bool { self != .lockApp }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .blockReels: return "Reels blokkeren"
        case .blockExplore: return "Verkennen blokkeren"
        case .blockSuggested: return "Voorgestelde posts verbergen"
        case .blockStories: return "Stories blokkeren"
        case .messagesOnly: return "Alleen berichten"
        case .lockApp: return "Instagram-app op slot"
        }
    }

    /// Wat er opengaat als je de schakelaar uitzet; voor "Wil je ... nog steeds openzetten?".
    var openName: String {
        switch self {
        case .blockReels: return "Reels"
        case .blockExplore: return "Verkennen"
        case .blockSuggested: return "voorgestelde posts"
        case .blockStories: return "Stories"
        case .messagesOnly: return "de feed"
        case .lockApp: return "de gewone Instagram-app"
        }
    }
}

/// Het antwoord op de vraag na de bedenktijd.
enum OpenChoice: CaseIterable {
    case keepClosed, quarter, today, keepOpen
}

/// Bewaart een klein blok gegevens in de sleutelhanger van iOS. Dat blijft meestal staan als de
/// app wordt verwijderd (bekend gedrag van iOS, niet door Apple gegarandeerd), zodat opnieuw
/// installeren de instellingen, de bedenktijd en de pincode niet wist.
enum KeychainBox {
    private static let service = "nl.paulquist.zerophone.state"

    private static func base(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    enum ReadResult {
        case found(Data)
        /// Er is nog nooit iets bewaard.
        case missing
        /// De eerste ontgrendeling na een herstart moet nog komen; iOS kan de app dan al starten.
        case locked
        /// Er staat misschien wel iets, maar het is nu niet te lezen.
        case failed
    }

    static func read(_ account: String) -> ReadResult {
        var query = base(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        switch SecItemCopyMatching(query as CFDictionary, &out) {
        case errSecSuccess: return (out as? Data).map { .found($0) } ?? .failed
        case errSecItemNotFound: return .missing
        case errSecInteractionNotAllowed: return .locked
        default: return .failed
        }
    }

    @discardableResult
    static func write(_ account: String, _ data: Data) -> Bool {
        let update = [kSecValueData as String: data]
        if SecItemUpdate(base(account) as CFDictionary, update as CFDictionary) == errSecSuccess {
            return true
        }
        var add = base(account)
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }
}

/// Alles wat een zwak moment moet overleven: de schakelaars, de bedenktijd, wat er in de wacht
/// staat en de pincode. Tijden zijn seconden sinds 1970.
struct StoredState: Codable, Equatable {
    var blockReels = true
    var blockExplore = true
    var blockSuggested = true
    var blockStories = false
    var messagesOnly = false
    var lockApp = false

    /// Zo lang duurt het voordat een onderdeel dat je openzet ook echt opengaat.
    var delayHours = 48
    /// Een kortere bedenktijd die pas later ingaat.
    var pendingDelayHours: Int?
    var pendingDelayAt: Double?
    /// Onderdeel -> moment waarop de bedenktijd om is. Daarna volgt eerst de vraag of je het nog wilt.
    var pendingOpen: [String: Double] = [:]
    /// Onderdeel -> moment waarop een tijdelijke opening vanzelf weer dichtgaat.
    var openUntil: [String: Double] = [:]
    /// Onderdeel -> moment waarop het strenger is gezet (voor de korte terugdraaitijd).
    var tightenedAt: [String: Double] = [:]

    /// Beginnen in de inbox in plaats van op de feed. Een voorkeur, geen slot: geen bedenktijd.
    var startInMessages = true

    var pinHash: String?
    var pinSalt: String?
    /// Moment waarop een vergeten pincode vervalt.
    var pinResetAt: Double?
    /// Foute pogingen sinds de laatste goede, en tot wanneer de cijfertoetsen op slot zitten.
    var pinFails = 0
    var pinLockedUntil: Double?

    init() {}

    /// Ontbrekende sleutels krijgen de standaardwaarde, zodat een latere versie velden kan toevoegen.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = StoredState()
        blockReels = try c.decodeIfPresent(Bool.self, forKey: .blockReels) ?? d.blockReels
        blockExplore = try c.decodeIfPresent(Bool.self, forKey: .blockExplore) ?? d.blockExplore
        blockSuggested = try c.decodeIfPresent(Bool.self, forKey: .blockSuggested) ?? d.blockSuggested
        blockStories = try c.decodeIfPresent(Bool.self, forKey: .blockStories) ?? d.blockStories
        messagesOnly = try c.decodeIfPresent(Bool.self, forKey: .messagesOnly) ?? d.messagesOnly
        lockApp = try c.decodeIfPresent(Bool.self, forKey: .lockApp) ?? d.lockApp
        delayHours = try c.decodeIfPresent(Int.self, forKey: .delayHours) ?? d.delayHours
        pendingDelayHours = try c.decodeIfPresent(Int.self, forKey: .pendingDelayHours)
        pendingDelayAt = try c.decodeIfPresent(Double.self, forKey: .pendingDelayAt)
        pendingOpen = try c.decodeIfPresent([String: Double].self, forKey: .pendingOpen) ?? [:]
        tightenedAt = try c.decodeIfPresent([String: Double].self, forKey: .tightenedAt) ?? [:]
        openUntil = try c.decodeIfPresent([String: Double].self, forKey: .openUntil) ?? [:]
        // Wie de app al had, begon altijd op de feed; dat verandert niet ongevraagd.
        startInMessages = try c.decodeIfPresent(Bool.self, forKey: .startInMessages) ?? false
        pinHash = try c.decodeIfPresent(String.self, forKey: .pinHash)
        pinSalt = try c.decodeIfPresent(String.self, forKey: .pinSalt)
        pinResetAt = try c.decodeIfPresent(Double.self, forKey: .pinResetAt)
        pinFails = try c.decodeIfPresent(Int.self, forKey: .pinFails) ?? 0
        pinLockedUntil = try c.decodeIfPresent(Double.self, forKey: .pinLockedUntil)
    }

    func value(_ section: FilterSection) -> Bool {
        switch section {
        case .blockReels: return blockReels
        case .blockExplore: return blockExplore
        case .blockSuggested: return blockSuggested
        case .blockStories: return blockStories
        case .messagesOnly: return messagesOnly
        case .lockApp: return lockApp
        }
    }

    mutating func setValue(_ section: FilterSection, _ on: Bool) {
        switch section {
        case .blockReels: blockReels = on
        case .blockExplore: blockExplore = on
        case .blockSuggested: blockSuggested = on
        case .blockStories: blockStories = on
        case .messagesOnly: messagesOnly = on
        case .lockApp: lockApp = on
        }
    }

    static let account = "state"
}

/// Waar `StoredState` staat. De sleutelhanger is vervangbaar, zodat de tests een vergrendelde of
/// kapotte sleutelhanger kunnen nadoen.
struct StateStorage {
    var read: () -> KeychainBox.ReadResult = { KeychainBox.read(StoredState.account) }
    var write: (Data) -> Bool = { KeychainBox.write(StoredState.account, $0) }
    var defaults: UserDefaults = .standard

    /// Hoe zeker is het dat dit de echte stand is, en waar mag er dus worden opgeslagen?
    enum Trust {
        /// Echt gelezen, of er was nog niets.
        case sure
        /// De sleutelhanger gaf een fout: die niet overschrijven, wijzigingen apart bewaren.
        case unreadable
        /// Nog op slot: nergens opslaan.
        case locked
    }

    /// Nieuwste stand als schrijven naar de sleutelhanger mislukte; gaat dus voor.
    private static let failedWriteKey = "zerophone.state"
    /// Wijzigingen terwijl de sleutelhanger onleesbaar was; vervalt zodra die weer te lezen is.
    private static let temporaryKey = "zerophone.state.temporary"

    func load() -> (state: StoredState, trust: Trust) {
        let decoder = JSONDecoder()
        func copy(_ key: String) -> StoredState? {
            defaults.data(forKey: key).flatMap { try? decoder.decode(StoredState.self, from: $0) }
        }
        let result = read()
        if case .locked = result { return (StoredState(), .locked) }
        if let newest = copy(Self.failedWriteKey) { return (newest, .sure) }
        switch result {
        case .found(let data):
            if let state = try? decoder.decode(StoredState.self, from: data) { return (state, .sure) }
        case .missing:
            return (oldBuilds(), .sure)
        case .locked, .failed:
            break
        }
        return (copy(Self.temporaryKey) ?? StoredState(), .unreadable)
    }

    /// De instellingen van build 8 en eerder: losse sleutels in UserDefaults.
    private func oldBuilds() -> StoredState {
        var state = StoredState()
        state.startInMessages = !defaults.bool(forKey: "zerophone.onboardingDone")
        for section in FilterSection.allCases {
            let key = "zerophone.setting." + section.rawValue
            if defaults.object(forKey: key) != nil {
                state.setValue(section, defaults.bool(forKey: key))
            }
        }
        if let hash = defaults.string(forKey: "zerophone.pin.hash"),
           let salt = defaults.string(forKey: "zerophone.pin.salt") {
            state.pinHash = hash
            state.pinSalt = salt
        }
        return state
    }

    func save(_ state: StoredState, trust: Trust) {
        guard trust != .locked, let data = try? JSONEncoder().encode(state) else { return }
        if trust == .unreadable {
            defaults.set(data, forKey: Self.temporaryKey)
        } else if write(data) {
            defaults.removeObject(forKey: Self.failedWriteKey)
            defaults.removeObject(forKey: Self.temporaryKey)
        } else {
            // Kopie voor het geval de sleutelhanger niet werkt; die overleeft herinstalleren niet.
            defaults.set(data, forKey: Self.failedWriteKey)
        }
    }
}

/// De instellingen met het principe: strenger zetten gaat direct, losser zetten pas na de
/// bedenktijd, en dan nog alleen als je het op dat moment opnieuw kiest. Zonder antwoord binnen
/// een dag vervalt het verzoek. Wie zich binnen tien minuten bedenkt na het strenger zetten, mag direct terug.
/// De klok van het toestel telt; wie die verzet, kan de bedenktijd omzeilen.
@MainActor
final class ZerophoneSettings: ObservableObject {
    static let shared = ZerophoneSettings()

    static let delayChoices = [0, 6, 12, 24, 48, 72]
    static let undoWindow: TimeInterval = 600
    /// Zo lang na de bedenktijd kun je nog antwoorden; daarna blijft het dicht.
    static let answerWindow: TimeInterval = 24 * 3600
    static let quarterSeconds: TimeInterval = 15 * 60
    static let minPinResetHours = 24

    /// Wordt hoger bij elke wijziging die de webview raakt; ContentView past dan de webview aan.
    @Published private(set) var revision = 0
    @Published private(set) var state: StoredState
    /// De laatste wijziging kwam van de klok (tijdelijke opening voorbij), niet van een tik.
    private(set) var lastChangeByClock = false

    /// `nil` in tests die niets opslaan.
    private let storage: StateStorage?
    private var trust: StateStorage.Trust
    /// Echt gelezen; anders kan `state` de standaardstand zijn en mag er niets op worden losgezet.
    var isCertain: Bool { trust == .sure }

    private convenience init() { self.init(storage: StateStorage()) }

    init(storage: StateStorage) {
        let loaded = storage.load()
        var first = loaded.state
        _ = Self.applyDue(to: &first, now: Date().timeIntervalSince1970)
        state = first
        trust = loaded.trust
        self.storage = storage
        postponed = Set(UserDefaults.standard.stringArray(forKey: Self.postponedKey) ?? [])
        if trust == .sure { storage.save(first, trust: trust) }
    }

    /// Voor tests: begint met deze stand en slaat niets op.
    init(testState: StoredState) {
        state = testState
        trust = .sure
        storage = nil
    }

    var current: SectionSettings {
        SectionSettings(blockReels: state.blockReels,
                        blockExplore: state.blockExplore,
                        blockSuggested: state.blockSuggested,
                        blockStories: state.blockStories,
                        messagesOnly: state.messagesOnly)
    }

    var hasPin: Bool { state.pinHash != nil }
    var delayHours: Int { state.delayHours }

    func isOn(_ section: FilterSection) -> Bool { state.value(section) }

    /// Moment waarop de bedenktijd van dit onderdeel om is, als het in de wacht staat.
    func pendingDate(_ section: FilterSection) -> Date? {
        state.pendingOpen[section.rawValue].map { Date(timeIntervalSince1970: $0) }
    }

    /// Moment waarop dit onderdeel vanzelf weer dichtgaat, als het tijdelijk open staat.
    func openUntil(_ section: FilterSection) -> Date? {
        state.openUntil[section.rawValue].map { Date(timeIntervalSince1970: $0) }
    }

    /// De bedenktijd is om en er is nog geen antwoord.
    func awaitsAnswer(_ section: FilterSection, now: Date = Date()) -> Bool {
        guard state.value(section), let at = state.pendingOpen[section.rawValue] else { return false }
        let t = now.timeIntervalSince1970
        return t >= at && t < at + Self.answerWindow
    }

    /// Het eerste onderdeel waarover de app nu een vraag mag stellen.
    func question(now: Date = Date()) -> FilterSection? {
        FilterSection.allCases.first { awaitsAnswer($0, now: now) }
    }

    private static let postponedKey = "zerophone.questionsPostponed"
    private var postponed: Set<String> = []

    private func questionID(_ section: FilterSection) -> String {
        "\(section.rawValue)@\(state.pendingOpen[section.rawValue] ?? 0)"
    }

    /// De vraag die de app uit zichzelf mag tonen: één keer per verzoek. Daarna staat hij alleen nog
    /// bij de schakelaar in de instellingen.
    func questionToAsk(now: Date = Date()) -> FilterSection? {
        FilterSection.allCases.first { awaitsAnswer($0, now: now) && !postponed.contains(questionID($0)) }
    }

    /// Weggeveegd zonder antwoord. Doet niets als er wel is geantwoord.
    func postponeQuestion(_ section: FilterSection, now: Date = Date()) {
        guard awaitsAnswer(section, now: now) else { return }
        postponed.insert(questionID(section))
        if storage != nil { UserDefaults.standard.set(Array(postponed.suffix(10)), forKey: Self.postponedKey) }
    }

    func answer(_ section: FilterSection, _ choice: OpenChoice, now: Date = Date()) {
        guard awaitsAnswer(section, now: now) else { return }
        let key = section.rawValue
        var next = state
        next.pendingOpen[key] = nil
        switch choice {
        case .keepClosed:
            break
        case .quarter:
            next.openUntil[key] = now.timeIntervalSince1970 + Self.quarterSeconds
        case .today:
            let calendar = Calendar.current
            let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
            next.openUntil[key] = midnight.timeIntervalSince1970
        case .keepOpen:
            next.openUntil[key] = nil
        }
        if choice != .keepClosed {
            next.setValue(section, false)
            next.tightenedAt[key] = nil
        }
        store(next, filterChanged: choice != .keepClosed && section.affectsPage)
    }

    /// Eerstvolgende moment waarop er iets verandert zonder dat iemand tikt.
    func nextDue(after now: Date = Date()) -> Date? {
        let t = now.timeIntervalSince1970
        var times = Array(state.openUntil.values)
        for at in state.pendingOpen.values { times += [at, at + Self.answerWindow] }
        times += [state.pendingDelayAt, state.pinResetAt].compactMap { $0 }
        return times.filter { $0 > t }.min().map { Date(timeIntervalSince1970: $0) }
    }

    var startInMessages: Bool { state.startInMessages }

    func setStartInMessages(_ on: Bool) {
        var next = state
        next.startInMessages = on
        store(next, filterChanged: false)
    }

    var pendingDelay: (hours: Int, date: Date)? {
        guard let hours = state.pendingDelayHours, let at = state.pendingDelayAt else { return nil }
        return (hours, Date(timeIntervalSince1970: at))
    }

    var pinResetDate: Date? {
        state.pinResetAt.map { Date(timeIntervalSince1970: $0) }
    }

    func set(_ section: FilterSection, _ on: Bool, now: Date = Date()) {
        let key = section.rawValue
        let t = now.timeIntervalSince1970
        var next = state
        var changedFilter = false

        if on {
            next.pendingOpen[key] = nil
            if !next.value(section) {
                next.setValue(section, true)
                // Een tijdelijke opening eerder sluiten geeft geen tien minuten terugdraaitijd:
                // anders maak je van een kwartier met twee tikken een blijvende opening.
                next.tightenedAt[key] = next.openUntil[key] == nil ? t : nil
                next.openUntil[key] = nil
                changedFilter = true
            }
        } else {
            guard next.value(section) else { return }
            let justTightened = t - (next.tightenedAt[key] ?? 0) < Self.undoWindow
            if next.delayHours == 0 || justTightened {
                next.pendingOpen[key] = nil
                next.setValue(section, false)
                changedFilter = true
            } else if next.pendingOpen[key] == nil {
                next.pendingOpen[key] = t + Double(next.delayHours) * 3600
            }
        }
        store(next, filterChanged: changedFilter && section.affectsPage)
    }

    func cancelPending(_ section: FilterSection) {
        var next = state
        next.pendingOpen[section.rawValue] = nil
        store(next, filterChanged: false)
    }

    /// Langer zetten gaat meteen; korter zetten pas na de huidige bedenktijd.
    func setDelay(_ hours: Int, now: Date = Date()) {
        var next = state
        if hours >= next.delayHours {
            next.delayHours = hours
            next.pendingDelayHours = nil
            next.pendingDelayAt = nil
        } else {
            next.pendingDelayHours = hours
            next.pendingDelayAt = now.timeIntervalSince1970 + Double(next.delayHours) * 3600
        }
        store(next, filterChanged: false)
    }

    func cancelPendingDelay() {
        var next = state
        next.pendingDelayHours = nil
        next.pendingDelayAt = nil
        store(next, filterChanged: false)
    }

    // MARK: Pincode

    func setPin(hash: String, salt: String) {
        var next = state
        next.pinHash = hash
        next.pinSalt = salt
        next.pinResetAt = nil
        next.pinFails = 0
        next.pinLockedUntil = nil
        store(next, filterChanged: false)
    }

    func clearPin() {
        var next = state
        next.pinHash = nil
        next.pinSalt = nil
        next.pinResetAt = nil
        next.pinFails = 0
        next.pinLockedUntil = nil
        store(next, filterChanged: false)
    }

    /// Wachttijd na zoveel foute pogingen, oplopend zoals bij de toegangscode van iOS. Met een vaste
    /// minuut waren alle 10.000 codes in anderhalve dag te proberen.
    static func pinLockSeconds(afterFails fails: Int) -> TimeInterval {
        switch fails {
        case ..<5: return 0
        case 5: return 60
        case 6: return 5 * 60
        case 7: return 15 * 60
        default: return 3600
        }
    }

    /// Seconden tot er weer een poging mag; 0 als dat nu al mag.
    func pinLockRemaining(now: Date = Date()) -> TimeInterval {
        guard let until = state.pinLockedUntil else { return 0 }
        // Is de klok teruggezet, dan nooit langer wachten dan de wachttijd zelf.
        return min(max(0, until - now.timeIntervalSince1970), Self.pinLockSeconds(afterFails: state.pinFails))
    }

    /// Is de klok teruggezet, dan ligt het einde soms dagen verder. Zet het op nu plus de wachttijd.
    private static func capPinLock(in state: inout StoredState, now: Double) {
        guard let until = state.pinLockedUntil else { return }
        let latest = now + pinLockSeconds(afterFails: state.pinFails)
        if until > latest { state.pinLockedUntil = latest }
    }

    func capPinLock(now: Date = Date()) {
        var next = state
        Self.capPinLock(in: &next, now: now.timeIntervalSince1970)
        store(next, filterChanged: false)
    }

    func recordPinAttempt(ok: Bool, now: Date = Date()) {
        var next = state
        next.pinFails = ok ? 0 : next.pinFails + 1
        let wait = Self.pinLockSeconds(afterFails: next.pinFails)
        next.pinLockedUntil = wait > 0 ? now.timeIntervalSince1970 + wait : nil
        store(next, filterChanged: false)
    }

    /// Uren tot een vergeten pincode vervalt: de bedenktijd, maar minstens een dag.
    var pinResetHours: Int { max(state.delayHours, Self.minPinResetHours) }

    func requestPinReset(now: Date = Date()) {
        guard hasPin, state.pinResetAt == nil else { return }
        var next = state
        next.pinResetAt = now.timeIntervalSince1970 + Double(pinResetHours) * 3600
        store(next, filterChanged: false)
    }

    func cancelPinReset() {
        var next = state
        next.pinResetAt = nil
        store(next, filterChanged: false)
    }

    // MARK: Wat in de wacht staat

    /// Voert uit wat aan de beurt is. Aanroepen als de app actief wordt en bij het openen van
    /// de instellingen.
    func applyDue(now: Date = Date()) {
        // Bij de start niet te lezen: nu opnieuw proberen.
        if trust != .sure, let storage {
            let loaded = storage.load()
            trust = loaded.trust
            if trust == .sure, loaded.state != state {
                state = loaded.state
                lastChangeByClock = false
                revision += 1
            }
        }
        var next = state
        let filterChanged = Self.applyDue(to: &next, now: now.timeIntervalSince1970)
        if next != state { store(next, filterChanged: filterChanged, byClock: true) }
    }

    /// Geeft terug of een schakelaar is omgezet.
    private static func applyDue(to state: inout StoredState, now: Double) -> Bool {
        var filterChanged = false
        for section in FilterSection.allCases {
            let key = section.rawValue
            if let until = state.openUntil[key], until <= now {
                state.openUntil[key] = nil
                if !state.value(section) {
                    state.setValue(section, true)
                    if section.affectsPage { filterChanged = true }
                }
            }
            // Bedenktijd om: niets gaat vanzelf open (zie `question`); zonder antwoord vervalt het.
            if let at = state.pendingOpen[key], at + answerWindow <= now {
                state.pendingOpen[key] = nil
            }
        }
        if let hours = state.pendingDelayHours, let at = state.pendingDelayAt, at <= now {
            state.delayHours = hours
            state.pendingDelayHours = nil
            state.pendingDelayAt = nil
        }
        capPinLock(in: &state, now: now)
        if let at = state.pinResetAt, at <= now {
            state.pinHash = nil
            state.pinSalt = nil
            state.pinResetAt = nil
            state.pinFails = 0
            state.pinLockedUntil = nil
        }
        return filterChanged
    }

    private func store(_ next: StoredState, filterChanged: Bool, byClock: Bool = false) {
        guard next != state else { return }
        if filterChanged { lastChangeByClock = byClock }
        state = next
        storage?.save(next, trust: trust)
        if filterChanged { revision += 1 }
    }
}

// MARK: - Pincode

enum PinCheck {
    case ok
    case wrong(attemptsLeft: Int)
    case locked(seconds: Int)
}

/// Pincode van 4 cijfers op de instellingen. De gezouten hash staat bij de instellingen in de
/// sleutelhanger, dus opnieuw installeren haalt hem niet weg. Vergeten? Dan kan een reset worden
/// aangevraagd; die gaat in na de bedenktijd (zie `ZerophoneSettings.requestPinReset`).
@MainActor
final class PinStore: ObservableObject {
    static let shared = PinStore()

    /// Losse sleutels van eerdere builds; alles staat nu in de sleutelhanger.
    private static let oldKeys = ["zerophone.pin.hash", "zerophone.pin.salt", "zerophone.pin.fails", "zerophone.pin.lockedUntil"]
    private static let maxAttempts = 5

    private init() {}

    var hasPin: Bool { ZerophoneSettings.shared.hasPin }

    static func hash(_ pin: String, salt: String) -> String {
        let digest = SHA256.hash(data: Data((salt + pin).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    func set(_ pin: String) {
        let salt = UUID().uuidString
        ZerophoneSettings.shared.setPin(hash: Self.hash(pin, salt: salt), salt: salt)
        Self.oldKeys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        objectWillChange.send()
    }

    func remove() {
        ZerophoneSettings.shared.clearPin()
        Self.oldKeys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        objectWillChange.send()
    }

    func verify(_ pin: String, settings: ZerophoneSettings? = nil, now: Date = Date()) -> PinCheck {
        let settings = settings ?? ZerophoneSettings.shared
        settings.capPinLock(now: now)
        let wait = settings.pinLockRemaining(now: now)
        if wait > 0 { return .locked(seconds: Int(wait.rounded(.up))) }
        guard let salt = settings.state.pinSalt, let stored = settings.state.pinHash else { return .ok }
        if Self.hash(pin, salt: salt) == stored {
            settings.recordPinAttempt(ok: true, now: now)
            return .ok
        }
        settings.recordPinAttempt(ok: false, now: now)
        let lock = settings.pinLockRemaining(now: now)
        if lock > 0 { return .locked(seconds: Int(lock.rounded(.up))) }
        return .wrong(attemptsLeft: Self.maxAttempts - settings.state.pinFails)
    }
}
