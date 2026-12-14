//  CzesciModelu.swift
//  Oriaweld AR – czysta logika nazw i wymiarów części (bez RealityKit), testowalna.
//  Eksporter USDZ Oriaweld (po patchu) zapisuje części jako Xform: czesc_N, krawedzie, linie_wymiarowe, etykieta_X/Y/Z.
//  RealityKit wczytuje siatkę jako dziecko o nazwie technicznej (np. "Geometry"/"Mesh") – szukamy więc
//  pierwszej czytelnej nazwy w łańcuchu przodków dotkniętej encji.

import Foundation

public struct InfoCzesci: Equatable, Sendable {
    public let nazwaTechniczna: String     // np. "czesc_0"
    public let nazwaWyswietlana: String    // np. "Część 1"
    public let wymiaryMM: SIMD3<Float>     // X × Y × Z w mm
    public let pomocnicza: Bool            // krawędzie / linie / etykiety (nie bryła)

    public init(nazwaTechniczna: String, wymiaryM: SIMD3<Float>) {
        self.nazwaTechniczna = nazwaTechniczna
        self.nazwaWyswietlana = CzesciModelu.nazwaWyswietlana(nazwaTechniczna)
        self.wymiaryMM = wymiaryM * 1000
        self.pomocnicza = CzesciModelu.czyPomocnicza(nazwaTechniczna)
    }

    public var opisWymiarow: String { CzesciModelu.opisWymiarow(wymiaryMM) }
}

public enum CzesciModelu {

    /// Nazwy techniczne bez znaczenia dla operatora (pomijane przy szukaniu nazwy części).
    public static func czyTechniczna(_ n: String) -> Bool {
        if n.isEmpty { return true }
        let l = n.lowercased()
        if ["geometry", "mesh", "root", "scene", "scenes", "materials", "oriaweld_model"].contains(l) { return true }
        if l.hasPrefix("object_") || l.hasPrefix("geometry_") || l.hasPrefix("mesh_") { return true }
        return false
    }

    /// Z łańcucha nazw [encja, rodzic, dziadek, …] wybiera pierwszą czytelną nazwę części.
    public static func nazwaCzesci(lancuch: [String]) -> String? {
        lancuch.first { !czyTechniczna($0) }
    }

    public static func czyPomocnicza(_ n: String) -> Bool {
        n.hasPrefix("krawedzi") || n.hasPrefix("linie_wymiarowe") || n.hasPrefix("etykieta_")
    }

    /// "czesc_0" → "Część 1", "krawedzie" → "Krawędzie", "etykieta_Y" → "Etykieta wymiaru Y".
    public static func nazwaWyswietlana(_ n: String) -> String {
        if n.hasPrefix("czesc_"), let i = Int(n.dropFirst(6)) { return "Część \(i + 1)" }
        if n.hasPrefix("krawedzi") { return "Krawędzie" }
        if n == "linie_wymiarowe" { return "Linie wymiarowe" }
        if n.hasPrefix("etykieta_") { return "Etykieta wymiaru \(n.dropFirst(9))" }
        return n.replacingOccurrences(of: "_", with: " ")
    }

    /// "100 × 10 × 180 mm" (zaokrąglenie do 0,1 mm, bez zbędnych zer).
    public static func opisWymiarow(_ mm: SIMD3<Float>) -> String {
        func f(_ v: Float) -> String {
            let r = (v * 10).rounded() / 10
            if r == r.rounded() { return String(Int(r)) }
            return String(format: "%.1f", Double(r)).replacingOccurrences(of: ".", with: ",")
        }
        return "\(f(mm.x)) × \(f(mm.y)) × \(f(mm.z)) mm"
    }
}
