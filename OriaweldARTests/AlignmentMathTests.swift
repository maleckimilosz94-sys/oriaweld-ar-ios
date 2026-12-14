//  AlignmentMathTests.swift – testy wyrównania 2-punktowego 1:1 (Oriaweld AR).
import XCTest
@testable import OriaweldLogika

final class AlignmentMathTests: XCTestCase {
    let eps: Float = 1e-4

    func assertBlisko(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ e: Float = 1e-4, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a.x, b.x, accuracy: e, file: file, line: line)
        XCTAssertEqual(a.y, b.y, accuracy: e, file: file, line: line)
        XCTAssertEqual(a.z, b.z, accuracy: e, file: file, line: line)
    }

    func testKatOsiX() {
        XCTAssertEqual(AlignmentMath.katY(p1: [0, 0, 0], p2: [1, 0, 0]), 0, accuracy: eps)
        // kierunek −Z (w głąb sceny) = +90° wokół Y (prawoskrętnie)
        XCTAssertEqual(AlignmentMath.katY(p1: [0, 0, 0], p2: [0, 0, -1]), .pi / 2, accuracy: eps)
        XCTAssertEqual(AlignmentMath.katY(p1: [0, 0, 0], p2: [0, 0, 1]), -.pi / 2, accuracy: eps)
        XCTAssertEqual(abs(AlignmentMath.katY(p1: [0, 0, 0], p2: [-1, 0, 0])), .pi, accuracy: eps)
    }

    func testObrotZgodnyZKwaternionemRealityKit() {
        // simd_quatf(angle: θ, axis: [0,1,0]).act([1,0,0]) == (cosθ, 0, −sinθ)
        let k: Float = 0.7
        assertBlisko(AlignmentMath.obrocY([1, 0, 0], k), [cos(k), 0, -sin(k)])
        assertBlisko(AlignmentMath.obrocY([0, 0, 1], k), [sin(k), 0, cos(k)])
        assertBlisko(AlignmentMath.obrocY([0, 2, 0], k), [0, 2, 0])
    }

    func testP1TrafiaWPunktBazowyAP2NaOsX() {
        let p1: SIMD3<Float> = [0.3, 0.75, -0.4]
        let p2: SIMD3<Float> = [0.3 + 0.8 * cos(0.5), 0.75, -0.4 - 0.8 * sin(0.5)]
        let lewyPrzod: SIMD3<Float> = [-0.6035, 0, 0.276]          // d7: minX, 0, maxZ
        let dl: Float = 1.2071
        guard let w = AlignmentMath.wyrownaj(p1: p1, p2: p2, punktModeluP1: lewyPrzod, nominalnaDlugoscM: dl) else {
            return XCTFail("brak wyniku")
        }
        XCTAssertEqual(w.katY, 0.5, accuracy: eps)
        assertBlisko(AlignmentMath.przeksztalc(lewyPrzod, wynik: w), p1)
        // prawy-przód modelu leży na półprostej P1→P2 w odległości nominalnej
        let prawyPrzod = AlignmentMath.przeksztalc(lewyPrzod + [dl, 0, 0], wynik: w)
        let kier = (p2 - p1) / AlignmentMath.odlegloscPozioma(p1, p2)
        assertBlisko(prawyPrzod, p1 + kier * dl)
        // spód modelu (Y=0) na wysokości płaszczyzny
        XCTAssertEqual(w.pozycja.y, 0.75, accuracy: eps)
    }

    func testBladSkaliWMilimetrach() {
        // ARKit zmierzył 1210,0 mm, model ma 1207,1 mm → +2,9 mm
        let w = AlignmentMath.wyrownaj(p1: [0, 0, 0], p2: [1.2100, 0, 0], punktModeluP1: [-0.60355, 0, 0.27606], nominalnaDlugoscM: 1.2071)!
        XCTAssertEqual(w.zmierzoneMM, 1210.0, accuracy: 0.01)
        XCTAssertEqual(w.nominalneMM, 1207.1, accuracy: 0.01)
        XCTAssertEqual(w.bladMM, 2.9, accuracy: 0.01)
        XCTAssertEqual(w.bladProcent, 0.2402, accuracy: 0.001)
        XCTAssertEqual(w.ocena, .uwaga)
        XCTAssertTrue(AlignmentMath.opis(w).contains("+2,9 mm"), AlignmentMath.opis(w))
    }

    func testOcena() {
        func w(_ zm: Float, _ nom: Float) -> WynikWyrownania2P {
            AlignmentMath.wyrownaj(p1: [0, 0, 0], p2: [zm / 1000, 0, 0], punktModeluP1: .zero, nominalnaDlugoscM: nom / 1000)!
        }
        XCTAssertEqual(w(501.5, 500).ocena, .dobra)       // 1,5 mm
        XCTAssertEqual(w(2004, 2000).ocena, .dobra)       // 0,2 %
        XCTAssertEqual(w(504, 500).ocena, .uwaga)         // 4 mm
        XCTAssertEqual(w(520, 500).ocena, .zla)           // 20 mm
        XCTAssertEqual(w(480, 500).ocena, .zla)           // −20 mm
    }

    func testOdlegloscPoziomaIgnorujeWysokosc() {
        let w = AlignmentMath.wyrownaj(p1: [0, 0, 0], p2: [0.3, 0.04, 0.4], punktModeluP1: .zero, nominalnaDlugoscM: 0.5)!
        XCTAssertEqual(w.zmierzoneMM, 500, accuracy: 0.01)
        XCTAssertEqual(w.roznicaWysokosciMM, 40, accuracy: 0.01)
        XCTAssertTrue(AlignmentMath.opis(w).contains("różnych wysokościach"))
    }

    func testZaBliskiePunktyOdrzucone() {
        XCTAssertNil(AlignmentMath.wyrownaj(p1: [0, 0, 0], p2: [0.01, 0, 0.01], punktModeluP1: .zero, nominalnaDlugoscM: 0.5))
        XCTAssertNil(AlignmentMath.wyrownaj(p1: [0, 0, 0], p2: [0, 0.3, 0], punktModeluP1: .zero, nominalnaDlugoscM: 0.5))
    }

    func testSkalaOdblokowana() {
        let w = AlignmentMath.wyrownaj(p1: [1, 0, 1], p2: [1, 0, 0], punktModeluP1: [-0.25, 0, 0.25], nominalnaDlugoscM: 0.5, skala: 2)!
        assertBlisko(AlignmentMath.przeksztalc([-0.25, 0, 0.25], wynik: w, skala: 2), [1, 0, 1])
    }

    func testNormalizacjaKata() {
        XCTAssertEqual(abs(AlignmentMath.normalizujKat(3 * .pi)), .pi, accuracy: eps)   // granica ±π (błąd zaokrągleń Float)
        XCTAssertEqual(AlignmentMath.normalizujKat(2 * .pi + 0.5), 0.5, accuracy: eps)
        XCTAssertEqual(AlignmentMath.normalizujKat(-3 * .pi / 2), .pi / 2, accuracy: eps)
        XCTAssertEqual(AlignmentMath.normalizujKat(0.25), 0.25, accuracy: eps)
    }
}
