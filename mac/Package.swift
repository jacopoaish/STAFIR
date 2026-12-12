// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Stafir",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "StafirKit", targets: ["StafirKit"]),
        .library(name: "StafirStore", targets: ["StafirStore"]),
    ],
    targets: [
        // Logica in italiano condivisa (gira anche su Linux per i test)
        .target(name: "StafirKit"),
        .systemLibrary(name: "CSQLite", path: "Sources/CSQLite"),
        // Database locale (SQLite + ricerca nel testo)
        .target(name: "StafirStore", dependencies: ["StafirKit", "CSQLite"]),
        .testTarget(name: "StafirKitTests", dependencies: ["StafirKit", "StafirStore"]),
    ]
)
