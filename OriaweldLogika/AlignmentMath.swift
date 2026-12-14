//  AlignmentMath.swift
//  Oriaweld AR – czysta matematyka wyrównania 2-punktowego 1:1 (bez UIKit / ARKit / RealityKit).
//  Testowalna na Linuksie (swift test) i w Xcode (OriaweldARTests).
//
//  Operator wskazuje na rzeczywistej konstrukcji dwa punkty na płaszczyźnie AR:
//    P1 = punkt bazowy (np. lewy-przedni narożnik),  P2 = kierunek osi X modelu (prawy koniec tej samej krawędzi).
//  Wynik: pozycja originu modelu, kąt obrotu wokół pionowej osi Y (atan2) oraz porównanie
//  odległości zmierzonej przez ARKit z długością nominalną krawędzi modelu (błąd skali w mm i %).
//  Skala modelu pozostaje 1:1 – błąd jest tylko POKAZYWANY operatorowi, nie "poprawiany".

import Foundation

/// Ocena błędu skali/śledzenia w warsztacie.
public enum OcenaWyrownania: String, Equatable, Sendable {
    case dobra = "dobra"          // |błąd| ≤ 2 mm lub ≤ 0,2 %
    case uwaga = "uwaga"          // |błąd| ≤ 5 mm lub ≤ 0,5 %
    case zla = "zła"              // więcej – powtórz kalibrację / popraw oświetlenie
}

public struct WynikWyrownania2P: Equatable, Sendable {
    /// Pozycja originu modelu w układzie kotwicy (metry).
    public let pozycja: SIMD3<Float>
    /// Obrót modelu wokół osi Y (radiany, jak simd_quatf(angle:axis:[0,1,0])).
    public let katY: Float
    /// Odległość P1–P2 w poziomie zmierzona przez ARKit (mm).
    public let zmierzoneMM: Float
    /// Nominalna długość krawędzi modelu (mm).
    public let nominalneMM: Float
    /// Różnica wysokości P2 względem P1 (mm) – duża wartość = punkty nie na tej samej płaszczyźnie.
    public let roznicaWysokosciMM: Float

    public var bladMM: Float { zmierzoneMM - nominalneMM }
    public var bladProcent: Float { nominalneMM > 0 ? bladMM / nominalneMM * 100 : 0 }
    public var katYStopnie: Float { katY * 180 / .pi }

    public var ocena: OcenaWyrownania {
        let mm = abs(bladMM), proc = abs(bladProcent)
        if mm <= 2 || proc <= 0.2 { return .dobra }
        if mm <= 5 || proc <= 0.5 { return .uwaga }
        return .zla
    }
}

public enum AlignmentMath {

    /// Minimalna odległość P1–P2 (m), poniżej której kierunek jest niewiarygodny.
    public static let minOdlegloscM: Float = 0.05
    /// Dopuszczalna różnica wysokości punktów (m) – powyżej operator dostaje ostrzeżenie.
    public static let maxRoznicaWysokosciM: Float = 0.02

    /// Obrót wektora wokół osi Y o zadany kąt (ten sam kierunek co simd_quatf(angle:kat, axis:[0,1,0])).
    /// (1,0,0) → (cos, 0, −sin).
    public static func obrocY(_ v: SIMD3<Float>, _ kat: Float) -> SIMD3<Float> {
        let c = cos(kat), s = sin(kat)
        return SIMD3<Float>(c * v.x + s * v.z, v.y, -s * v.x + c * v.z)
    }

    /// Kąt obrotu, który kieruje oś +X modelu na wektor P1→P2 rzutowany na płaszczyznę XZ.
    public static func katY(p1: SIMD3<Float>, p2: SIMD3<Float>) -> Float {
        atan2(-(p2.z - p1.z), p2.x - p1.x)
    }

    /// Odległość pozioma (XZ) między punktami (m).
    public static func odlegloscPozioma(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
        let dx = b.x - a.x, dz = b.z - a.z
        return (dx * dx + dz * dz).squareRoot()
    }

    /// Normalizacja kąta do przedziału (−π, π].
    public static func normalizujKat(_ k: Float) -> Float {
        var a = k.truncatingRemainder(dividingBy: 2 * .pi)
        if a <= -.pi { a += 2 * .pi }
        if a > .pi { a -= 2 * .pi }
        return a
    }

    /// Wyrównanie 2-punktowe 1:1.
    /// - Parameters:
    ///   - p1, p2: punkty wskazane na płaszczyźnie AR (układ kotwicy, metry, Y w górę).
    ///   - punktModeluP1: punkt modelu (lokalnie, skala 1), który ma trafić w P1, np. (minX, 0, maxZ).
    ///   - nominalnaDlugoscM: długość krawędzi modelu wzdłuż osi X (m).
    ///   - skala: skala modelu (1 = zablokowana 1:1).
    /// - Returns: nil, gdy punkty są za blisko siebie (kierunek niewiarygodny).
    public static func wyrownaj(p1: SIMD3<Float>, p2: SIMD3<Float>,
                                punktModeluP1: SIMD3<Float>, nominalnaDlugoscM: Float,
                                skala: Float = 1) -> WynikWyrownania2P? {
        let zmierzone = odlegloscPozioma(p1, p2)
        guard zmierzone >= minOdlegloscM, zmierzone.isFinite else { return nil }
        let kat = katY(p1: p1, p2: p2)
        let pozycja = p1 - obrocY(punktModeluP1 * skala, kat)
        return WynikWyrownania2P(pozycja: pozycja, katY: kat,
                                 zmierzoneMM: zmierzone * 1000,
                                 nominalneMM: nominalnaDlugoscM * 1000,
                                 roznicaWysokosciMM: (p2.y - p1.y) * 1000)
    }

    /// Punkt modelu (lokalnie) po wyrównaniu → układ kotwicy. Do testów i do rysowania znaczników.
    public static func przeksztalc(_ punktModelu: SIMD3<Float>, wynik: WynikWyrownania2P, skala: Float = 1) -> SIMD3<Float> {
        wynik.pozycja + obrocY(punktModelu * skala, wynik.katY)
    }

    /// Liczba z przecinkiem dziesiętnym (polski zapis), np. "+3,0".
    public static func pl(_ v: Float, miejsca: Int, znak: Bool = false) -> String {
        let s = String(format: "%\(znak ? "+" : "").\(miejsca)f", Double(v))
        return s.replacingOccurrences(of: ".", with: ",")
    }

    /// Komunikat dla operatora (mm), np. "Kalibracja: zmierzone 1003 mm / model 1000 mm → błąd +3,0 mm (+0,30 %) – dobra".
    public static func opis(_ w: WynikWyrownania2P) -> String {
        var t = "Kalibracja: zmierzone \(pl(w.zmierzoneMM, miejsca: 0)) mm / model \(pl(w.nominalneMM, miejsca: 0)) mm → błąd \(pl(w.bladMM, miejsca: 1, znak: true)) mm (\(pl(w.bladProcent, miejsca: 2, znak: true)) %) – \(w.ocena.rawValue)"
        if abs(w.roznicaWysokosciMM) > maxRoznicaWysokosciM * 1000 {
            t += ". Uwaga: punkty na różnych wysokościach (\(pl(w.roznicaWysokosciMM, miejsca: 0, znak: true)) mm)"
        }
        return t
    }
}
