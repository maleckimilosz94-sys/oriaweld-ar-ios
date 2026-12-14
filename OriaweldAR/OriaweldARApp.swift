//  OriaweldARApp.swift
//  Oriaweld AR – punkt wejścia aplikacji (SwiftUI).
//  Odbiera pliki .usdz z arkusza udostępniania, aplikacji Pliki i AirDrop (onOpenURL).

import SwiftUI

@main
struct OriaweldARApp: App {
    @StateObject private var scena = ARSceneController()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(scena)
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    // „Otwórz w Oriaweld AR” z Plików / udostępniania / AirDrop
                    guard url.pathExtension.lowercased() == "usdz" else {
                        scena.komunikat = "Obsługiwane są tylko pliki .usdz"
                        return
                    }
                    scena.wczytajZewnetrzny(url)
                }
        }
    }
}
