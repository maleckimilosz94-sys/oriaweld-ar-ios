//  HandGestureStateMachine.swift
//  Oriaweld AR – czysta maszyna stanów gestów dłoni (bez Vision / UIKit), testowalna.
//
//  idle ──(szczypnięcie < progChwytu przez N klatek)──▶ pinchMove   (tryb .przesun)
//                                                    └▶ wristRotate (tryb .obroc)
//  pinchMove / wristRotate ──(rozwarcie > progPuszczenia albo brak dłoni przez M klatek)──▶ idle
//
//  Antydrganiowo (warsztat, rękawice, zmęczona ręka):
//   • histereza: próg chwytu < próg puszczenia – drżenie palców w pobliżu progu nie „mruga” chwytem,
//   • potwierdzenie: chwyt startuje dopiero po N kolejnych klatkach szczypnięcia,
//   • wygładzanie EMA punktu i kąta nadgarstka,
//   • martwa strefa: drobne ruchy (< X pt / < Y°) nie są wysyłane do modelu.

import Foundation

public struct Punkt2D: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    public static func - (a: Punkt2D, b: Punkt2D) -> Punkt2D { Punkt2D(a.x - b.x, a.y - b.y) }
    public var dlugosc: Double { (x * x + y * y).squareRoot() }
}

/// Pojedynczy pomiar dłoni z Vision (już w punktach ekranu).
public struct ObserwacjaDloni: Equatable, Sendable {
    public var punktSzczypniecia: Punkt2D   // środek kciuk–wskazujący
    public var rozwarcie: Double            // dystans kciuk–wskazujący / rozmiar dłoni (0 = zamknięte)
    public var katNadgarstka: Double        // kąt wektora nadgarstek → środkowy MCP (rad)
    public init(punktSzczypniecia: Punkt2D, rozwarcie: Double, katNadgarstka: Double) {
        self.punktSzczypniecia = punktSzczypniecia; self.rozwarcie = rozwarcie; self.katNadgarstka = katNadgarstka
    }
}

public enum TrybGestu: Equatable, Sendable { case przesun, obroc }

public enum StanGestu: Equatable, Sendable { case idle, pinchMove, wristRotate }

public enum ZdarzenieGestu: Equatable, Sendable {
    case start(StanGestu, Punkt2D)
    case przesun(punkt: Punkt2D, delta: Punkt2D)
    case obroc(delta: Double, calkowity: Double)
    case koniec
}

public struct UstawieniaGestow: Equatable, Sendable {
    public var progChwytu: Double = 0.30
    public var progPuszczenia: Double = 0.45
    public var klatekPotwierdzenia: Int = 2
    public var klatekBezDloniDoPuszczenia: Int = 4
    public var alfaEMA: Double = 0.35                  // 0 = brak ruchu, 1 = brak wygładzania
    public var martwaStrefaPt: Double = 6              // punkty ekranu
    public var martwaStrefaKat: Double = 3 * .pi / 180 // 3°
    public init() {}
}

public struct HandGestureStateMachine: Sendable {
    public var ustawienia: UstawieniaGestow
    public private(set) var stan: StanGestu = .idle

    private var wygladzonyPunkt: Punkt2D?
    private var wygladzonyKat: Double?
    private var ostatniPunkt = Punkt2D(0, 0)
    private var ostatniKat: Double = 0
    private var katStartu: Double = 0
    private var klatkiSzczypniecia = 0
    private var klatkiBezDloni = 0

    public init(ustawienia: UstawieniaGestow = UstawieniaGestow()) { self.ustawienia = ustawienia }

    public static func normalizuj(_ k: Double) -> Double {
        var a = k.truncatingRemainder(dividingBy: 2 * .pi)
        if a <= -.pi { a += 2 * .pi }
        if a > .pi { a -= 2 * .pi }
        return a
    }

    /// Wymusza powrót do idle (np. wyłączenie gestów). Zwraca .koniec, jeśli trwał chwyt.
    public mutating func resetuj() -> [ZdarzenieGestu] {
        let bylChwyt = stan != .idle
        stan = .idle; wygladzonyPunkt = nil; wygladzonyKat = nil; klatkiSzczypniecia = 0; klatkiBezDloni = 0
        return bylChwyt ? [.koniec] : []
    }

    /// Jedna klatka analizy (nil = dłoni nie widać).
    public mutating func aktualizuj(_ o: ObserwacjaDloni?, tryb: TrybGestu) -> [ZdarzenieGestu] {
        guard let o else {
            klatkiBezDloni += 1
            klatkiSzczypniecia = 0
            if klatkiBezDloni >= ustawienia.klatekBezDloniDoPuszczenia { return resetuj() }
            return []
        }
        klatkiBezDloni = 0

        // EMA – punkt i kąt (kąt z „rozwinięciem” przez ±π)
        let a = ustawienia.alfaEMA
        let p: Punkt2D
        if let w = wygladzonyPunkt {
            p = Punkt2D(w.x + a * (o.punktSzczypniecia.x - w.x), w.y + a * (o.punktSzczypniecia.y - w.y))
        } else { p = o.punktSzczypniecia }
        wygladzonyPunkt = p
        let k: Double
        if let wk = wygladzonyKat {
            k = wk + a * Self.normalizuj(o.katNadgarstka - wk)
        } else { k = o.katNadgarstka }
        wygladzonyKat = k

        switch stan {
        case .idle:
            if o.rozwarcie < ustawienia.progChwytu {
                klatkiSzczypniecia += 1
                if klatkiSzczypniecia >= ustawienia.klatekPotwierdzenia {
                    stan = (tryb == .przesun) ? .pinchMove : .wristRotate
                    ostatniPunkt = p; ostatniKat = k; katStartu = k
                    return [.start(stan, p)]
                }
            } else {
                klatkiSzczypniecia = 0
            }
            return []

        case .pinchMove, .wristRotate:
            if o.rozwarcie > ustawienia.progPuszczenia {
                stan = .idle; klatkiSzczypniecia = 0
                return [.koniec]
            }
            if stan == .pinchMove {
                let d = p - ostatniPunkt
                guard d.dlugosc >= ustawienia.martwaStrefaPt else { return [] }
                ostatniPunkt = p
                return [.przesun(punkt: p, delta: d)]
            } else {
                let dk = Self.normalizuj(k - ostatniKat)
                guard abs(dk) >= ustawienia.martwaStrefaKat else { return [] }
                ostatniKat = k
                return [.obroc(delta: dk, calkowity: Self.normalizuj(k - katStartu))]
            }
        }
    }
}
