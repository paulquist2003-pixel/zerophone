import Foundation

/// Verberg het dichtstbijzijnde element dat past op `hideClosest` zodra een
/// tekstknooppunt exact gelijk is aan een van `texts` (bijv. "Suggested for you").
struct TextRule: Codable, Hashable {
    let texts: [String]
    let hideClosest: String
}

/// Videobewaking (filter.js): in een reelviewer mag één video, doorswipen niet.
/// Alleen doorgegeven aan JS; Swift gebruikt deze velden zelf niet.
struct VideoGuard: Codable, Hashable {
    /// Regex's voor pagina's die één losse video zijn (kleine letters, afsluitende "/").
    let pagePatterns: [String]
    /// Padvoorvoegsels waar video's in een viewer-overlay openen (bijv. "/direct/").
    let overlayPathPrefixes: [String]
    /// Padvoorvoegsels waar de bewaking uit staat (bijv. "/stories/").
    let exemptPathPrefixes: [String]
}

/// Feedfilter (filter.js): op de hoofdfeed wordt elke post verborgen waarvan de kop een
/// Volgen-knop heeft. Zo'n post komt van een account dat je niet volgt, dus is voorgesteld of
/// aanbevolen, ook als er geen label boven staat. Alleen doorgegeven aan JS.
struct FeedFilter: Codable, Hashable {
    /// Paden (kleine letters, afsluitende "/") die als hoofdfeed gelden.
    let feedPaths: [String]
    /// Selector voor één post in de feed.
    let postSelector: String
    /// Knopteksten die betekenen "je volgt dit account niet".
    let followTexts: [String]
    /// Zoveel verborgen posts achter elkaar onderaan de feed betekent: de posts van gevolgde
    /// accounts zijn op. De feed stopt dan met een eindkaart. Ontbreekt dit, dan stopt hij niet.
    let endAfterHidden: Int?
    /// Tekst op de eindkaart.
    let endText: String?
}

/// Volgpoort (filter.js): op profielen en posts van accounts die je niet volgt
/// wordt de content verborgen. Alleen doorgegeven aan JS.
struct FollowGate: Codable, Hashable {
    /// Regex's voor profiel- en postpagina's waarop de poort geldt.
    let pathPatterns: [String]
    let exemptPathPrefixes: [String]
    /// Knopteksten die betekenen "je volgt dit account niet".
    let followTexts: [String]
    /// Knopteksten die betekenen "je volgt dit account (of bent het zelf)".
    let followedTexts: [String]
    /// Selector die alleen op je eigen profiel voorkomt.
    let selfSelector: String?
    let hidePostLinks: [String]
    let hideAlways: [String]
    /// Uitleg die op de pagina blijft staan bij een account dat je niet volgt.
    let message: String
}

/// Zoeken zonder herladen (filter.js): tikt de gebruiker op Verkennen, dan wisselt de site zelf van
/// pagina, zonder heel Instagram opnieuw te laden. Het raster blijft onzichtbaar en alleen het
/// zoekveld is te gebruiken. Een volledige lading van dit pad volgt nog steeds `redirects`.
struct SearchInPlace: Codable, Hashable {
    /// Pad (kleine letters, afsluitende "/") dat de site zelf mag openen; staat ook in `redirects`.
    let path: String
    /// Staat dit na een paar seconden niet in de pagina, dan gaat de app alsnog naar `redirects`.
    let inputSelector: String
    /// Wat op dit pad onzichtbaar blijft.
    let coverSelectors: [String]
    /// Uitzondering daarop: profielfoto's bij zoekresultaten. Moet specifieker zijn dan de dekking.
    let showSelectors: [String]
}

/// Vriendenregel (friends.js): hoe een post, een story en een gebruikersnaam te herkennen zijn.
/// De lijst zelf staat hier niet in, die komt uit `FriendsStore`. Alleen doorgegeven aan JS.
struct FriendRule: Codable, Hashable {
    /// Eerste padstukken die geen gebruikersnaam zijn, zoals "explore".
    let reservedNames: [String]
    /// Onderdelen van de storybalk op de hoofdfeed.
    let storyItemSelector: String
    /// Regex's die de gebruikersnaam uit het label van zo'n onderdeel halen.
    let storyLabelPatterns: [String]
    /// Zoveel posts op rij die niet van vrienden zijn: de feed stopt.
    let endAfterHidden: Int
    /// Tekst op de eindkaart in dat geval, en als alleen voorgestelde posts over zijn.
    let endText: String
    let doneText: String
}

/// Regels per platform. Paden worden genormaliseerd naar kleine letters met een
/// afsluitende "/", dus "/reels" en "/Reels/" worden allebei "/reels/".
struct PlatformRules: Codable {
    /// Hosts die in de app mogen openen; andere links gaan naar Safari.
    let allowedHostSuffixes: [String]
    /// Hosts uit de lijst hierboven die alleen voor bepaalde paden in de app mogen openen
    /// (host -> padvoorvoegsels in kleine letters). Bedoeld voor inloggen via facebook.com;
    /// andere pagina's van zo'n host gaan naar Safari.
    let hostPathAllow: [String: [String]]?
    /// Uitzonderingen op de blokkades hieronder (bijv. zoeken binnen /explore/).
    let allowedPathPrefixes: [String]
    /// Pad -> pad waar je in plaats daarvan heen gaat.
    let redirects: [String: String]
    let blockedExactPaths: [String]
    let blockedPathPrefixes: [String]
    /// Regex voor een "losse video" (een gedeelde reel of Spotlight). Eén openen mag,
    /// van de ene naar de volgende swipen niet.
    let singleViewPathPattern: String?
    let hideSelectors: [String]
    let textRules: [TextRule]
    let feedFilter: FeedFilter?
    let videoGuard: VideoGuard?
    let followGate: FollowGate?
    var searchInPlace: SearchInPlace?
    var friendRule: FriendRule?

    static func normalized(_ path: String) -> String {
        let p = path.isEmpty ? "/" : path.lowercased()
        return p.hasSuffix("/") ? p : p + "/"
    }

    func redirect(for path: String) -> String? {
        redirects[Self.normalized(path)]
    }

    /// Opent de site dit pad zelf, met een onzichtbaar raster?
    func opensInPlace(path: String) -> Bool {
        searchInPlace?.path == Self.normalized(path)
    }

    func isBlocked(path: String) -> Bool {
        let p = Self.normalized(path)
        if allowedPathPrefixes.contains(where: { p.hasPrefix($0) }) { return false }
        if blockedExactPaths.contains(p) { return true }
        return blockedPathPrefixes.contains { p.hasPrefix($0) }
    }

    func isSingleView(path: String) -> Bool {
        guard let pattern = singleViewPathPattern else { return false }
        return path.range(of: pattern, options: .regularExpression) != nil
    }

    func isAllowedHost(_ host: String?) -> Bool {
        guard let host = host?.lowercased() else { return false }
        return allowedHostSuffixes.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// Mag dit pad op deze host in de app openen? Alleen hosts in `hostPathAllow` zijn beperkt.
    func isAllowedPath(host: String?, path: String) -> Bool {
        guard let host = host?.lowercased(), let restricted = hostPathAllow else { return true }
        // Facebook zet soms een versie voor het pad: /v21.0/dialog/oauth.
        let p = path.lowercased().replacingOccurrences(of: "^/v[0-9]+\\.[0-9]+(?=/)", with: "", options: .regularExpression)
        for (suffix, prefixes) in restricted where host == suffix || host.hasSuffix("." + suffix) {
            return prefixes.contains { Self.path(p, isIn: $0) }
        }
        return true
    }

    /// "/login" past op /login, /login/... en /login.php, niet op een pagina die /loginfeest heet.
    private static func path(_ p: String, isIn prefix: String) -> Bool {
        if prefix.hasSuffix("/") { return p.hasPrefix(prefix) }
        return p == prefix || p.hasPrefix(prefix + "/") || p.hasPrefix(prefix + ".php")
    }
}

extension PlatformRules {
    /// Past de instellingen van de gebruiker toe op de meegeleverde regels (alleen Instagram).
    /// Strenger zetten haalt niets weg; een onderdeel toestaan haalt de bijbehorende regels weg.
    func applying(_ s: SectionSettings) -> PlatformRules {
        var blocked = blockedPathPrefixes
        var redirects = self.redirects
        var hide = hideSelectors
        var texts = textRules
        var feed = feedFilter
        var guardConfig = videoGuard
        var single = singleViewPathPattern

        if !s.blockReels {
            blocked.removeAll { $0 == "/reels/" }
            hide.removeAll { $0.contains("/reels/") }
            guardConfig = nil
            single = nil
        }
        if !s.blockExplore {
            blocked.removeAll { $0 == "/explore/" }
            redirects = redirects.filter { !$0.key.hasPrefix("/explore/") }
            hide.removeAll { $0.contains("/explore/") }
        }
        if !s.blockSuggested {
            texts = []
            if !s.friendsOnly { feed = nil }   // de vriendenregel heeft het feedfilter nodig
        }
        if s.blockStories {
            blocked.append("/stories/")
        }
        if s.messagesOnly {
            redirects["/"] = "/direct/inbox/"
        }

        return PlatformRules(allowedHostSuffixes: allowedHostSuffixes,
                             hostPathAllow: hostPathAllow,
                             allowedPathPrefixes: allowedPathPrefixes,
                             redirects: redirects,
                             blockedExactPaths: blockedExactPaths,
                             blockedPathPrefixes: blocked,
                             singleViewPathPattern: single,
                             hideSelectors: hide,
                             textRules: texts,
                             feedFilter: feed,
                             videoGuard: guardConfig,
                             followGate: followGate,
                             searchInPlace: s.blockExplore ? searchInPlace : nil,
                             friendRule: friendRule)
    }
}

struct FilterRules: Codable {
    let version: Int
    let platforms: [String: PlatformRules]

    func rules(for platform: Platform) -> PlatformRules? {
        platforms[platform.rawValue]
    }
}

/// Laadt de filterregels: eerst een gecachte versie van de server (als die nieuwer
/// is), anders de meegeleverde rules.json. Zo kun je kapotte selectors repareren
/// zonder een nieuwe app-versie te bouwen.
@MainActor
final class RulesStore: ObservableObject {
    static let shared = RulesStore()

    /// Zet hier later een URL naar een gehoste rules.json (bijv. een GitHub raw-link).
    /// Verhoog dan "version" in dat bestand bij elke wijziging.
    static let remoteURL: URL? = nil

    @Published private(set) var rules: FilterRules

    private init() {
        let bundled = Self.loadBundled()
        if let cached = Self.loadCached(), cached.version > bundled.version {
            rules = cached
        } else {
            rules = bundled
        }
    }

    private static var cacheURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("rules.json")
    }

    private static func loadBundled() -> FilterRules {
        guard let url = Bundle.main.url(forResource: "rules", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let rules = try? JSONDecoder().decode(FilterRules.self, from: data) else {
            fatalError("rules.json ontbreekt of is ongeldig")
        }
        return rules
    }

    private static func loadCached() -> FilterRules? {
        guard let data = try? Data(contentsOf: cacheURL) else { return nil }
        return try? JSONDecoder().decode(FilterRules.self, from: data)
    }

    func refresh() async {
        guard let url = Self.remoteURL else { return }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let fresh = try JSONDecoder().decode(FilterRules.self, from: data)
            guard fresh.version > rules.version else { return }
            try FileManager.default.createDirectory(
                at: Self.cacheURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: Self.cacheURL)
            rules = fresh
        } catch {
            print("Regels verversen mislukt: \(error)")
        }
    }
}
