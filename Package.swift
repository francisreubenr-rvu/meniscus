// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "TakeOff",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "TakeOff",
            path: "Sources/TakeOff",
            linkerSettings: [
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("ServiceManagement"),
            ]
        )
    ]
)
