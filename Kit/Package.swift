// swift-tools-version:5.9
// MorrowKit: everything that isn't UI. It builds on iOS 15 for the app, and on Linux so the logic can be tested
// without a Mac (`make kit-test`).
import PackageDescription

let package = Package(
    name: "MorrowKit",
    platforms: [.iOS(.v15), .macOS(.v12)],
    products: [.library(name: "MorrowKit", targets: ["MorrowKit"])],
    targets: [
        .target(name: "MorrowKit"),
        .testTarget(name: "MorrowKitTests", dependencies: ["MorrowKit"], resources: [.copy("Fixtures")]),
    ],
    swiftLanguageVersions: [.v5]
)
