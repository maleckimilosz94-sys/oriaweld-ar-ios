//  CzesciModeluTests.swift – testy nazw i wymiarów części (Oriaweld AR).
import XCTest
@testable import OriaweldLogika

final class CzesciModeluTests: XCTestCase {
    func testNazwaZLancuchaPrzodkow() {
        XCTAssertEqual(CzesciModelu.nazwaCzesci(lancuch: ["Geometry", "czesc_0", "Scene", "Root"]), "czesc_0")
        XCTAssertEqual(CzesciModelu.nazwaCzesci(lancuch: ["", "Object_78", "Scene"]), nil)
        XCTAssertEqual(CzesciModelu.nazwaCzesci(lancuch: ["Mesh", "etykieta_Y"]), "etykieta_Y")
    }
    func testNazwyWyswietlane() {
        XCTAssertEqual(CzesciModelu.nazwaWyswietlana("czesc_0"), "Część 1")
        XCTAssertEqual(CzesciModelu.nazwaWyswietlana("czesc_12"), "Część 13")
        XCTAssertEqual(CzesciModelu.nazwaWyswietlana("krawedzie"), "Krawędzie")
        XCTAssertEqual(CzesciModelu.nazwaWyswietlana("etykieta_Y"), "Etykieta wymiaru Y")
        XCTAssertEqual(CzesciModelu.nazwaWyswietlana("profil_40x40"), "profil 40x40")
    }
    func testWymiaryMM() {
        let i = InfoCzesci(nazwaTechniczna: "czesc_0", wymiaryM: [0.10018, 0.010, 0.18024])
        XCTAssertEqual(i.opisWymiarow, "100,2 × 10 × 180,2 mm")
        XCTAssertFalse(i.pomocnicza)
        XCTAssertTrue(InfoCzesci(nazwaTechniczna: "krawedzie", wymiaryM: [1, 1, 1]).pomocnicza)
        XCTAssertEqual(CzesciModelu.opisWymiarow([1207.1, 617.2, 552.12]), "1207,1 × 617,2 × 552,1 mm")
    }
}
