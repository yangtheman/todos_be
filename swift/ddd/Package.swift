// swift-tools-version:6.0
import Foundation
import PackageDescription

// One bounded context (todo) split into domain, application, and infrastructure targets.
let package = Package(
    name: "TodoDDD",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/vapor/vapor.git", from: "4.115.0"),
        .package(url: "https://github.com/swift-server/RediStack.git", from: "1.6.2"),
    ],
    targets: [
        .target(name: "TodoDomain"),
        .target(name: "TodoApplication", dependencies: ["TodoDomain"]),
        .target(name: "TodoInfrastructure", dependencies: [
            "TodoApplication",
            "TodoDomain",
            .product(name: "Vapor", package: "vapor"),
            // Only this target may import RediStack; inner targets would fail to compile.
            .product(name: "RediStack", package: "RediStack"),
        ]),
        .executableTarget(name: "App", dependencies: [
            "TodoInfrastructure",
            "TodoApplication",
            .product(name: "Vapor", package: "vapor"),
        ]),
        .testTarget(name: "TodoDomainTests", dependencies: ["TodoDomain"], swiftSettings: testSettings),
        .testTarget(name: "TodoApplicationTests", dependencies: ["TodoApplication", "TodoDomain"],
                    swiftSettings: testSettings),
        .testTarget(name: "TodoInfrastructureTests", dependencies: ["TodoInfrastructure", "TodoDomain"],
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
