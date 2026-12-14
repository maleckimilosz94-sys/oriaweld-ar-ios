// swift-tools-version:5.9
// Oriaweld AR – pakiet SwiftPM tylko do testów czystej logiki (bez Maca / Xcode, np. na Linuksie):
//   swift test   (w katalogu app/)
// Aplikację iOS buduje project.yml (XcodeGen) – ten plik jej nie dotyczy.
import PackageDescription

let package = Package(
    name: "OriaweldLogika",
    products: [.library(name: "OriaweldLogika", targets: ["OriaweldLogika"])],
    targets: [
        .target(name: "OriaweldLogika", path: "OriaweldLogika"),
        .testTarget(name: "OriaweldARTests", dependencies: ["OriaweldLogika"], path: "OriaweldARTests")
    ]
)
