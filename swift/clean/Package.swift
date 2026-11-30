// swift-tools-version:6.0
import Foundation
import PackageDescription

// Each layer is its own target. A target can only import the targets listed in
// its `dependencies`, so the compiler rejects any import that points outward.
let package = Package(
    name: "TodoClean",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/vapor/vapor.git", from: "4.115.0"),
        .package(url: "https://github.com/swift-server/RediStack.git", from: "1.6.2"),
    ],
    targets: [
        .target(name: "Entities"),
        .target(name: "UseCases", dependencies: ["Entities"]),
        .target(name: "Adapters", dependencies: [
            "UseCases",
            "Entities",
            .product(name: "Vapor", package: "vapor"),
            // Only this target may import RediStack; inner targets would fail to compile.
            .product(name: "RediStack", package: "RediStack"),
        ]),
        .executableTarget(name: "App", dependencies: [
            "Adapters",
            "UseCases",
            .product(name: "Vapor", package: "vapor"),
        ]),
        .testTarget(name: "EntitiesTests", dependencies: ["Entities"], swiftSettings: testSettings),
        .testTarget(name: "UseCasesTests", dependencies: ["UseCases", "Entities"], swiftSettings: testSettings),
        .testTarget(name: "AdaptersTests", dependencies: ["Adapters", "UseCases", "Entities"],
                    swiftSettings: testSettings),
    ]
)

// With only the Command Line Tools installed (no Xcode), the swift-testing macro
// plugin sits in plugins/testing/, which the compiler doesn't search, so `@Test`
// fails to expand. Point the compiler at it in that case only.
var testSettings: [SwiftSetting] {
    let developerDir = ProcessInfo.processInfo.environment["DEVELOPER_DIR"]
        ?? (try? FileManager.default.destinationOfSymbolicLink(atPath: "/var/db/xcode_select_link"))
    guard let developerDir, developerDir.hasSuffix("CommandLineTools") else { return [] }
    let plugins = developerDir + "/usr/lib/swift/host/plugins/testing"
    guard FileManager.default.fileExists(atPath: plugins) else { return [] }
    return [.unsafeFlags(["-plugin-path", plugins])]
}
