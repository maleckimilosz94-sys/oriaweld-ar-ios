//  ARSessionView.swift
//  Oriaweld AR – widok AR (RealityKit ARView + ARKit world tracking).
//  • detekcja płaszczyzn poziomych i pionowych,
//  • okluzja: LiDAR (iPhone Pro) – siatka sceny; pozostałe – okluzja osób (dłoni) gdy wspierana,
//  • kotwiczenie modelu na dotkniętej powierzchni (raycast + ARAnchor),
//  • edycja dotykiem (installGestures) + gesty dłoni (HandPoseController),
//  • tryb kalibracji 2-punktowej (wyrównanie 1:1 do rzeczywistej krawędzi, błąd skali ARKit w mm),
//  • zaznaczanie pojedynczej części (nazwa + wymiary w mm) i ukryj/pokaż – spawanie etapami.

import SwiftUI
import ARKit
import RealityKit
import Combine
import OriaweldLogika

// MARK: - Widok SwiftUI

struct ARSessionView: UIViewRepresentable {
    @EnvironmentObject var scena: ARSceneController

    func makeUIView(context: Context) -> ARView {
        scena.przygotujARView()
        return scena.arView
    }

    func updateUIView(_ uiView: ARView, context: Context) {}

    static func dismantleUIView(_ uiView: ARView, coordinator: ()) {
        uiView.session.pause()
    }
}

// MARK: - Kontroler sceny (stan współdzielony z ContentView)

enum TrybDloni: String, CaseIterable, Identifiable {
    case przesun = "Przesuń"
    case obroc = "Obróć"
    var id: String { rawValue }
}

@MainActor
final class ARSceneController: NSObject, ObservableObject, ARSessionDelegate {

    // Stan UI
    @Published var komunikat: String = "Skieruj aparat na stół lub podłogę"
    @Published var gestyDloniWlaczone: Bool = false { didSet { handPose.wlaczony = gestyDloniWlaczone } }
    @Published var trybDloni: TrybDloni = .przesun { didSet { handPose.tryb = (trybDloni == .przesun) ? .przesun : .obroc } }
    @Published var skalaZablokowana: Bool = true { didSet { zainstalujGesty() } }
    @Published var trybKalibracji: Bool = false { didSet { punktyKalibracji.removeAll(); if trybKalibracji { komunikat = "Kalibracja: dotknij punkt 1 (lewy koniec przedniej krawędzi)" } } }
    @Published private(set) var modelWczytany: Bool = false
    @Published private(set) var nazwaModelu: String = "—"
    @Published private(set) var dlonWidoczna: Bool = false
    @Published private(set) var stanSledzenia: String = "—"
    @Published private(set) var maLiDAR: Bool = false
    // Zaznaczona część (panel w ContentView)
    @Published private(set) var zaznaczonaCzesc: InfoCzesci?
    @Published private(set) var zaznaczonaUkryta: Bool = false
    @Published private(set) var liczbaUkrytych: Int = 0
    // Ostatnia kalibracja 2-punktowa (zmierzone vs nominał)
    @Published private(set) var ostatniaKalibracja: WynikWyrownania2P?

    let arView = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
    private let handPose = HandPoseController()

    private var kotwicaEncja: AnchorEntity?
    private var kotwicaAR: ARAnchor?
    private(set) var model: ModelEntity?          // kontener z kolizją (cel gestów)
    private var gestyDotyku: [EntityGestureRecognizer] = []
    private var oczekujacyModel: ModelEntity?      // wczytany, ale jeszcze nie postawiony
    private var punktyKalibracji: [SIMD3<Float>] = []
    private weak var zaznaczonaEncja: Entity?
    private var ukryteCzesci: [Entity] = []
    private var startChwytu: (pozycja: SIMD3<Float>, obrot: simd_quatf, punktEkranu: CGPoint)?
    private var przygotowany = false

    // MARK: Konfiguracja sesji

    func przygotujARView() {
        guard !przygotowany else { return }
        przygotowany = true
        arView.session.delegate = self
        arView.renderOptions.insert(.disableMotionBlur)

        let konf = ARWorldTrackingConfiguration()
        konf.planeDetection = [.horizontal, .vertical]
        konf.environmentTexturing = .automatic
        konf.worldAlignment = .gravity
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
            // iPhone Pro z LiDAR: siatka otoczenia → okluzja modelu przez stół, ręce, obiekty
            konf.sceneReconstruction = .mesh
            arView.environment.sceneUnderstanding.options.insert(.occlusion)
            maLiDAR = true
        } else if ARWorldTrackingConfiguration.supportsFrameSemantics(.personSegmentationWithDepth) {
            // bez LiDAR: okluzja sylwetki/dłoni (model chowa się za ręką)
            konf.frameSemantics.insert(.personSegmentationWithDepth)
        }
        arView.session.run(konf, options: [.resetTracking, .removeExistingAnchors])

        // Coaching overlay – systemowa podpowiedź „poruszaj telefonem”
        let coaching = ARCoachingOverlayView()
        coaching.session = arView.session
        coaching.goal = .horizontalPlane
        coaching.activatesAutomatically = true
        coaching.translatesAutoresizingMaskIntoConstraints = false
        arView.addSubview(coaching)
        NSLayoutConstraint.activate([
            coaching.leadingAnchor.constraint(equalTo: arView.leadingAnchor),
            coaching.trailingAnchor.constraint(equalTo: arView.trailingAnchor),
            coaching.topAnchor.constraint(equalTo: arView.topAnchor),
            coaching.bottomAnchor.constraint(equalTo: arView.bottomAnchor)
        ])

        arView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(dotkniecie(_:))))

        // HandPoseController woła te zamknięcia zawsze na wątku głównym
        handPose.onGest = { [weak self] gest in MainActor.assumeIsolated { self?.zastosujGestDloni(gest) } }
        handPose.onWidocznosc = { [weak self] widoczna in MainActor.assumeIsolated { self?.dlonWidoczna = widoczna } }

        // domyślnie: wzorzec kalibracyjny z pakietu aplikacji
        wczytajZPakietu(nazwa: "oriaweld_wzorzec_500x500mm")
    }

    // MARK: Wczytywanie modeli

    func wczytajZPakietu(nazwa: String) {
        guard let url = ModelLoader.urlZasobu(nazwa: nazwa) else {
            komunikat = "Brak pliku \(nazwa).usdz w aplikacji"; return
        }
        wczytaj(url: url, nazwa: nazwa)
    }

    func wczytajZewnetrzny(_ url: URL) {
        do {
            let lokalny = try ModelLoader.skopiujDoTymczasowych(url)
            wczytaj(url: lokalny, nazwa: url.deletingPathExtension().lastPathComponent)
        } catch {
            komunikat = "Nie udało się otworzyć pliku: \(error.localizedDescription)"
        }
    }

    private func wczytaj(url: URL, nazwa: String) {
        komunikat = "Wczytuję \(nazwa)…"
        Task {
            do {
                let kontener = try await ModelLoader.wczytajUSDZ(url)
                self.nazwaModelu = nazwa
                self.postawLubZamien(kontener)
            } catch {
                self.komunikat = "Błąd wczytywania USDZ: \(error.localizedDescription)"
            }
        }
    }

    private func postawLubZamien(_ nowy: ModelEntity) {
        pokazWszystkieCzesci()
        odznaczCzesc()
        ostatniaKalibracja = nil
        if let kotwica = kotwicaEncja, let stary = model {
            // zamiana modelu w tym samym miejscu
            let t = stary.transform
            stary.removeFromParent()
            nowy.transform.translation = t.translation
            nowy.transform.rotation = t.rotation
            kotwica.addChild(nowy)
            model = nowy
            zainstalujGesty()
            modelWczytany = true
            komunikat = "Model \(nazwaModelu) – skala 1:1"
        } else {
            oczekujacyModel = nowy
            modelWczytany = true
            komunikat = "Dotknij stół/podłogę, aby postawić model"
        }
    }

    // MARK: Dotyk – stawianie, zaznaczanie części, kalibracja

    @objc private func dotkniecie(_ g: UITapGestureRecognizer) {
        let p = g.location(in: arView)

        if trybKalibracji {
            guard let traf = arView.raycast(from: p, allowing: .estimatedPlane, alignment: .any).first else {
                komunikat = "Kalibracja: nie znaleziono powierzchni – celuj w krawędź stołu/profilu"; return
            }
            punktyKalibracji.append(traf.worldTransform.pozycja)
            if punktyKalibracji.count == 1 {
                komunikat = "Kalibracja: dotknij punkt 2 (prawy koniec tej samej krawędzi)"
            } else {
                wykonajKalibracje2P(punktyKalibracji[0], punktyKalibracji[1])
                punktyKalibracji.removeAll()
                trybKalibracji = false
            }
            return
        }

        // Zaznaczenie części (kolizje części z ModelLoader.grupaCzesci)
        if let hit = arView.hitTest(p, query: .nearest, mask: ModelLoader.grupaCzesci).first {
            zaznacz(hit.entity)
            return
        }

        // Postawienie modelu na powierzchni
        guard model == nil || kotwicaEncja == nil, let doPostawienia = oczekujacyModel else { return }
        guard let traf = arView.raycast(from: p, allowing: .estimatedPlane, alignment: .horizontal).first else {
            komunikat = "Nie widzę powierzchni – poruszaj powoli telefonem"; return
        }
        postaw(doPostawienia, na: traf.worldTransform)
    }

    private func postaw(_ m: ModelEntity, na transform: simd_float4x4) {
        let anchor = ARAnchor(name: "oriaweld_model", transform: transform)
        arView.session.add(anchor: anchor)          // ARKit doprecyzowuje kotwicę w czasie (mniej dryfu)
        let ae = AnchorEntity(anchor: anchor)
        ae.addChild(m)
        arView.scene.addAnchor(ae)
        kotwicaAR = anchor; kotwicaEncja = ae; model = m; oczekujacyModel = nil
        zainstalujGesty()
        komunikat = "Model postawiony – skala 1:1"
    }

    /// Kalibracja 2-punktowa: przednia krawędź modelu (min X → max X przy max Z) zostaje nałożona na
    /// odcinek P1→P2 wskazany na rzeczywistym obiekcie. Skala pozostaje 1.0 – pokazujemy różnicę długości.
    private func wykonajKalibracje2P(_ p1: SIMD3<Float>, _ p2: SIMD3<Float>) {
        guard let m = model ?? oczekujacyModel else { komunikat = "Najpierw wczytaj model"; return }
        if kotwicaEncja == nil { postaw(m, na: simd_float4x4(translacja: p1)) }
        guard let kotwica = kotwicaEncja else { return }
        guard let wynik = ModelLoader.wyrownanie2P(model: m, kotwica: kotwica, p1: p1, p2: p2,
                                                   skalaZablokowana: skalaZablokowana) else {
            komunikat = "Kalibracja: punkty za blisko siebie (min. \(Int(AlignmentMath.minOdlegloscM * 1000)) mm) – powtórz"
            return
        }
        ostatniaKalibracja = wynik
        komunikat = AlignmentMath.opis(wynik)
    }

    // MARK: Zaznaczanie części, ukryj / pokaż

    private func zaznacz(_ trafiona: Entity) {
        let (encja, info) = ModelLoader.czescDlaTrafienia(trafiona, kontener: model)
        ModelLoader.podswietl(encja)
        zaznaczonaEncja = encja
        zaznaczonaCzesc = info
        zaznaczonaUkryta = false
        komunikat = "Zaznaczono: \(info.nazwaWyswietlana) – \(info.opisWymiarow)"
    }

    func odznaczCzesc() {
        ModelLoader.odznacz()
        zaznaczonaEncja = nil
        zaznaczonaCzesc = nil
        zaznaczonaUkryta = false
    }

    /// Ukrywa / pokazuje zaznaczoną część (np. przy spawaniu etapami). Ukryta część nie przyjmuje dotyku.
    func przelaczWidocznoscZaznaczonej() {
        guard let e = zaznaczonaEncja else { return }
        if e.isEnabled {
            e.isEnabled = false
            if !ukryteCzesci.contains(where: { $0 === e }) { ukryteCzesci.append(e) }
            zaznaczonaUkryta = true
            komunikat = "Ukryto: \(zaznaczonaCzesc?.nazwaWyswietlana ?? "część")"
        } else {
            e.isEnabled = true
            ukryteCzesci.removeAll { $0 === e }
            zaznaczonaUkryta = false
            komunikat = "Pokazano: \(zaznaczonaCzesc?.nazwaWyswietlana ?? "część")"
        }
        liczbaUkrytych = ukryteCzesci.count
    }

    func pokazWszystkieCzesci() {
        ukryteCzesci.forEach { $0.isEnabled = true }
        ukryteCzesci.removeAll()
        liczbaUkrytych = 0
        zaznaczonaUkryta = false
    }

    func resetuj() {
        if let a = kotwicaEncja { arView.scene.removeAnchor(a) }
        if let a = kotwicaAR { arView.session.remove(anchor: a) }
        if let m = model { m.transform = .identity; oczekujacyModel = m }
        kotwicaEncja = nil; kotwicaAR = nil; model = nil
        gestyDotyku.forEach { arView.removeGestureRecognizer($0) }; gestyDotyku.removeAll()
        trybKalibracji = false
        pokazWszystkieCzesci()
        odznaczCzesc()
        ostatniaKalibracja = nil
        komunikat = "Reset – dotknij powierzchnię, aby postawić model ponownie"
    }

    // MARK: Gesty dotykowe (tryb zapasowy, zawsze aktywny)

    private func zainstalujGesty() {
        gestyDotyku.forEach { arView.removeGestureRecognizer($0) }
        gestyDotyku.removeAll()
        guard let m = model else { return }
        var rodzaje: ARView.EntityGestures = [.translation, .rotation]
        if !skalaZablokowana { rodzaje.insert(.scale) } else { m.scale = SIMD3<Float>(repeating: 1) }
        gestyDotyku = arView.installGestures(rodzaje, for: m)
    }

    // MARK: Gesty dłoni (Vision) → model

    private func zastosujGestDloni(_ gest: GestDloni) {
        guard let m = model else { return }
        switch gest {
        case .chwytStart(let p):
            startChwytu = (m.position, m.orientation, p)
            komunikat = trybDloni == .przesun ? "Dłoń: przesuwanie" : "Dłoń: obrót"
        case .chwytRuch(let p):
            // pinchMove (maszyna stanów odfiltrowała drżenie): punkt szczypnięcia rzutowany na płaszczyznę –
            // model „jedzie” po stole za palcami
            guard let s = startChwytu else { return }
            if let traf = arView.raycast(from: p, allowing: .estimatedPlane, alignment: .horizontal).first,
               let kotwica = kotwicaEncja {
                let lokalny = kotwica.convert(position: traf.worldTransform.pozycja, from: nil)
                m.position = SIMD3<Float>(lokalny.x, s.pozycja.y, lokalny.z)
            }
        case .obrot(_, let calkowity):
            // wristRotate: obrót nadgarstka (oś ekranu skierowana w dół → znak ujemny = zgodnie z ruchem dłoni)
            guard let s = startChwytu else { return }
            m.orientation = simd_quatf(angle: -calkowity, axis: [0, 1, 0]) * s.obrot
        case .chwytKoniec:
            startChwytu = nil
            komunikat = "Dłoń: puszczono"
        }
    }

    // MARK: ARSessionDelegate

    // Delegat ARKit jest wołany na wątku głównym (delegateQueue = nil) – stąd assumeIsolated.
    nonisolated func session(_ session: ARSession, didUpdate frame: ARFrame) {
        MainActor.assumeIsolated {
            handPose.przetworz(klatka: frame, rozmiarWidoku: arView.bounds.size, orientacja: aktualnaOrientacja())
        }
    }

    nonisolated func session(_ session: ARSession, cameraDidChangeTrackingState camera: ARCamera) {
        let stan = camera.trackingState
        MainActor.assumeIsolated { ustawStan(stan) }
    }

    private func ustawStan(_ stan: ARCamera.TrackingState) {
        switch stan {
        case .normal: stanSledzenia = "Śledzenie: OK"
        case .notAvailable: stanSledzenia = "Śledzenie: niedostępne"
        case .limited(let powod):
            switch powod {
            case .excessiveMotion: stanSledzenia = "Za szybki ruch telefonu"
            case .insufficientFeatures: stanSledzenia = "Za mało szczegółów (odblaski / gładka stal)"
            case .initializing: stanSledzenia = "Inicjalizacja…"
            case .relocalizing: stanSledzenia = "Relokalizacja…"
            @unknown default: stanSledzenia = "Śledzenie ograniczone"
            }
        }
    }

    nonisolated func sessionWasInterrupted(_ session: ARSession) {
        MainActor.assumeIsolated { stanSledzenia = "Sesja przerwana" }
    }

    private func aktualnaOrientacja() -> UIInterfaceOrientation {
        (arView.window?.windowScene?.interfaceOrientation) ?? .portrait
    }
}

// MARK: - Pomocnicze

extension simd_float4x4 {
    var pozycja: SIMD3<Float> { SIMD3<Float>(columns.3.x, columns.3.y, columns.3.z) }
    init(translacja t: SIMD3<Float>) {
        self = matrix_identity_float4x4
        columns.3 = SIMD4<Float>(t.x, t.y, t.z, 1)
    }
}
