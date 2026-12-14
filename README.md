# Oriaweld AR

Aplikacja iPhone (iOS 17+) do podglądu modeli 3D w rozszerzonej rzeczywistości (AR) w warsztacie. Marka: **Oriaweld**.

Stack: Swift, SwiftUI, ARKit, RealityKit, Apple Vision (gesty dłoni). Format modeli: USDZ.

## Budowanie bez Maca (GitHub Actions)
1. Zakładka **Actions** → „iOS build (Oriaweld AR)” → **Run workflow** (albo każdy push do `main`).
2. Workflow uruchamia testy logiki, buduje aplikację bez podpisu i pakuje plik **OriaweldAR.ipa**.
3. Pobierz artefakt **OriaweldAR-ipa** z zakończonego przebiegu.
4. Zainstaluj przez Sideloadly (darmowe Apple ID, podpis ważny 7 dni).

## Z Makiem
`brew install xcodegen && xcodegen generate && open OriaweldAR.xcodeproj`

## Struktura
- `project.yml` – konfiguracja XcodeGen
- `OriaweldAR/` – aplikacja (AR, gesty dłoni, ładowanie USDZ)
- `OriaweldLogika/` – czysta logika (wyrównanie 2 punktów, maszyna stanów gestów), testowana też na Linuksie (`swift test`)
- `OriaweldARTests/` – testy jednostkowe
- `OriaweldAR/Resources/Modele/` – wzorzec 500 mm i modele demo (tylko do testów)

## Obsługa
Dotknij blat, aby postawić model w skali 1:1. Jeden palec przesuwa, dwa obracają. Włącz gesty dłoni i szczypnij kciuk z palcem wskazującym, aby chwycić model. Kalibracja 2P: dotknij dwa końce prawdziwej krawędzi.
