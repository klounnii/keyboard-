// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "KlavaCore",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [.library(name: "KlavaCore", targets: ["KlavaCore"])],
    targets: [
        .target(name: "KlavaCore"),
        .executableTarget(name: "klava-eval", dependencies: ["KlavaCore"]),
        .testTarget(name: "KlavaCoreTests", dependencies: ["KlavaCore"]),
    ]
)
