//  ContentView.swift
//  Oriaweld AR – prosty, warsztatowy interfejs (duże przyciski, obsługa w rękawicach).

import SwiftUI
import UniformTypeIdentifiers
import OriaweldLogika

struct ContentView: View {
    @EnvironmentObject var scena: ARSceneController
    @State private var pokazImport = false
    @State private var pokazModele = false

    private let cyjan = Color(red: 0.13, green: 0.83, blue: 0.93)
    private let pomaranczowy = Color(red: 0.98, green: 0.45, blue: 0.09)

    var body: some View {
        ZStack {
            ARSessionView().ignoresSafeArea()

            VStack(spacing: 10) {
                // Pasek stanu
                VStack(spacing: 4) {
                    Text("ORIAWELD AR").font(.caption.weight(.semibold)).tracking(3).foregroundStyle(cyjan)
                    Text(scena.komunikat).font(.callout).multilineTextAlignment(.center)
                    HStack(spacing: 12) {
                        Label(scena.stanSledzenia, systemImage: "location.viewfinder")
                        if scena.maLiDAR { Label("LiDAR", systemImage: "dot.radiowaves.left.and.right") }
                        if scena.gestyDloniWlaczone {
                            Label(scena.dlonWidoczna ? "Dłoń: widać" : "Dłoń: brak",
                                  systemImage: scena.dlonWidoczna ? "hand.raised.fill" : "hand.raised.slash")
                        }
                    }
                    .font(.caption2).foregroundStyle(.secondary)
                }
                .padding(12)
                .frame(maxWidth: .infinity)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))

                // Wynik ostatniej kalibracji 2-punktowej (błąd skali ARKit w mm)
                if let k = scena.ostatniaKalibracja {
                    HStack(spacing: 8) {
                        Image(systemName: "ruler")
                        Text("Skala: \(AlignmentMath.pl(k.bladMM, miejsca: 1, znak: true)) mm (\(AlignmentMath.pl(k.bladProcent, miejsca: 2, znak: true)) %) – \(k.ocena.rawValue)")
                            .monospacedDigit()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(kolorOceny(k.ocena))
                    .padding(8)
                    .background(.ultraThinMaterial, in: Capsule())
                }

                Spacer()

                // Zaznaczona część: nazwa, wymiary, ukryj / pokaż
                if let c = scena.zaznaczonaCzesc {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Image(systemName: c.pomocnicza ? "ruler" : "cube.transparent").foregroundStyle(pomaranczowy)
                            Text(c.nazwaWyswietlana).font(.headline)
                            Spacer()
                            Button { scena.odznaczCzesc() } label: { Image(systemName: "xmark.circle.fill").font(.title3) }
                                .accessibilityLabel("Odznacz część")
                        }
                        Text(c.opisWymiarow).font(.callout).monospacedDigit()
                        HStack(spacing: 10) {
                            przycisk(scena.zaznaczonaUkryta ? "Pokaż" : "Ukryj",
                                     scena.zaznaczonaUkryta ? "eye" : "eye.slash",
                                     kolor: pomaranczowy) { scena.przelaczWidocznoscZaznaczonej() }
                            if scena.liczbaUkrytych > 0 {
                                przycisk("Pokaż wszystkie (\(scena.liczbaUkrytych))", "eye.circle") { scena.pokazWszystkieCzesci() }
                            }
                        }
                    }
                    .padding(12)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                } else if scena.liczbaUkrytych > 0 {
                    przycisk("Pokaż ukryte części (\(scena.liczbaUkrytych))", "eye.circle") { scena.pokazWszystkieCzesci() }
                }

                // Przełączniki
                VStack(spacing: 8) {
                    Toggle(isOn: $scena.gestyDloniWlaczone) { Label("Gesty dłoni (szczypnięcie)", systemImage: "hand.pinch") }
                    if scena.gestyDloniWlaczone {
                        Picker("Tryb dłoni", selection: $scena.trybDloni) {
                            ForEach(TrybDloni.allCases) { Text($0.rawValue).tag($0) }
                        }.pickerStyle(.segmented)
                    }
                    Toggle(isOn: $scena.skalaZablokowana) { Label("Skala zablokowana 1:1", systemImage: "lock") }
                }
                .tint(cyjan)
                .padding(12)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))

                // Przyciski
                HStack(spacing: 10) {
                    przycisk("Plik USDZ", "folder") { pokazImport = true }
                    przycisk("Modele", "cube") { pokazModele = true }
                    przycisk(scena.trybKalibracji ? "Anuluj" : "Kalibracja 2P", "ruler",
                             kolor: scena.trybKalibracji ? pomaranczowy : cyjan) { scena.trybKalibracji.toggle() }
                    przycisk("Reset", "arrow.counterclockwise") { scena.resetuj() }
                }
                Text("Model: \(scena.nazwaModelu)").font(.caption2).foregroundStyle(.secondary)
            }
            .padding()
        }
        .fileImporter(isPresented: $pokazImport, allowedContentTypes: [UTType.usdz]) { wynik in
            if case .success(let url) = wynik { scena.wczytajZewnetrzny(url) }
            else if case .failure(let e) = wynik { scena.komunikat = "Import: \(e.localizedDescription)" }
        }
        .confirmationDialog("Modele w aplikacji", isPresented: $pokazModele, titleVisibility: .visible) {
            ForEach(ModelLoader.modeleWPakiecie(), id: \.self) { nazwa in
                Button(nazwa) { scena.wczytajZPakietu(nazwa: nazwa) }
            }
            Button("Anuluj", role: .cancel) {}
        }
    }

    private func kolorOceny(_ o: OcenaWyrownania) -> Color {
        switch o {
        case .dobra: return .green
        case .uwaga: return .yellow
        case .zla: return .red
        }
    }

    private func przycisk(_ tytul: String, _ ikona: String, kolor: Color? = nil, akcja: @escaping () -> Void) -> some View {
        Button(action: akcja) {
            VStack(spacing: 4) {
                Image(systemName: ikona).font(.title3)
                Text(tytul).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 56)                 // duże pola dotyku (rękawice)
        }
        .buttonStyle(.borderedProminent)
        .tint((kolor ?? cyjan).opacity(0.85))
    }
}
