// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Sigils",
    products: [
        .executable(name: "sigils", targets: ["SigilsCLI"]),
        .library(name: "Sigils", targets: ["Sigils"]),
        .library(name: "SigilsSpecRunner", targets: ["SigilsSpecRunner"]),
    ],
    dependencies: [
        .package(url: "https://github.com/jpsim/Yams.git", from: "6.0.0"),
    ],
    targets: [
        .target(
            name: "Sigils",
            dependencies: [.product(name: "Yams", package: "Yams")],
            resources: [.copy("Resources/Grimoire")]
        ),
        .target(
            name: "SigilsSpecRunner",
            dependencies: ["Sigils", .product(name: "Yams", package: "Yams")]
        ),
        .executableTarget(
            name: "SigilsCLI",
            dependencies: ["Sigils", "SigilsCLICore", "SigilsSpecRunner"]
        ),
        .target(
            name: "SigilsCLICore",
            dependencies: []
        ),
        .testTarget(name: "SigilsTests", dependencies: ["Sigils", "SigilsSpecRunner"]),
        .testTarget(name: "SigilsCLICoreTests", dependencies: ["SigilsCLICore"]),
    ]
)
