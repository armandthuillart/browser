// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "ArcCoreClient", platforms: [.macOS(.v13)],
    products: [.library(name: "ArcCoreClient", targets: ["ArcCoreClient"]),
               .executable(name: "ArcCoreProbe", targets: ["ArcCoreProbe"])],
    targets: [.target(name: "ArcCoreClient"),
              .executableTarget(name: "ArcCoreProbe", dependencies: ["ArcCoreClient"]),
              .testTarget(name: "ArcCoreClientTests", dependencies: ["ArcCoreClient"])])
