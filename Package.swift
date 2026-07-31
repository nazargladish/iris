// swift-tools-version:5.5
import PackageDescription

let package = Package(
    name: "iris",
    platforms: [.macOS(.v11)],
    products: [
        .executable(name: "iris", targets: ["iris"])
    ],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", from: "1.2.0")
    ],
    targets: [
        .executableTarget(
            name: "iris",
            dependencies: ["SwiftTerm"],
            path: "Sources"
        )
    ]
)
