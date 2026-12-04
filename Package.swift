// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "AnyShelf",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "AnyShelf",
            path: "Sources/AnyShelf",
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("QuickLookThumbnailing"),
                .linkedFramework("ServiceManagement"),
            ]
        )
    ]
)
