// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HDHomeRunLegacySetup",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "hdhr-legacy", targets: ["hdhr-legacy"]),
        .library(name: "HDHRScan", targets: ["HDHRScan"]),
        .library(name: "HDHRDevice", targets: ["HDHRDevice"]),
        .library(name: "HDHRRegistration", targets: ["HDHRRegistration"]),
    ],
    targets: [
        // Pure parsing and models. No I/O.
        .target(name: "HDHRScan"),
        // Hardware communication (hdhomerun_config during prototyping, device HTTP).
        .target(name: "HDHRDevice", dependencies: ["HDHRScan"]),
        // Lineup payload construction and SiliconDust cloud client.
        .target(name: "HDHRRegistration", dependencies: ["HDHRScan"]),
        // Presentation: command line interface.
        .executableTarget(
            name: "hdhr-legacy",
            dependencies: ["HDHRScan", "HDHRDevice", "HDHRRegistration"]
        ),
        .testTarget(name: "HDHRScanTests", dependencies: ["HDHRScan"], path: "tests/HDHRScanTests"),
        .testTarget(name: "HDHRDeviceTests", dependencies: ["HDHRDevice"], path: "tests/HDHRDeviceTests"),
        .testTarget(
            name: "HDHRRegistrationTests",
            dependencies: ["HDHRRegistration", "HDHRScan"],
            path: "tests/HDHRRegistrationTests"
        ),
    ]
)
