// swift-tools-version: 6.2
// Canvas API client, data types and token storage shared by the iPhone and Mac app.

import PackageDescription

let package = Package(
    name: "CanvasKit",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "CanvasKit", targets: ["CanvasKit"]),
        // A debug tool for developers, not part of the app: `swift run grade-check`.
        .executable(name: "grade-check", targets: ["GradeCheckTool"])
    ],
    targets: [
        .target(name: "CanvasKit"),
        .executableTarget(name: "GradeCheckTool", dependencies: ["CanvasKit"]),
        .testTarget(name: "CanvasKitTests", dependencies: ["CanvasKit"])
    ]
)
