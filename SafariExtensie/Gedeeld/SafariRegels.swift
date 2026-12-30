import Foundation

/// De regels die nu gelden, als tekst voor de extensie. Leest dezelfde opslag als de instellingen in de
/// app en schrijft nooit: de app blijft de enige die iets verandert.
enum SafariRegels {
    static func configJSON(storage: StateStorage = StateStorage(), now: Date = Date(),
                           bundle: Bundle = .main) -> String? {
        let loaded = storage.load()
        // Niet te lezen (toestel nog niet ontgrendeld): geen antwoord, de extensie houdt de laatste stand.
        guard loaded.trust == .sure,
              let url = bundle.url(forResource: "rules", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let base = try? JSONDecoder().decode(FilterRules.self, from: data).rules(for: .instagram)
        else { return nil }

        var state = loaded.state
        // Een tijdelijke opening die voorbij is, telt niet meer, ook als de app sindsdien niet open was.
        for section in FilterSection.allCases {
            if let until = state.openUntil[section.rawValue], until <= now.timeIntervalSince1970 {
                state.setValue(section, true)
            }
        }
        let sections = SectionSettings(blockReels: state.blockReels, blockExplore: state.blockExplore,
                                       blockSuggested: state.blockSuggested, blockStories: state.blockStories,
                                       messagesOnly: state.messagesOnly)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let out = try? encoder.encode(base.applying(sections)) else { return nil }
        return String(data: out, encoding: .utf8)
    }
}
