// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SnatchCam",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "SnatchCore", targets: ["SnatchCore"]),
        .executable(name: "snatch", targets: ["snatch"]),
        .executable(name: "SnatchCam", targets: ["SnatchCam"]),
    ],
    dependencies: [
        .package(url: "https://github.com/getsentry/sentry-cocoa", from: "9.16.0"),
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.9.0"),
    ],
    targets: [
        .target(name: "SnatchCore"),
        .executableTarget(
            name: "snatch",
            dependencies: ["SnatchCore"],
            exclude: ["Info.plist"],
            linkerSettings: [
                // Embed an Info.plist so TCC shows usage strings for camera, mic and system audio.
                .unsafeFlags(["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__info_plist", "-Xlinker", "Sources/snatch/Info.plist"]),
            ]
        ),
        // The macOS app (SwiftUI). scripts/build-app.sh wraps the binary into "Snatch Cam.app".
        .executableTarget(
            name: "SnatchCam",
            dependencies: ["SnatchCore", .product(name: "Sentry", package: "sentry-cocoa"), .product(name: "Sparkle", package: "Sparkle")],
            // Where the app bundle keeps Sparkle.framework.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "SnatchCoreTests", dependencies: ["SnatchCore"]),
        // Runs the built `snatch` as its users do: arguments in, output and exit status out.
        .testTarget(name: "SnatchCLITests", dependencies: ["snatch"]),
        .testTarget(name: "SnatchCamTests", dependencies: ["SnatchCam", "SnatchCore"]),
    ],
    swiftLanguageModes: [.v5]
)
