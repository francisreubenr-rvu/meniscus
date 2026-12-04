// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Meniscus",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Meniscus",
            path: "Sources/Meniscus",
            linkerSettings: [
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("ServiceManagement"),
            ]
        )
    ]
)
