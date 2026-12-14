//  HandGestureStateMachineTests.swift – testy maszyny stanów gestów dłoni (Oriaweld AR).
import XCTest
@testable import OriaweldLogika

final class HandGestureStateMachineTests: XCTestCase {

    func obs(_ x: Double, _ y: Double, rozwarcie: Double, kat: Double = 0) -> ObserwacjaDloni {
        ObserwacjaDloni(punktSzczypniecia: Punkt2D(x, y), rozwarcie: rozwarcie, katNadgarstka: kat)
    }

    func testStartWymagaPotwierdzenia() {
        var m = HandGestureStateMachine()
        XCTAssertEqual(m.aktualizuj(obs(100, 100, rozwarcie: 0.2), tryb: .przesun), [])
        XCTAssertEqual(m.stan, .idle)
        let z = m.aktualizuj(obs(100, 100, rozwarcie: 0.2), tryb: .przesun)
        XCTAssertEqual(z, [.start(.pinchMove, Punkt2D(100, 100))])
        XCTAssertEqual(m.stan, .pinchMove)
    }

    func testPojedynczaKlatkaSzczypnieciaNieStartuje() {
        var m = HandGestureStateMachine()
        _ = m.aktualizuj(obs(100, 100, rozwarcie: 0.2), tryb: .przesun)
        _ = m.aktualizuj(obs(100, 100, rozwarcie: 0.5), tryb: .przesun)
        XCTAssertEqual(m.aktualizuj(obs(100, 100, rozwarcie: 0.2), tryb: .przesun), [])
        XCTAssertEqual(m.stan, .idle)
    }

    func testTrybObrotuDajeWristRotate() {
        var m = HandGestureStateMachine()
        _ = m.aktualizuj(obs(0, 0, rozwarcie: 0.1), tryb: .obroc)
        _ = m.aktualizuj(obs(0, 0, rozwarcie: 0.1), tryb: .obroc)
        XCTAssertEqual(m.stan, .wristRotate)
    }

    func testHistereza() {
        var m = HandGestureStateMachine()
        _ = m.aktualizuj(obs(0, 0, rozwarcie: 0.2), tryb: .przesun)
        _ = m.aktualizuj(obs(0, 0, rozwarcie: 0.2), tryb: .przesun)
        // drżenie między progami 0,30 a 0,45 – chwyt trwa
        for r in [0.32, 0.40, 0.44, 0.35, 0.29, 0.43] {
            XCTAssertFalse(m.aktualizuj(obs(0, 0, rozwarcie: r), tryb: .przesun).contains(.koniec))
            XCTAssertEqual(m.stan, .pinchMove)
        }
        XCTAssertEqual(m.aktualizuj(obs(0, 0, rozwarcie: 0.5), tryb: .przesun), [.koniec])
        XCTAssertEqual(m.stan, .idle)
    }

    func testMartwaStrefaTlumiDrzenie() {
        var m = HandGestureStateMachine()
        _ = m.aktualizuj(obs(200, 200, rozwarcie: 0.2), tryb: .przesun)
        _ = m.aktualizuj(obs(200, 200, rozwarcie: 0.2), tryb: .przesun)
        // drżenie ±4 pt przez 50 klatek → zero ruchów modelu
        var ruchy = 0
        for i in 0..<50 {
            let d = (i % 2 == 0) ? 4.0 : -4.0
            ruchy += m.aktualizuj(obs(200 + d, 200 - d, rozwarcie: 0.2), tryb: .przesun).count
        }
        XCTAssertEqual(ruchy, 0)
        XCTAssertEqual(m.stan, .pinchMove)
    }

    func testCelowyRuchPrzesuwaZWygladzeniem() {
        var m = HandGestureStateMachine()
        _ = m.aktualizuj(obs(0, 0, rozwarcie: 0.2), tryb: .przesun)
        _ = m.aktualizuj(obs(0, 0, rozwarcie: 0.2), tryb: .przesun)
        // skok o 100 pt: EMA 0,35 → pierwsza klatka 35 pt (nie 100)
        let z = m.aktualizuj(obs(100, 0, rozwarcie: 0.2), tryb: .przesun)
        guard case .przesun(let p, let d)? = z.first else { return XCTFail("brak przesunięcia: \(z)") }
        XCTAssertEqual(p.x, 35, accuracy: 1e-9)
        XCTAssertEqual(d.x, 35, accuracy: 1e-9)
        // kolejne klatki dociągają do 100 pt
        var ostatni = p
        for _ in 0..<30 {
            for e in m.aktualizuj(obs(100, 0, rozwarcie: 0.2), tryb: .przesun) {
                if case .przesun(let q, _) = e { ostatni = q }
            }
        }
        XCTAssertGreaterThan(ostatni.x, 94)
        XCTAssertLessThanOrEqual(ostatni.x, 100)
    }

    func testObrotNadgarstkaZMartwaStrefa() {
        var m = HandGestureStateMachine()
        _ = m.aktualizuj(obs(0, 0, rozwarcie: 0.2, kat: 1.0), tryb: .obroc)
        _ = m.aktualizuj(obs(0, 0, rozwarcie: 0.2, kat: 1.0), tryb: .obroc)
        // drżenie ±2° → brak obrotu
        var n = 0
        for i in 0..<40 { n += m.aktualizuj(obs(0, 0, rozwarcie: 0.2, kat: 1.0 + (i % 2 == 0 ? 1 : -1) * 2 * .pi / 180), tryb: .obroc).count }
        XCTAssertEqual(n, 0)
        // obrót o 30° → zdarzenia obrotu, suma ≈ 30° po ustaleniu
        var calk = 0.0
        for _ in 0..<40 {
            for e in m.aktualizuj(obs(0, 0, rozwarcie: 0.2, kat: 1.0 + .pi / 6), tryb: .obroc) {
                if case .obroc(_, let c) = e { calk = c }
            }
        }
        XCTAssertEqual(calk, .pi / 6, accuracy: 3 * .pi / 180)
    }

    func testObrotPrzezGranicePi() {
        var m = HandGestureStateMachine()
        _ = m.aktualizuj(obs(0, 0, rozwarcie: 0.2, kat: 3.10), tryb: .obroc)
        _ = m.aktualizuj(obs(0, 0, rozwarcie: 0.2, kat: 3.10), tryb: .obroc)
        var calk = 0.0
        for _ in 0..<40 {
            for e in m.aktualizuj(obs(0, 0, rozwarcie: 0.2, kat: -3.10), tryb: .obroc) {
                if case .obroc(_, let c) = e { calk = c }
            }
        }
        // 3,10 → −3,10 to tylko +0,083 rad (przez ±π), a nie −6,2 rad; reszta < martwej strefy (3°)
        XCTAssertGreaterThan(calk, 0)
        XCTAssertEqual(calk, 2 * .pi - 6.20, accuracy: 3 * .pi / 180)
    }

    func testUtrataDloniKonczyChwytPoNKlatkach() {
        var m = HandGestureStateMachine()
        _ = m.aktualizuj(obs(0, 0, rozwarcie: 0.2), tryb: .przesun)
        _ = m.aktualizuj(obs(0, 0, rozwarcie: 0.2), tryb: .przesun)
        XCTAssertEqual(m.aktualizuj(nil, tryb: .przesun), [])
        XCTAssertEqual(m.aktualizuj(nil, tryb: .przesun), [])
        XCTAssertEqual(m.aktualizuj(nil, tryb: .przesun), [])
        XCTAssertEqual(m.stan, .pinchMove)               // 3 klatki – jeszcze trzyma
        XCTAssertEqual(m.aktualizuj(nil, tryb: .przesun), [.koniec])
        XCTAssertEqual(m.stan, .idle)
    }

    func testKrotkaUtrataDloniNiePrzerywa() {
        var m = HandGestureStateMachine()
        _ = m.aktualizuj(obs(0, 0, rozwarcie: 0.2), tryb: .przesun)
        _ = m.aktualizuj(obs(0, 0, rozwarcie: 0.2), tryb: .przesun)
        _ = m.aktualizuj(nil, tryb: .przesun); _ = m.aktualizuj(nil, tryb: .przesun)
        _ = m.aktualizuj(obs(0, 0, rozwarcie: 0.2), tryb: .przesun)
        _ = m.aktualizuj(nil, tryb: .przesun); _ = m.aktualizuj(nil, tryb: .przesun); _ = m.aktualizuj(nil, tryb: .przesun)
        XCTAssertEqual(m.stan, .pinchMove)
    }

    func testResetWylaczeniaGestow() {
        var m = HandGestureStateMachine()
        XCTAssertEqual(m.resetuj(), [])
        _ = m.aktualizuj(obs(0, 0, rozwarcie: 0.2), tryb: .przesun)
        _ = m.aktualizuj(obs(0, 0, rozwarcie: 0.2), tryb: .przesun)
        XCTAssertEqual(m.resetuj(), [.koniec])
        XCTAssertEqual(m.stan, .idle)
    }
}
