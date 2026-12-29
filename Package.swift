// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AndroidPane",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "AndroidPane", targets: ["AndroidPane"])
    ],
    dependencies: [
        .package(url: "https://github.com/grpc/grpc-swift-2.git", from: "2.0.0"),
        .package(url: "https://github.com/grpc/grpc-swift-nio-transport.git", from: "2.0.0"),
    ],
    targets: [
        .executableTarget(
            name: "AndroidPane",
            dependencies: [
                .product(name: "GRPCCore", package: "grpc-swift-2"),
                .product(name: "GRPCNIOTransportHTTP2", package: "grpc-swift-nio-transport"),
            ],
            path: "Sources/AndroidPane",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
