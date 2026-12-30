import Foundation

/// Waarom Zerophone iets tegenhield.
enum StopKind: String, CaseIterable {
    case reels, explore, swipe, feedEnd, other

    var label: String {
        switch self {
        case .reels: return String(localized: "Reels")
        case .explore: return String(localized: "Verkennen")
        case .swipe: return String(localized: "Doorswipen")
        case .feedEnd: return String(localized: "Einde van de feed")
        case .other: return String(localized: "Overig (stories, enz.)")
        }
    }

    static func forPath(_ path: String) -> StopKind {
        let p = PlatformRules.normalized(path)
        if p.hasPrefix("/reels/") || p.contains("/reel/") { return .reels }
        if p.hasPrefix("/explore/") { return .explore }
        return .other
    }
}

struct DayCount: Identifiable {
    let id: String
    let label: String
    /// Hele naam van de dag, om voor te lezen.
    let name: String
    let count: Int
}

/// Telt hoe vaak Zerophone iets tegenhield. Alles blijft op het toestel (UserDefaults).
@MainActor
final class StatsStore: ObservableObject {
    static let shared = StatsStore()

    @Published private(set) var perDay: [String: Int]
    @Published private(set) var perKind: [String: Int]

    private static let dayKey = "zerophone.stats.perDay"
    private static let kindKey = "zerophone.stats.perKind"
    private var lastRecorded = Date.distantPast

    private init() {
        let defaults = UserDefaults.standard
        perDay = defaults.dictionary(forKey: Self.dayKey) as? [String: Int] ?? [:]
        perKind = defaults.dictionary(forKey: Self.kindKey) as? [String: Int] ?? [:]
    }

    static func dayString(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Eén gebeurtenis kan via meerdere wegen binnenkomen (route, klik, navigatie);
    /// tellingen binnen 1,5 seconde na de vorige tellen daarom niet mee.
    func record(_ kind: StopKind, now: Date = Date()) {
        guard now.timeIntervalSince(lastRecorded) > 1.5 else { return }
        lastRecorded = now
        let day = Self.dayString(now)
        perDay[day, default: 0] += 1
        perKind[kind.rawValue, default: 0] += 1
        trim(now: now)
        save()
    }

    func reset() {
        perDay = [:]
        perKind = [:]
        save()
    }

    var total: Int { perKind.values.reduce(0, +) }
    var today: Int { perDay[Self.dayString(Date())] ?? 0 }

    func lastDays(_ n: Int) -> [DayCount] {
        let calendar = Calendar.current
        let today = Date()
        return (0..<n).reversed().compactMap { offset -> DayCount? in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let key = Self.dayString(date)
            return DayCount(id: key,
                            label: date.formatted(.dateTime.weekday(.abbreviated)),
                            name: date.formatted(.dateTime.weekday(.wide)),
                            count: perDay[key] ?? 0)
        }
    }

    var weekTotal: Int { lastDays(7).reduce(0) { $0 + $1.count } }

    private func trim(now: Date) {
        guard perDay.count > 120,
              let cutoff = Calendar.current.date(byAdding: .day, value: -90, to: now) else { return }
        let limit = Self.dayString(cutoff)
        perDay = perDay.filter { $0.key >= limit }
    }

    private func save() {
        let defaults = UserDefaults.standard
        defaults.set(perDay, forKey: Self.dayKey)
        defaults.set(perKind, forKey: Self.kindKey)
    }
}

/// Meet hoe lang Zerophone per dag open staat (app actief op de voorgrond). Een meting, geen
/// schatting. Alles blijft op het toestel (UserDefaults).
@MainActor
final class UsageStore: ObservableObject {
    static let shared = UsageStore()

    @Published private(set) var secondsPerDay: [String: Double]

    private static let key = "zerophone.usage.secondsPerDay"
    private var startedAt: Date?

    private init() {
        secondsPerDay = UserDefaults.standard.dictionary(forKey: Self.key) as? [String: Double] ?? [:]
    }

    func begin(now: Date = Date()) {
        if startedAt == nil { startedAt = now }
    }

    func end(now: Date = Date()) {
        guard let start = startedAt else { return }
        startedAt = nil
        let seconds = now.timeIntervalSince(start)
        // Een sessie van meer dan zes uur is een klok die verzet is, geen gebruik.
        guard seconds > 0, seconds < 6 * 3600 else { return }
        secondsPerDay[StatsStore.dayString(now), default: 0] += seconds
        if secondsPerDay.count > 120,
           let cutoff = Calendar.current.date(byAdding: .day, value: -90, to: now) {
            let limit = StatsStore.dayString(cutoff)
            secondsPerDay = secondsPerDay.filter { $0.key >= limit }
        }
        UserDefaults.standard.set(secondsPerDay, forKey: Self.key)
    }

    func reset() {
        secondsPerDay = [:]
        UserDefaults.standard.removeObject(forKey: Self.key)
        if startedAt != nil { startedAt = Date() }
    }

    /// Minuten vandaag, inclusief de sessie die nu loopt.
    func todayMinutes(now: Date = Date()) -> Int {
        var seconds = secondsPerDay[StatsStore.dayString(now)] ?? 0
        if let start = startedAt { seconds += max(0, now.timeIntervalSince(start)) }
        return Int(seconds / 60)
    }

    /// Gemiddeld aantal minuten per dag over de laatste zeven dagen, vandaag meegeteld. In de
    /// eerste week tellen alleen de dagen sinds het eerste gebruik.
    func weekAverageMinutes(now: Date = Date()) -> Int {
        Self.averageMinutes(secondsPerDay, running: startedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0, now: now)
    }

    static func averageMinutes(_ secondsPerDay: [String: Double], running: Double, now: Date) -> Int {
        let first = secondsPerDay.keys.min() ?? StatsStore.dayString(now)
        var days = 1
        var seconds = running
        for offset in 0..<7 {
            guard let date = Calendar.current.date(byAdding: .day, value: -offset, to: now) else { continue }
            let day = StatsStore.dayString(date)
            seconds += secondsPerDay[day] ?? 0
            if day >= first { days = max(days, offset + 1) }
        }
        return Int(seconds / 60 / Double(days))
    }
}

/// Meet de snelheid, zodat "het voelt traag" een getal wordt: hoe lang het na de start duurt
/// voordat Instagram echt in beeld staat, hoe vaak de hele site opnieuw laadt (elke keer
/// een paar seconden wachten) en hoe vaak iOS het webproces stopte terwijl de app op de
/// achtergrond stond. Alles blijft op het toestel (UserDefaults).
@MainActor
final class SpeedStore: ObservableObject {
    static let shared = SpeedStore()
    /// Moment van de start van de app; wordt in ZerophoneApp gezet bij het eerste venster.
    static var launchedAt = Date()

    @Published private(set) var lastStartSeconds: Double?
    /// Tijd tot het eerste antwoord van Instagram binnen was. De rest van de start is de site zelf
    /// die opstart. Zo is te zien of het net of de site de tijd kost.
    @Published private(set) var firstCommitSeconds: Double?
    @Published private(set) var recentStarts: [Double]
    @Published private(set) var fullLoadsPerDay: [String: Int]
    @Published private(set) var restartsPerDay: [String: Int]

    private static let startsKey = "zerophone.speed.starts"
    private static let loadsKey = "zerophone.speed.fullLoadsPerDay"
    private static let restartsKey = "zerophone.speed.restartsPerDay"

    private init() {
        let d = UserDefaults.standard
        recentStarts = d.array(forKey: Self.startsKey) as? [Double] ?? []
        fullLoadsPerDay = d.dictionary(forKey: Self.loadsKey) as? [String: Int] ?? [:]
        restartsPerDay = d.dictionary(forKey: Self.restartsKey) as? [String: Int] ?? [:]
    }

    /// Eén keer per start van de app: Instagram staat in beeld.
    func recordStartReady(now: Date = Date()) {
        let seconds = now.timeIntervalSince(Self.launchedAt)
        guard seconds > 0, seconds < 120 else { return }
        lastStartSeconds = seconds
        recentStarts = Array((recentStarts + [seconds]).suffix(10))
        UserDefaults.standard.set(recentStarts, forKey: Self.startsKey)
    }

    /// Alleen de eerste pagina na de start telt.
    func recordFirstCommit(now: Date = Date()) {
        guard firstCommitSeconds == nil, lastStartSeconds == nil else { return }
        let seconds = now.timeIntervalSince(Self.launchedAt)
        guard seconds > 0, seconds < 120 else { return }
        firstCommitSeconds = seconds
    }

    func recordFullLoad(now: Date = Date()) {
        bump(&fullLoadsPerDay, key: Self.loadsKey, now: now)
    }

    func recordRestart(now: Date = Date()) {
        bump(&restartsPerDay, key: Self.restartsKey, now: now)
    }

    /// "1,4 s" of "1.4 s", naar de taal en regio van de iPhone.
    nonisolated static func text(_ seconds: Double) -> String {
        String(localized: "\(seconds.formatted(.number.precision(.fractionLength(1)))) s")
    }

    var medianStartSeconds: Double? {
        guard !recentStarts.isEmpty else { return nil }
        let sorted = recentStarts.sorted()
        return sorted[sorted.count / 2]
    }

    func fullLoadsToday(now: Date = Date()) -> Int { fullLoadsPerDay[StatsStore.dayString(now)] ?? 0 }
    func restartsToday(now: Date = Date()) -> Int { restartsPerDay[StatsStore.dayString(now)] ?? 0 }

    private func bump(_ dict: inout [String: Int], key: String, now: Date) {
        let day = StatsStore.dayString(now)
        dict[day, default: 0] += 1
        if dict.count > 30 { dict = dict.filter { $0.key >= Self.cutoffDay(now) } }
        UserDefaults.standard.set(dict, forKey: key)
    }

    private static func cutoffDay(_ now: Date) -> String {
        StatsStore.dayString(Calendar.current.date(byAdding: .day, value: -14, to: now) ?? now)
    }
}

/// Wat de zelfcontrole in filter.js (onderdeel 7) in de gaten houdt. Volgorde is belangrijk: de
/// eerste die stuk is, bepaalt de uitleg in de tab Zerophone.
enum HealthArea: String, CaseIterable {
    case script, language, swipe, feed, suggested, profile, cover, search, video

    var label: String {
        switch self {
        case .script: return String(localized: "Filter draait")
        case .language: return String(localized: "Taal van Instagram")
        case .swipe: return String(localized: "Reels op een ander adres")
        case .feed: return String(localized: "Posts in de feed")
        case .suggested: return String(localized: "Voorgestelde posts")
        case .profile: return String(localized: "Volg je dit account")
        case .cover: return String(localized: "Afgeschermde profielen")
        case .search: return String(localized: "Zoeken zonder raster")
        case .video: return String(localized: "Doorswipen")
        }
    }

    /// Wat je ervan merkt.
    var problem: String {
        switch self {
        case .script: return String(localized: "Een deel van het filter werkt niet. Er kunnen dingen door komen die je had uitgezet.")
        case .language: return String(localized: "Instagram staat in een taal die Zerophone niet kent. Zet Instagram op Nederlands of Engels, dan werkt het filter weer.")
        case .swipe: return String(localized: "Reels lijken op een nieuwe plek te staan, waar Zerophone ze nog niet tegenhoudt.")
        case .feed: return String(localized: "Zerophone herkent de posts in je feed niet goed meer. Er kunnen voorgestelde posts tussen staan.")
        case .suggested: return String(localized: "Zerophone herkent voorgestelde posts niet goed meer. Je kunt ze in je feed tegenkomen.")
        case .profile: return String(localized: "Zerophone ziet op profielen niet goed meer wie je volgt. Accounts die je niet volgt kunnen open staan.")
        case .cover: return String(localized: "Op profielen die je niet volgt, komen toch foto's in beeld.")
        case .search: return String(localized: "Bij het zoeken komen toch foto's uit Verkennen in beeld.")
        case .video: return String(localized: "Zerophone houdt doorswipen in een reel misschien niet meer tegen.")
        }
    }

    /// De schakelaar waar dit onderdeel bij hoort. Staat die uit, dan valt er niets te melden.
    var section: FilterSection? {
        switch self {
        case .swipe, .video: return .blockReels
        case .feed, .suggested: return .blockSuggested
        case .search: return .blockExplore
        case .script, .language, .profile, .cover: return nil
        }
    }

    /// Zoveel keer achter elkaar mis: dan is het stuk. Eén keer kan een vreemde pagina zijn.
    var brokenAfter: Int {
        switch self {
        case .script, .language, .swipe: return 2
        default: return 3
        }
    }
}

enum HealthResult: String {
    case ok, fail
    /// Genoeg gezien, maar niets te filteren. Gewoon als je veel mensen volgt; verdacht als er tot
    /// nu toe bijna altijd iets te filteren was.
    case quiet
}

enum HealthState: Equatable {
    case unknown, working, suspect, broken

    var label: String {
        switch self {
        case .unknown: return String(localized: "nog niet gecontroleerd")
        case .working: return String(localized: "werkt")
        case .suspect: return String(localized: "misschien stuk")
        case .broken: return String(localized: "werkt niet")
        }
    }
}

/// Zelfcontrole van het filter. Verandert Instagram zijn pagina's, dan laat het filter stil alles
/// door; hier wordt dat zichtbaar. Onthoudt per onderdeel alleen of het de laatste keren lukte, en
/// wanneer. Alles blijft op het toestel (UserDefaults).
@MainActor
final class HealthStore: ObservableObject {
    static let shared = HealthStore()

    struct Entry: Codable, Equatable {
        let result: String
        let at: Date
    }

    /// Zoveel keer moet er ooit iets te filteren zijn geweest, voordat "niets gezien" iets zegt.
    static let baselineNeeded = 5
    /// En zoveel keer achter elkaar niets gezien is dan verdacht.
    static let quietLimit = 8
    /// Oudere oordelen tellen niet meer mee.
    static let maxAge: TimeInterval = 14 * 24 * 3600

    private struct Saved: Codable {
        var entries: [String: [Entry]] = [:]
        /// Hoe vaak het onderdeel ooit werkte, ook in eerdere versies van de app.
        var worked: [String: Int] = [:]
        /// Versie van app en regels waar de oordelen bij horen.
        var version = ""
        /// Weggetikt tot de volgende versie.
        var dismissed: [String] = []
    }

    @Published private var saved: Saved
    private let defaults: UserDefaults
    private let isOn: @MainActor (FilterSection) -> Bool
    private static let key = "zerophone.health.v2"

    init(defaults: UserDefaults = .standard, version: String? = nil,
         isOn: (@MainActor (FilterSection) -> Bool)? = nil) {
        self.defaults = defaults
        self.isOn = isOn ?? { ZerophoneSettings.shared.isOn($0) }
        saved = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
        defaults.removeObject(forKey: "zerophone.health.recent")   // oude vorm, tot en met build 16
        // Een nieuwe versie kan het probleem hebben opgelost: opnieuw beginnen met oordelen.
        let current = version ?? Self.currentVersion
        if saved.version != current {
            saved.version = current
            startOver()
        }
    }

    private static var currentVersion: String {
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(build)/\(RulesStore.shared.rules.version)"
    }

    /// Geeft `true` als dit onderdeel hiermee net stuk is gegaan en dat nog niet was weggetikt.
    @discardableResult
    func record(_ area: HealthArea, _ result: HealthResult, now: Date = Date()) -> Bool {
        let before = needsAttention(area, now: now)
        let entries = (saved.entries[area.rawValue] ?? []) + [Entry(result: result.rawValue, at: now)]
        saved.entries[area.rawValue] = Array(entries.suffix(20))
        if result == .ok {
            saved.worked[area.rawValue, default: 0] += 1
            saved.dismissed.removeAll { $0 == area.rawValue }   // gaat het later weer stuk, dan opnieuw melden
        }
        save()
        return !before && needsAttention(area, now: now)
    }

    func results(_ area: HealthArea, now: Date = Date()) -> [HealthResult] {
        (saved.entries[area.rawValue] ?? [])
            .filter { abs(now.timeIntervalSince($0.at)) < Self.maxAge }
            .compactMap { HealthResult(rawValue: $0.result) }
    }

    func state(_ area: HealthArea, now: Date = Date()) -> HealthState {
        let results = results(area, now: now)
        guard let last = results.last else { return .unknown }
        let sinceWorking = results.reversed().prefix { $0 != .ok }
        if sinceWorking.filter({ $0 == .fail }).count >= area.brokenAfter { return .broken }
        if sinceWorking.count >= Self.quietLimit, (saved.worked[area.rawValue] ?? 0) >= Self.baselineNeeded { return .suspect }
        // Eén misser na een lange tijd goed is nog geen oordeel waard; alleen missers wel "onbekend".
        return results.contains(.ok) || last == .quiet ? .working : .unknown
    }

    /// Laatste moment waarop er iets te oordelen viel. Blijft dit leeg, dan zegt "geen melding" niets.
    var lastChecked: Date? {
        HealthArea.allCases.filter { $0 != .script }
            .compactMap { saved.entries[$0.rawValue]?.last?.at }
            .max()
    }

    /// Het belangrijkste onderdeel dat aandacht vraagt.
    var warning: HealthArea? {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "zerophone.testHealth") { return .suggested }   // schermafdruk in de UI-test
        #endif
        return HealthArea.allCases.first { needsAttention($0) }
    }

    func isActive(_ area: HealthArea) -> Bool {
        guard let section = area.section else { return true }
        return isOn(section)
    }

    private func needsAttention(_ area: HealthArea, now: Date = Date()) -> Bool {
        guard isActive(area) else { return false }
        let state = state(area, now: now)
        return (state == .broken || state == .suspect) && !saved.dismissed.contains(area.rawValue)
    }

    /// "Verberg": alles wat nu stuk is niet meer melden, tot het weer werkte of tot een nieuwe versie.
    func dismissWarnings() {
        saved.dismissed += HealthArea.allCases.filter { needsAttention($0) }.map(\.rawValue)
        save()
    }

    /// Bij een nieuwe versie: oude oordelen zeggen dan niets meer.
    func startOver() {
        saved.entries = [:]
        saved.dismissed = []
        save()
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(saved), forKey: Self.key)
    }

    /// Tekst voor "Deel controle": versie, toestel en aantallen. Geen namen of inhoud.
    func report(page: String) -> String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let areas = HealthArea.allCases.map { area in
            let words: [HealthResult: String] = [.ok: String(localized: "ja"), .fail: String(localized: "nee"), .quiet: String(localized: "niets")]
            let results = results(area).compactMap { words[$0] }.joined(separator: " ")
            return "\(area.label): \(state(area).label) [\(results)]"
        }
        let speed = SpeedStore.shared
        let start = speed.medianStartSeconds.map(SpeedStore.text) ?? String(localized: "geen")
        let commit = speed.firstCommitSeconds.map(SpeedStore.text) ?? "?"
        let ready = speed.lastStartSeconds.map(SpeedStore.text) ?? "?"
        let system = ProcessInfo.processInfo.operatingSystemVersion
        return ([String(localized: "Zerophone \(version) (\(build)), iOS \(system.majorVersion).\(system.minorVersion), regels \(RulesStore.shared.rules.version)")]
            + areas
            + [String(localized: "Start (mediaan): \(start)"),
               String(localized: "Laatste start: antwoord na \(commit), klaar na \(ready)"),
               String(localized: "Hele pagina geladen vandaag: \(speed.fullLoadsToday())"),
               String(localized: "Herstart vandaag: \(speed.restartsToday())"),
               "", String(localized: "Laatste pagina"), page]).joined(separator: "\n")
    }
}
