// swift-tools-version: 6.0
import PackageDescription
import Foundation

let rustLibrary = ProcessInfo.processInfo.environment["TORRENTCAPITAL_RUST_LIB_DIR"] ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/TorrentCapitalBuild/rust/release").path

let package = Package(
    name: "TorrentCapital",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "TorrentCapital", targets: ["TorrentCapital"])],
    dependencies: [.package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1")],
    targets: [
        .systemLibrary(name: "TorrentCapitalBridge", path: "Bridge"),
        .executableTarget(
            name: "TorrentCapital", dependencies: ["TorrentCapitalBridge", .product(name: "Sparkle", package: "Sparkle")], path: "Sources/TorrentCapital",
            linkerSettings: [.unsafeFlags(["-L", rustLibrary, "-ltorrentcapital_engine", "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        )
    ],
    swiftLanguageModes: [.v5]
)
