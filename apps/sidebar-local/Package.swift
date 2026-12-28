// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SidebarLocal",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "SidebarCore", targets: ["SidebarCore"]),
        .executable(name: "SidebarLocal", targets: ["SidebarLocal"]),
        .executable(name: "SidebarLocalMCP", targets: ["SidebarLocalMCP"]),
        .executable(name: "SidebarLocalDockTileHelper", targets: ["SidebarLocalDockTileHelper"]),
    ],
    targets: [
        .target(
            name: "SidebarCore",
            dependencies: [],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("CoreBluetooth"),
                .linkedFramework("CoreLocation"),
                .linkedFramework("CoreWLAN"),
                .linkedFramework("EventKit"),
                .linkedFramework("IOKit"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("QuickLookThumbnailing"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .executableTarget(
            name: "SidebarLocal",
            dependencies: ["SidebarCore"],
            resources: [
                .copy("Resources/SidebarLocal.sdef")
            ]
        ),
        .executableTarget(
            name: "SidebarLocalMCP",
            dependencies: ["SidebarCore"]
        ),
        .executableTarget(
            name: "SidebarLocalDockTileHelper",
            dependencies: []
        ),
        .testTarget(
            name: "SidebarCoreTests",
            dependencies: ["SidebarCore"]
        ),
    ]
)
