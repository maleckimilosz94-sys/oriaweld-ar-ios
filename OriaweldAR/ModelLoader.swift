//  ModelLoader.swift
//  Oriaweld AR – wczytywanie USDZ, stawianie spodu na Y = 0, kolizje do zaznaczania części,
//  wyrównanie 1:1 (skala zablokowana) i kalibracja 2-punktowa (matematyka: OriaweldLogika/AlignmentMath),
//  zaznaczanie pojedynczej części z nazwą i wymiarami w mm (OriaweldLogika/CzesciModelu) + ukryj/pokaż.

import Foundation
import RealityKit
import UIKit
import OriaweldLogika

enum ModelLoaderBlad: LocalizedError {
    case brakDostepu
    case pustyModel
    var errorDescription: String? {
        switch self {
        case .brakDostepu: return "Brak dostępu do pliku (Pliki/iCloud)."
        case .pustyModel: return "Plik nie zawiera geometrii."
        }
    }
}

@MainActor
enum ModelLoader {

    /// Grupa kolizji dla pojedynczych części (zaznaczanie dotknięciem).
    static let grupaCzesci = CollisionGroup(rawValue: 1 << 1)
    /// Płaskie siatki (etykiety wymiarów) cieńsze niż to – pomijane przy wyznaczaniu spodu.
    static let minGruboscBrylyM: Float = 0.0005

    // MARK: Źródła plików

    /// Plik z katalogu „Modele” w pakiecie aplikacji (folder reference z project.yml).
    static func urlZasobu(nazwa: String) -> URL? {
        Bundle.main.url(forResource: nazwa, withExtension: "usdz", subdirectory: "Modele")
            ?? Bundle.main.url(forResource: nazwa, withExtension: "usdz")
    }

    static func modeleWPakiecie() -> [String] {
        let urls = Bundle.main.urls(forResourcesWithExtension: "usdz", subdirectory: "Modele") ?? []
        return urls.map { $0.deletingPathExtension().lastPathComponent }.sorted()
    }

    /// Pliki spoza aplikacji (Pliki, AirDrop, udostępnianie) – dostęp security-scoped + kopia lokalna.
    static func skopiujDoTymczasowych(_ url: URL) throws -> URL {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let cel = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("usdz")
        var bladKoordynacji: NSError?
        var bladKopii: Error?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [.withoutChanges], error: &bladKoordynacji) { czytany in
            do { try FileManager.default.copyItem(at: czytany, to: cel) } catch { bladKopii = error }
        }
        if let e = bladKoordynacji { throw e }
        if let e = bladKopii { throw e }
        guard FileManager.default.fileExists(atPath: cel.path) else { throw ModelLoaderBlad.brakDostepu }
        return cel
    }

    // MARK: Wczytanie

    /// Zwraca kontener `ModelEntity` (cel gestów) z zachowaną hierarchią części w środku.
    /// Spód bryły leży na Y = 0, środek w X/Z w zerze, skala 1.0 (metersPerUnit = 1 → 1 jednostka = 1 m).
    static func wczytajUSDZ(_ url: URL) async throws -> ModelEntity {
        let zawartosc: Entity
        if #available(iOS 18.0, *) {
            zawartosc = try await Entity(contentsOf: url)
        } else {
            zawartosc = try Entity.load(contentsOf: url)      // zachowuje hierarchię (w odróżnieniu od loadModel)
        }

        let kontener = ModelEntity()
        kontener.name = "oriaweld_model"
        kontener.addChild(zawartosc)

        // 1) Spód na Y = 0 (bez płaskich etykiet wymiarowych, które w eksporcie zwisają do −13 mm)
        guard let obrys = obrysBryly(zawartosc, wzgledem: kontener) else { throw ModelLoaderBlad.pustyModel }
        zawartosc.position -= SIMD3<Float>((obrys.min.x + obrys.max.x) / 2, obrys.min.y, (obrys.min.z + obrys.max.z) / 2)

        // 2) Kolizje: części (zaznaczanie) + kontener (gesty dotyku i dłoni)
        dodajKolizjeCzesci(zawartosc)
        let calosc = kontener.visualBounds(relativeTo: kontener)
        kontener.collision = CollisionComponent(
            shapes: [ShapeResource.generateBox(size: calosc.extents).offsetBy(translation: calosc.center)],
            mode: .default,
            filter: CollisionFilter(group: .default, mask: .all))

        // 3) Skala 1:1 zablokowana
        kontener.scale = SIMD3<Float>(repeating: 1)
        return kontener
    }

    /// Obrys brył (pomija siatki płaskie, np. etykiety) w układzie `wzgledem`.
    static func obrysBryly(_ e: Entity, wzgledem: Entity) -> BoundingBox? {
        var wynik: BoundingBox?
        func odwiedz(_ x: Entity) {
            if let me = x as? ModelEntity, me.model != nil {
                let b = me.visualBounds(recursive: false, relativeTo: wzgledem)
                let ext = b.extents
                if min(ext.x, min(ext.y, ext.z)) >= minGruboscBrylyM {
                    wynik = wynik.map { $0.union(b) } ?? b
                }
            }
            x.children.forEach(odwiedz)
        }
        odwiedz(e)
        return wynik ?? {
            let b = e.visualBounds(relativeTo: wzgledem)
            return b.isEmpty ? nil : b
        }()
    }

    static func dodajKolizjeCzesci(_ e: Entity) {
        func odwiedz(_ x: Entity) {
            if let me = x as? ModelEntity, let mesh = me.model?.mesh {
                me.collision = CollisionComponent(
                    shapes: [ShapeResource.generateConvex(from: mesh)],
                    mode: .trigger,
                    filter: CollisionFilter(group: grupaCzesci, mask: .all))
            }
            x.children.forEach(odwiedz)
        }
        odwiedz(e)
    }

    // MARK: Zaznaczenie części

    private static var oryginalneMaterialy: [ObjectIdentifier: (encja: ModelEntity, materialy: [RealityKit.Material])] = [:]

    /// Z dotkniętej siatki wybiera encję części (pierwszy przodek o czytelnej nazwie, np. "czesc_0")
    /// i liczy jej wymiary w układzie modelu (mm, skala 1:1).
    static func czescDlaTrafienia(_ trafiona: Entity, kontener: Entity?) -> (encja: Entity, info: InfoCzesci) {
        var lancuch: [Entity] = []
        var x: Entity? = trafiona
        while let e = x, e !== kontener {
            lancuch.append(e)
            x = e.parent
        }
        let nazwa = CzesciModelu.nazwaCzesci(lancuch: lancuch.map(\.name))
        let encja = lancuch.first { $0.name == nazwa && nazwa != nil } ?? trafiona
        let obrys = encja.visualBounds(recursive: true, relativeTo: kontener ?? encja)
        let info = InfoCzesci(nazwaTechniczna: nazwa ?? (trafiona.name.isEmpty ? "część" : trafiona.name),
                              wymiaryM: obrys.extents)
        return (encja, info)
    }

    /// Podświetla całą część (wszystkie siatki w jej poddrzewie) na pomarańczowo; poprzednie zaznaczenie znika.
    static func podswietl(_ czesc: Entity) {
        odznacz()
        let pomaranczowy = UnlitMaterial(color: UIColor(red: 0.98, green: 0.45, blue: 0.09, alpha: 1))
        func odwiedz(_ x: Entity) {
            if let me = x as? ModelEntity, var model = me.model {
                oryginalneMaterialy[ObjectIdentifier(me)] = (me, model.materials)
                model.materials = [RealityKit.Material](repeating: pomaranczowy, count: max(1, model.materials.count))
                me.model = model
            }
            x.children.forEach(odwiedz)
        }
        odwiedz(czesc)
    }

    /// Przywraca oryginalne materiały zaznaczonej części.
    static func odznacz() {
        for (_, wpis) in oryginalneMaterialy {
            if var model = wpis.encja.model {
                model.materials = wpis.materialy
                wpis.encja.model = model
            }
        }
        oryginalneMaterialy.removeAll()
    }

    // MARK: Wyrównanie 1:1 i kalibracja 2-punktowa

    /// Nakłada przednią krawędź modelu (lewy-przód → prawy-przód, Y = 0) na odcinek P1→P2 (świat).
    /// Matematyka: AlignmentMath (czysta, testowana). Skala zablokowana: tylko pozycja + obrót wokół pionu;
    /// zwraca zmierzoną vs nominalną długość krawędzi (błąd skali ARKit w mm). nil = punkty za blisko.
    static func wyrownanie2P(model: ModelEntity, kotwica: Entity, p1: SIMD3<Float>, p2: SIMD3<Float>,
                             skalaZablokowana: Bool) -> WynikWyrownania2P? {
        let b = model.visualBounds(relativeTo: model)               // lokalnie, skala 1
        let lewyPrzod = SIMD3<Float>(b.min.x, 0, b.max.z)
        let dlugoscModelu = b.max.x - b.min.x

        let a = kotwica.convert(position: p1, from: nil)
        let c = kotwica.convert(position: p2, from: nil)
        let zmierzone = AlignmentMath.odlegloscPozioma(a, c)
        let s: Float = skalaZablokowana ? 1.0 : (zmierzone / max(dlugoscModelu, 0.001))
        guard let w = AlignmentMath.wyrownaj(p1: a, p2: c, punktModeluP1: lewyPrzod,
                                             nominalnaDlugoscM: dlugoscModelu, skala: s) else { return nil }
        model.scale = SIMD3<Float>(repeating: s)
        model.orientation = simd_quatf(angle: w.katY, axis: [0, 1, 0])
        model.position = w.pozycja
        return w
    }
}
