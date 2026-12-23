// swift-tools-version:5.9
import PackageDescription
import Foundation

// 设 JG_SELFTEST=1 时编入界面自检代码；正式构建不包含。
let selfTest = ProcessInfo.processInfo.environment["JG_SELFTEST"] == "1"

let package = Package(
    name: "Juggle",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "JuggleCore"),
        .target(name: "JuggleHooks"),
        .executableTarget(name: "juggle-cli", dependencies: ["JuggleHooks"]),
        .executableTarget(
            name: "Juggle",
            dependencies: ["JuggleCore", "JuggleHooks"],
            swiftSettings: selfTest ? [.define("SELFTEST")] : []
        ),
        .executableTarget(name: "EngineCheck", dependencies: ["JuggleCore"]),
    ]
)
