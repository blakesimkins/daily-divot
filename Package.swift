// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DivotCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "DivotCore", targets: ["DivotCore"]),
    ],
    targets: [
        .target(name: "DivotCore"),
        .testTarget(
            name: "DivotCoreTests",
            dependencies: ["DivotCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
