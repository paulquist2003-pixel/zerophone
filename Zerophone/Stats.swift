import Foundation

/// Waarom Zerophone iets tegenhield.
enum StopKind: String, CaseIterable {
    case reels, explore, swipe, feedEnd, other

    var label: String {
        switch self {
        case .reels: return "Reels"
        case .explore: return "Verkennen"
        case .swipe: return "Doorswipen"
        case .feedEnd: return "Einde van de feed"
        case .other: return "Overig (stories, enz.)"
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

/// De onderdelen van Instagram die het filter moet kunnen herkennen.
enum HealthArea: String, CaseIterable {
    case feed, profile

    var label: String {
        switch self {
        case .feed: return "Hoofdfeed"
        case .profile: return "Profielen en posts"
        }
    }
}

enum HealthState: Equatable {
    case unknown, working, broken

    var label: String {
        switch self {
        case .unknown: return "nog niet gecontroleerd"
        case .working: return "werkt"
        case .broken: return "herkent niets meer"
        }
    }
}

/// Zelfcontrole van het filter. Verandert Instagram zijn pagina's, dan laat het filter stil alles
/// door; hier wordt dat zichtbaar. Onthoudt per onderdeel alleen of het de laatste keren lukte.
/// Alles blijft op het toestel (UserDefaults).
@MainActor
final class HealthStore: ObservableObject {
    static let shared = HealthStore()

    /// Zoveel keer achter elkaar niets herkend: het filter is stuk. Eén keer kan een foutpagina zijn.
    static let brokenAfter = 3

    @Published private(set) var recent: [String: [Bool]]
    private let defaults: UserDefaults
    private static let key = "zerophone.health.recent"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        recent = defaults.dictionary(forKey: Self.key) as? [String: [Bool]] ?? [:]
    }

    func record(_ area: HealthArea, ok: Bool) {
        recent[area.rawValue] = Array(((recent[area.rawValue] ?? []) + [ok]).suffix(10))
        defaults.set(recent, forKey: Self.key)
    }

    func state(_ area: HealthArea) -> HealthState {
        let results = recent[area.rawValue] ?? []
        guard !results.isEmpty else { return .unknown }
        let last = results.suffix(Self.brokenAfter)
        if last.count == Self.brokenAfter && !last.contains(true) { return .broken }
        return results.contains(true) ? .working : .unknown
    }

    var anyBroken: Bool { HealthArea.allCases.contains { state($0) == .broken } }

    /// Tekst voor "Deel controle": versie, toestel en aantallen. Geen namen of inhoud.
    func report(page: String) -> String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let areas = HealthArea.allCases.map { area in
            let results = (recent[area.rawValue] ?? []).map { $0 ? "ja" : "nee" }.joined(separator: " ")
            return "\(area.label): \(state(area).label) [\(results)]"
        }
        let speed = SpeedStore.shared
        let start = speed.medianStartSeconds.map { String(format: "%.1f s", $0) } ?? "geen"
        let commit = speed.firstCommitSeconds.map { String(format: "%.1f s", $0) } ?? "?"
        let ready = speed.lastStartSeconds.map { String(format: "%.1f s", $0) } ?? "?"
        return (["Zerophone \(version) (\(build)), iOS \(ProcessInfo.processInfo.operatingSystemVersion.majorVersion).\(ProcessInfo.processInfo.operatingSystemVersion.minorVersion)"]
            + areas
            + ["Start (mediaan): \(start)",
               "Laatste start: antwoord na \(commit), klaar na \(ready)",
               "Hele pagina geladen vandaag: \(speed.fullLoadsToday())",
               "Herstart vandaag: \(speed.restartsToday())",
               "", "Laatste pagina", page]).joined(separator: "\n")
    }
}
