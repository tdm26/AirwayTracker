// swift-tools-version:5.9
import PackageDescription

// Tests for the app's calculations that need no iPhone. The files in
// Sources/AppLogic are links to the real app files, not copies.
let package = Package(
    name: "AppLogic",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "AppLogic"),
        .testTarget(name: "AppLogicTests", dependencies: ["AppLogic"])
    ]
)
