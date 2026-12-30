import UserNotifications
import XCTest
@testable import Zerophone

@MainActor
final class SettingsTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func after(hours: Double) -> Date { t0.addingTimeInterval(hours * 3600) }

    func testOpenzettenWachtOpDeBedenktijd() {
        let s = ZerophoneSettings(testState: StoredState())
        s.set(.blockReels, false, now: t0)
        XCTAssertTrue(s.isOn(.blockReels))
        XCTAssertEqual(s.pendingDate(.blockReels), after(hours: 48))
        s.applyDue(now: after(hours: 47.9))
        XCTAssertTrue(s.isOn(.blockReels))
        XCTAssertNil(s.question(now: after(hours: 47.9)))
        let before = s.revision
        s.applyDue(now: after(hours: 48))
        XCTAssertTrue(s.isOn(.blockReels), "niets gaat vanzelf open")
        XCTAssertEqual(s.question(now: after(hours: 48)), .blockReels)
        s.answer(.blockReels, .keepOpen, now: after(hours: 48))
        XCTAssertFalse(s.isOn(.blockReels))
        XCTAssertNil(s.pendingDate(.blockReels))
        XCTAssertNil(s.openUntil(.blockReels))
        XCTAssertEqual(s.revision, before + 1)
    }

    func testAntwoordKanNietVoorDeBedenktijdOmIs() {
        let s = ZerophoneSettings(testState: StoredState())
        s.answer(.blockReels, .keepOpen, now: t0)
        s.set(.blockReels, false, now: t0)
        s.answer(.blockReels, .quarter, now: after(hours: 47))
        XCTAssertTrue(s.isOn(.blockReels))
        XCTAssertNotNil(s.pendingDate(.blockReels))
    }

    func testZonderAntwoordOfMetNeeBlijftHetDicht() {
        let s = ZerophoneSettings(testState: StoredState())
        s.set(.blockReels, false, now: t0)
        s.set(.blockExplore, false, now: t0)
        s.answer(.blockReels, .keepClosed, now: after(hours: 49))
        XCTAssertTrue(s.isOn(.blockReels))
        XCTAssertEqual(s.question(now: after(hours: 49)), .blockExplore)
        XCTAssertNil(s.question(now: after(hours: 72)))
        s.applyDue(now: after(hours: 72))
        XCTAssertTrue(s.isOn(.blockExplore))
        XCTAssertNil(s.pendingDate(.blockExplore))
        XCTAssertEqual(s.revision, 0)
    }

    func testKwartierGaatVanzelfDicht() {
        let s = ZerophoneSettings(testState: StoredState())
        s.set(.blockReels, false, now: t0)
        let start = after(hours: 50)
        s.answer(.blockReels, .quarter, now: start)
        XCTAssertFalse(s.isOn(.blockReels))
        XCTAssertEqual(s.nextDue(after: start), start.addingTimeInterval(900))
        s.applyDue(now: start.addingTimeInterval(899))
        XCTAssertFalse(s.isOn(.blockReels))
        s.applyDue(now: start.addingTimeInterval(900))
        XCTAssertTrue(s.isOn(.blockReels))
        XCTAssertTrue(s.lastChangeByClock)
        XCTAssertNil(s.nextDue(after: start.addingTimeInterval(900)))
    }

    func testVandaagLooptTotMiddernacht() {
        let s = ZerophoneSettings(testState: StoredState())
        s.set(.blockReels, false, now: t0)
        let start = after(hours: 50)
        s.answer(.blockReels, .today, now: start)
        let until = s.openUntil(.blockReels)!
        XCTAssertGreaterThan(until, start)
        XCTAssertEqual(until, Calendar.current.startOfDay(for: until))
        XCTAssertLessThanOrEqual(until.timeIntervalSince(start), 25 * 3600)
    }

    /// Anders maak je van een kwartier met twee tikken een blijvende opening.
    func testTijdelijkOpenEerderSluitenGeeftGeenTerugdraaitijd() {
        let s = ZerophoneSettings(testState: StoredState())
        s.set(.blockReels, false, now: t0)
        let start = after(hours: 50)
        s.answer(.blockReels, .quarter, now: start)
        s.set(.blockReels, true, now: start.addingTimeInterval(60))
        XCTAssertNil(s.openUntil(.blockReels))
        s.set(.blockReels, false, now: start.addingTimeInterval(61))
        XCTAssertTrue(s.isOn(.blockReels))
        XCTAssertNotNil(s.pendingDate(.blockReels))
    }

    func testBeginBijBerichten() throws {
        XCTAssertTrue(StoredState().startInMessages)
        let old = try JSONDecoder().decode(StoredState.self, from: Data("{}".utf8))
        XCTAssertFalse(old.startInMessages, "bestaande gebruikers houden de feed")
        let s = ZerophoneSettings(testState: old)
        s.setStartInMessages(true)
        XCTAssertTrue(s.startInMessages)
        XCTAssertEqual(s.revision, 0, "een voorkeur laadt de pagina niet opnieuw")
        let saved = try JSONDecoder().decode(StoredState.self, from: JSONEncoder().encode(s.state))
        XCTAssertEqual(saved, s.state)
    }

    func testTerugNaarBerichtenNietTijdensInloggenOfChatten() {
        func may(_ s: String) -> Bool { WebViewStore.mayLeave(URL(string: s)!) }
        XCTAssertTrue(may("https://www.instagram.com/"))
        XCTAssertTrue(may("https://www.instagram.com/alice/"))
        XCTAssertFalse(may("https://www.instagram.com/direct/t/1/"))
        XCTAssertFalse(may("https://www.instagram.com/accounts/login/"))
        XCTAssertFalse(may("https://m.facebook.com/login.php"))
    }

    /// Uitgelogd bleef de inbox een lege witte pagina (gezien op de simulator, 23-12).
    func testUitgelogdNietNaarDeInbox() {
        XCTAssertEqual(WebViewStore.messagesURL(signedIn: false, messagesOnly: false), Platform.instagram.startURL)
        XCTAssertEqual(WebViewStore.messagesURL(signedIn: false, messagesOnly: true), WebViewStore.loginURL)
        XCTAssertEqual(WebViewStore.messagesURL(signedIn: true, messagesOnly: false), WebViewStore.inboxURL)
        XCTAssertEqual(WebViewStore.messagesURL(signedIn: true, messagesOnly: true), WebViewStore.inboxURL)
        XCTAssertTrue(WebViewStore.needsLogin(path: "/direct/inbox/", signedIn: false))
        XCTAssertFalse(WebViewStore.needsLogin(path: "/direct/inbox/", signedIn: true))
        XCTAssertFalse(WebViewStore.needsLogin(path: "/accounts/login/", signedIn: false))
    }

    func testKijkmomenten() {
        XCTAssertEqual(ReminderStore.cleaned([1200, 750, 750, -1, 1440]), [750, 1200])
        let requests = ReminderStore.requests(for: [1200, 750, 750])
        XCTAssertEqual(requests.map(\.identifier), ["zerophone.reminder.750", "zerophone.reminder.1200"])
        let trigger = requests[0].trigger as? UNCalendarNotificationTrigger
        XCTAssertEqual(trigger?.dateComponents.hour, 12)
        XCTAssertEqual(trigger?.dateComponents.minute, 30)
        XCTAssertEqual(trigger?.repeats, true)
    }

    func testNogEensTikkenVerlengtOfVerkortDeWachttijdNiet() {
        let s = ZerophoneSettings(testState: StoredState())
        s.set(.blockReels, false, now: t0)
        s.set(.blockReels, false, now: after(hours: 5))
        XCTAssertEqual(s.pendingDate(.blockReels), after(hours: 48))
    }

    func testStrengerGaatDirectEnTienMinutenTerug() {
        let s = ZerophoneSettings(testState: StoredState())
        s.set(.blockStories, true, now: t0)
        XCTAssertTrue(s.isOn(.blockStories))
        s.set(.blockStories, false, now: t0.addingTimeInterval(599))
        XCTAssertFalse(s.isOn(.blockStories))
        s.set(.blockStories, true, now: t0)
        s.set(.blockStories, false, now: t0.addingTimeInterval(601))
        XCTAssertTrue(s.isOn(.blockStories))
        XCTAssertNotNil(s.pendingDate(.blockStories))
    }

    func testBedenktijdKorterPasNaDeHuidige() {
        let s = ZerophoneSettings(testState: StoredState())
        s.setDelay(0, now: t0)
        XCTAssertEqual(s.delayHours, 48)
        s.applyDue(now: after(hours: 48))
        XCTAssertEqual(s.delayHours, 0)
        s.setDelay(72, now: t0)
        XCTAssertEqual(s.delayHours, 72)
    }

    func testVergetenPincodeVervaltNaMinstensEenDag() {
        var state = StoredState()
        state.delayHours = 0
        state.pinHash = "x"
        state.pinSalt = "y"
        let s = ZerophoneSettings(testState: state)
        s.requestPinReset(now: t0)
        s.applyDue(now: after(hours: 23.9))
        XCTAssertTrue(s.hasPin)
        s.applyDue(now: after(hours: 24))
        XCTAssertFalse(s.hasPin)
    }

    func testWachttijdNaFoutePincodesLooptOp() {
        var state = StoredState()
        state.pinSalt = "zout"
        state.pinHash = PinStore.hash("1234", salt: "zout")
        let s = ZerophoneSettings(testState: state)
        var now = t0
        func attempt(_ pin: String) -> PinCheck { PinStore.shared.verify(pin, settings: s, now: now) }
        func locked(_ check: PinCheck) -> Int? { if case .locked(let seconds) = check { return seconds } else { return nil } }
        for left in [4, 3, 2, 1] {
            guard case .wrong(let n) = attempt("0000") else { return XCTFail("verwacht: onjuist") }
            XCTAssertEqual(n, left)
        }
        for expected in [60, 300, 900, 3600, 3600] {
            XCTAssertEqual(locked(attempt("0000")), expected)
            now += 1
            XCTAssertEqual(locked(attempt("1234")), expected - 1, "ook de goede code moet wachten")
            now += Double(expected)
        }
        guard case .ok = attempt("1234") else { return XCTFail("verwacht: goed") }
        XCTAssertEqual(s.state.pinFails, 0)
        XCTAssertNil(s.state.pinLockedUntil)
    }

    func testOudeOpslagZonderNieuweVeldenBlijftLeesbaar() throws {
        let state = try JSONDecoder().decode(StoredState.self, from: Data(#"{"blockReels":false}"#.utf8))
        XCTAssertFalse(state.blockReels)
        XCTAssertTrue(state.blockExplore)
        XCTAssertEqual(state.delayHours, 48)
    }
}

@MainActor
final class RulesTests: XCTestCase {
    private var base: PlatformRules { RulesStore.shared.rules.rules(for: .instagram)! }

    func testStandaard() {
        let r = base.applying(SectionSettings())
        XCTAssertTrue(r.isBlocked(path: "/Reels"))
        XCTAssertFalse(r.isBlocked(path: "/direct/inbox/"))
        XCTAssertEqual(r.redirect(for: "/explore"), "/explore/search/")
        XCTAssertTrue(r.opensInPlace(path: "/explore"))
        XCTAssertFalse(r.opensInPlace(path: "/explore/search/"))
        XCTAssertTrue(r.isBlocked(path: "/explore/tags/x/"))
        XCTAssertTrue(r.isSingleView(path: "/reel/Abc_1/"))
        XCTAssertFalse(r.isAllowedHost("evilinstagram.com"))
        XCTAssertFalse(r.isAllowedPath(host: "m.facebook.com", path: "/watch/"))
        for ok in ["/login.php", "/login/", "/login", "/v21.0/dialog/oauth", "/auth_platform/codesubmit/", "/checkpoint/1/"] {
            XCTAssertTrue(r.isAllowedPath(host: "m.facebook.com", path: ok), ok)
        }
        for no in ["/loginfeest/", "/authentiek", "/v1nyl/", "/v21.0/watch/", "/recovery.group"] {
            XCTAssertFalse(r.isAllowedPath(host: "m.facebook.com", path: no), no)
        }
    }

    func testSchakelaars() {
        var s = SectionSettings()
        s.blockReels = false
        s.blockStories = true
        s.messagesOnly = true
        let r = base.applying(s)
        XCTAssertFalse(r.isBlocked(path: "/reels/"))
        XCTAssertNil(r.videoGuard)
        XCTAssertTrue(r.isBlocked(path: "/stories/alice/"))
        XCTAssertEqual(r.redirect(for: "/"), "/direct/inbox/")
    }

    func testGeplakteLink() {
        XCTAssertEqual(WebViewStore.instagramLink(in: "Kijk! https://www.instagram.com/p/AbC/?igsh=1 haha")?.path, "/p/AbC")
        XCTAssertEqual(WebViewStore.instagramLink(in: "instagram.com/alice/")?.scheme, "https")
        XCTAssertNil(WebViewStore.instagramLink(in: "https://evilinstagram.com/p/1"))
        XCTAssertNil(WebViewStore.instagramLink(in: "https://instagram.com@evil.com/p/1"))
        XCTAssertNil(WebViewStore.instagramLink(in: "gewoon tekst"))
    }

    func testGemiddeldeInDeEersteWeek() {
        let now = Date()
        func day(_ ago: Int) -> String {
            StatsStore.dayString(Calendar.current.date(byAdding: .day, value: -ago, to: now)!)
        }
        XCTAssertEqual(UsageStore.averageMinutes([:], running: 600, now: now), 10)
        XCTAssertEqual(UsageStore.averageMinutes([day(0): 600, day(1): 1800], running: 0, now: now), 20)
        XCTAssertEqual(UsageStore.averageMinutes([day(0): 4200, day(30): 9000], running: 0, now: now), 10)
    }

    func testZelfcontrole() {
        let name = "zerophone.tests.health"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let h = HealthStore(defaults: defaults)
        XCTAssertEqual(h.state(.feed), .unknown)
        h.record(.feed, ok: true)
        XCTAssertEqual(h.state(.feed), .working)
        h.record(.feed, ok: false)
        h.record(.feed, ok: false)
        XCTAssertFalse(h.anyBroken)
        h.record(.feed, ok: false)
        XCTAssertEqual(h.state(.feed), .broken)
        XCTAssertEqual(HealthStore(defaults: defaults).state(.feed), .broken)
        h.record(.feed, ok: true)
        XCTAssertEqual(h.state(.feed), .working)
    }
}

/// Opslag van de instellingen, en wat een terugkeer in de app moet overleven.
@MainActor
final class StorageTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func after(hours: Double) -> Date { t0.addingTimeInterval(hours * 3600) }

    private func storage(_ read: KeychainBox.ReadResult, _ written: @escaping (Data) -> Bool = { _ in true }) -> StateStorage {
        let name = "test.opslag"
        let defaults = UserDefaults(suiteName: name)!
        return StateStorage(read: { read }, write: written, defaults: defaults)
    }

    private func clearStorage() { UserDefaults(suiteName: "test.opslag")!.removePersistentDomain(forName: "test.opslag") }

    private func withPin() -> StoredState {
        var state = StoredState()
        state.pinHash = "h"
        state.pinSalt = "s"
        return state
    }

    func testOnleesbareSleutelhangerWordtNietOverschreven() {
        for result in [KeychainBox.ReadResult.locked, .failed, .found(Data("kapot".utf8))] {
            clearStorage()
            var writes = 0
            let s = ZerophoneSettings(storage: storage(result) { _ in writes += 1; return true })
            s.set(.blockStories, true)
            XCTAssertEqual(writes, 0)
        }
        clearStorage()
    }

    func testSleutelhangerLaterWelLeesbaar() throws {
        clearStorage()
        let saved = try JSONEncoder().encode(withPin())
        var result = KeychainBox.ReadResult.failed
        var box = storage(.missing)
        box.read = { result }
        let s = ZerophoneSettings(storage: box)
        XCTAssertFalse(s.hasPin)
        result = .found(saved)
        s.applyDue()
        XCTAssertTrue(s.hasPin)
        clearStorage()
    }

    func testMislukteSchrijfactieGaatNietVerloren() throws {
        clearStorage()
        let old = try JSONEncoder().encode(StoredState())
        let s = ZerophoneSettings(storage: storage(.found(old)) { _ in false })
        s.setPin(hash: "h", salt: "s")
        XCTAssertTrue(ZerophoneSettings(storage: storage(.found(old)) { _ in false }).hasPin)
        clearStorage()
    }

    func testEersteKeerWordtOpgeslagen() {
        clearStorage()
        var writes = 0
        _ = ZerophoneSettings(storage: storage(.missing) { _ in writes += 1; return true })
        XCTAssertEqual(writes, 1)
        clearStorage()
    }

    /// Vijf fouten terwijl de klok een dag voorloopt, daarna de klok goed gezet.
    func testPinWachttijdNaTerugzettenVanDeKlok() {
        let s = ZerophoneSettings(testState: withPin())
        for _ in 0..<5 { s.recordPinAttempt(ok: false, now: after(hours: 24)) }
        s.capPinLock(now: t0)
        XCTAssertEqual(s.pinLockRemaining(now: t0), 60)
        XCTAssertEqual(s.pinLockRemaining(now: t0.addingTimeInterval(61)), 0)
    }

    func testWeggeveegdeVraagKomtNietTerug() {
        let s = ZerophoneSettings(testState: StoredState())
        s.set(.blockReels, false, now: t0)
        let due = after(hours: 48)
        XCTAssertEqual(s.questionToAsk(now: due), .blockReels)
        s.postponeQuestion(.blockReels, now: due)
        XCTAssertNil(s.questionToAsk(now: due))
        XCTAssertEqual(s.question(now: due), .blockReels, "in de instellingen blijft hij staan")
    }

    /// Afmelden op een andere thread liet de app crashen na een tik op een herinnering.
    func testTikOpHerinneringEindigtOpDeHoofdthread() {
        let done = expectation(description: "afgemeld")
        DispatchQueue.global().async {
            ReminderStore.finishTap(ours: false) {
                XCTAssertTrue(Thread.isMainThread)
                done.fulfill()
            }
        }
        wait(for: [done], timeout: 5)
    }

    func testKijkmomentenOpnieuwLezen() {
        let name = "test.kijkmomenten"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let store = ReminderStore(defaults: defaults)
        XCTAssertFalse(store.isOn)
        defaults.set(true, forKey: "zerophone.reminders.on")
        defaults.set([600], forKey: "zerophone.reminders.times")
        store.reload()
        XCTAssertTrue(store.isOn)
        XCTAssertEqual(store.times, [600])
        defaults.removePersistentDomain(forName: name)
    }
}
