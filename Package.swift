// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Volta",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Volta",
            path: "Sources/Volta",
            linkerSettings: [
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("ServiceManagement"),
            ]
        )
    ]
)
