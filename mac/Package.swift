// swift-tools-version:5.9
import PackageDescription

var targets: [Target] = [
    // Logica in italiano condivisa (gira anche su Linux per i test)
    .target(name: "StafirKit"),
    .systemLibrary(name: "CSQLite", path: "Sources/CSQLite"),
    // Database locale (SQLite + ricerca nel testo)
    .target(name: "StafirStore", dependencies: ["StafirKit", "CSQLite"]),
    .testTarget(name: "StafirKitTests", dependencies: ["StafirKit", "StafirStore"]),
]
var products: [Product] = [
    .library(name: "StafirKit", targets: ["StafirKit"]),
    .library(name: "StafirStore", targets: ["StafirStore"]),
]
#if os(macOS)
// L'app per Mac (SwiftUI + Apple Vision + Core ML)
targets.append(.executableTarget(name: "StafirMac", dependencies: ["StafirKit", "StafirStore"],
                                 swiftSettings: [.unsafeFlags(["-Ounchecked"], .when(configuration: .release))]))
products.append(.executable(name: "StafirMac", targets: ["StafirMac"]))
#endif

let package = Package(
    name: "Stafir",
    platforms: [.macOS(.v14)],
    products: products,
    targets: targets
)
