//  HandPoseController.swift
//  Oriaweld AR – śledzenie dłoni (Apple Vision, VNDetectHumanHandPoseRequest) na klatkach ARKit.
//  • analizuje co N-tą klatkę ARFrame.capturedImage w osobnej kolejce (bez blokowania renderu),
//  • mierzy: punkt szczypnięcia (kciuk + wskazujący), rozwarcie palców i kąt nadgarstka,
//  • decyzje o chwycie/ruchu/obrocie podejmuje czysta maszyna stanów HandGestureStateMachine
//    (OriaweldLogika: histereza progu, potwierdzenie N klatek, EMA, martwa strefa antydrganiowa),
//  • przekazuje gesty chwytStart / chwytRuch / obrot / chwytKoniec do ARSceneController.
//  Dotyk zawsze działa równolegle jako tryb zapasowy.

import Foundation
import ARKit
import Vision
import UIKit
import OriaweldLogika

enum GestDloni {
    case chwytStart(CGPoint)
    case chwytRuch(CGPoint)
    case obrot(delta: Float, calkowity: Float)   // radiany, obrót nadgarstka od początku chwytu
    case chwytKoniec
}

final class HandPoseController {

    // Parametry strojenia (do testów w warsztacie: rękawice, słabe światło)
    var coKtoraKlatka = 3                 // ~20 Hz przy 60 fps
    var minPewnosc: VNConfidence = 0.3
    /// Progi chwytu/puszczenia, EMA, martwa strefa – patrz UstawieniaGestow (OriaweldLogika).
    var ustawienia: UstawieniaGestow {
        get { maszyna.ustawienia }
        set { maszyna.ustawienia = newValue }
    }
    /// .przesun → pinchMove, .obroc → wristRotate
    var tryb: TrybGestu = .przesun

    var wlaczony = false { didSet { if !wlaczony { zakonczChwyt() } } }
    var onGest: ((GestDloni) -> Void)?
    var onWidocznosc: ((Bool) -> Void)?

    private let kolejka = DispatchQueue(label: "com.oriaweld.ar.handpose", qos: .userInitiated)
    private let zadanie: VNDetectHumanHandPoseRequest = {
        let r = VNDetectHumanHandPoseRequest()
        r.maximumHandCount = 1
        return r
    }()
    private var maszyna = HandGestureStateMachine()
    private var licznikKlatek = 0
    private var zajety = false                // przetwarzamy max 1 klatkę naraz (resztę pomijamy)
    private var ostatniaWidocznosc = false

    /// Wołane z ARSessionDelegate (wątek główny) dla każdej klatki.
    func przetworz(klatka: ARFrame, rozmiarWidoku: CGSize, orientacja: UIInterfaceOrientation) {
        guard wlaczony, rozmiarWidoku.width > 0 else { return }
        licznikKlatek += 1
        guard licznikKlatek % max(1, coKtoraKlatka) == 0, !zajety else { return }
        zajety = true

        // Kopiujemy tylko bufor + transformację wyświetlania – nie trzymamy ARFrame (ARKit tego nie lubi).
        let bufor = klatka.capturedImage
        let transformacja = klatka.displayTransform(for: orientacja, viewportSize: rozmiarWidoku)

        kolejka.async { [weak self] in
            guard let self else { return }
            let wynik = self.wykryj(bufor: bufor, transformacja: transformacja, rozmiar: rozmiarWidoku)
            DispatchQueue.main.async {
                self.zajety = false
                self.obsluz(wynik)
            }
        }
    }

    /// Vision na surowym buforze (orientacja sensora .up), potem przeliczenie na punkty ekranu.
    private func wykryj(bufor: CVPixelBuffer, transformacja: CGAffineTransform, rozmiar: CGSize) -> ObserwacjaDloni? {
        let handler = VNImageRequestHandler(cvPixelBuffer: bufor, orientation: .up, options: [:])
        do { try handler.perform([zadanie]) } catch { return nil }
        guard let obs = zadanie.results?.first else { return nil }
        guard
            let kciuk = try? obs.recognizedPoint(.thumbTip),
            let wskazujacy = try? obs.recognizedPoint(.indexTip),
            let nadgarstek = try? obs.recognizedPoint(.wrist),
            let srodkowyMCP = try? obs.recognizedPoint(.middleMCP),
            kciuk.confidence >= minPewnosc, wskazujacy.confidence >= minPewnosc,
            nadgarstek.confidence >= minPewnosc, srodkowyMCP.confidence >= minPewnosc
        else { return nil }

        func naEkran(_ p: VNRecognizedPoint) -> CGPoint {
            // Vision: początek w lewym-dolnym rogu → obraz znormalizowany (lewy-górny) → widok
            let obraz = CGPoint(x: p.location.x, y: 1 - p.location.y)
            let widok = obraz.applying(transformacja)
            return CGPoint(x: widok.x * rozmiar.width, y: widok.y * rozmiar.height)
        }
        let k = naEkran(kciuk), w = naEkran(wskazujacy)
        let n = naEkran(nadgarstek), m = naEkran(srodkowyMCP)
        let rozmiarDloni = max(odl(n, m), 1)
        return ObserwacjaDloni(
            punktSzczypniecia: Punkt2D(Double((k.x + w.x) / 2), Double((k.y + w.y) / 2)),
            rozwarcie: Double(odl(k, w) / rozmiarDloni),
            katNadgarstka: Double(atan2(m.y - n.y, m.x - n.x)))
    }

    private func obsluz(_ pomiar: ObserwacjaDloni?) {
        guard wlaczony else { return }
        let widoczna = pomiar != nil
        if widoczna != ostatniaWidocznosc { ostatniaWidocznosc = widoczna; onWidocznosc?(widoczna) }
        wyslij(maszyna.aktualizuj(pomiar, tryb: tryb))
    }

    private func wyslij(_ zdarzenia: [ZdarzenieGestu]) {
        for z in zdarzenia {
            switch z {
            case .start(_, let p): onGest?(.chwytStart(CGPoint(x: p.x, y: p.y)))
            case .przesun(let p, _): onGest?(.chwytRuch(CGPoint(x: p.x, y: p.y)))
            case .obroc(let d, let c): onGest?(.obrot(delta: Float(d), calkowity: Float(c)))
            case .koniec: onGest?(.chwytKoniec)
            }
        }
    }

    private func zakonczChwyt() {
        wyslij(maszyna.resetuj())
    }

    private func odl(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
}
