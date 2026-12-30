import XCTest
@testable import Zerophone

@MainActor
final class SlotTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private let key = FilterSection.lockApp.rawValue

    func testSlotVolgtDeBedenktijdEnHerlaadtDePaginaNiet() {
        let s = ZerophoneSettings(testState: StoredState())
        XCTAssertFalse(s.isOn(.lockApp), "standaard uit")
        s.set(.lockApp, true, now: t0)
        XCTAssertTrue(s.isOn(.lockApp))
        let later = t0.addingTimeInterval(3600)
        s.set(.lockApp, false, now: later)
        XCTAssertTrue(s.isOn(.lockApp), "openzetten wacht op de bedenktijd")
        let due = later.addingTimeInterval(48 * 3600)
        XCTAssertEqual(s.question(now: due), .lockApp)
        s.answer(.lockApp, .quarter, now: due)
        XCTAssertFalse(s.isOn(.lockApp))
        s.applyDue(now: due.addingTimeInterval(901))
        XCTAssertTrue(s.isOn(.lockApp), "gaat na een kwartier vanzelf dicht")
        XCTAssertEqual(s.revision, 0, "de webpagina hoeft hier niet voor te herladen")
    }

    func testEersteTienMinutenDirectTerug() {
        let s = ZerophoneSettings(testState: StoredState())
        s.set(.lockApp, true, now: t0)
        s.set(.lockApp, false, now: t0.addingTimeInterval(300))
        XCTAssertFalse(s.isOn(.lockApp))
    }

    func testOudeOpslagZonderSlotLeestGoed() throws {
        let old = try JSONDecoder().decode(StoredState.self, from: Data(#"{"blockReels":true}"#.utf8))
        XCTAssertFalse(old.lockApp)
        var on = StoredState()
        on.lockApp = true
        XCTAssertTrue(try JSONDecoder().decode(StoredState.self, from: JSONEncoder().encode(on)).lockApp)
    }

    func testKlokSluitAlleenOpDeAfgesprokenTijd() {
        let end = t0.timeIntervalSince1970
        XCTAssertFalse(LockBox.shouldRelock(openUntil: nil, now: t0))
        XCTAssertFalse(LockBox.shouldRelock(openUntil: end, now: t0.addingTimeInterval(-60)))
        XCTAssertTrue(LockBox.shouldRelock(openUntil: end, now: t0))
    }

    func testPeriodeIsAltijdLangGenoegEnKorterDanEenDag() {
        let durations: [Double] = [1, 10, 15, 60, 1380, 1440, 1500]
        for minutes in durations {
            let until = t0.addingTimeInterval(minutes * 60)
            let length = until.timeIntervalSince(AppLock.scheduleStart(now: t0, until: until))
            XCTAssertGreaterThanOrEqual(length, 15 * 60, "\(minutes) min")
            XCTAssertLessThan(length, 24 * 3600, "\(minutes) min")
        }
        let quarter = AppLock.scheduleStart(now: t0, until: t0.addingTimeInterval(900))
        XCTAssertLessThan(quarter, t0, "begint in het verleden, anders schuift iOS een dag op")
    }

    func testKiezenMetHetSlotDichtHaaltNietsWeg() {
        XCTAssertEqual(AppLock.merged([1], [2], locked: true), [1, 2])
        XCTAssertEqual(AppLock.merged([1], [2], locked: false), [2])
    }

    func testOnleesbareInstellingenZettenNietsOpen() {
        let s = ZerophoneSettings(storage: StateStorage(read: { .locked }, write: { _ in false }))
        XCTAssertFalse(s.isCertain)
        XCTAssertEqual(AppLock.action(for: s.state, certain: s.isCertain), .wait)
        var state = StoredState()
        XCTAssertEqual(AppLock.action(for: state, certain: true), .open)
        state.openUntil[key] = 5
        XCTAssertEqual(AppLock.action(for: state, certain: true), .openUntil(5))
        state.lockApp = true
        XCTAssertEqual(AppLock.action(for: state, certain: false), .close)
    }

    func testVerzoekVanHetBlokkeerschermTeltEenKeer() {
        LockBox.requestOpen(now: t0)
        XCTAssertTrue(LockBox.takeOpenRequest(now: t0.addingTimeInterval(2)))
        XCTAssertFalse(LockBox.takeOpenRequest(now: t0.addingTimeInterval(3)))
        LockBox.requestOpen(now: t0)
        XCTAssertFalse(LockBox.takeOpenRequest(now: t0.addingTimeInterval(120)))
    }
}
