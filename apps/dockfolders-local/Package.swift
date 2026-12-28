// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DockFoldersLocal",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "DockFoldersCore", targets: ["DockFoldersCore"]),
        .executable(name: "DockFoldersLocal", targets: ["DockFoldersLocal"]),
    ],
    targets: [
        .target(
            name: "DockFoldersCore",
            dependencies: [],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
                .linkedFramework("QuickLookThumbnailing"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .executableTarget(
            name: "DockFoldersLocal",
            dependencies: ["DockFoldersCore"]
        ),
        .testTarget(
            name: "DockFoldersCoreTests",
            dependencies: ["DockFoldersCore"]
        ),
    ]
)
