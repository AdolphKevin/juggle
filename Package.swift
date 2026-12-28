// swift-tools-version:5.9
import PackageDescription
import Foundation

// 设 JG_SELFTEST=1 时编入界面自检代码；正式构建不包含。
let selfTest = ProcessInfo.processInfo.environment["JG_SELFTEST"] == "1"

let package = Package(
    name: "Juggle",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "JuggleText"),
        .target(name: "JuggleCore", dependencies: ["JuggleText"]),
        .target(name: "JuggleHooks", dependencies: ["JuggleText", "JuggleCore"]),
        // 合成声音全是算术，调试构建也要优化，否则点试听要等好几秒
        .target(name: "JuggleSound", dependencies: ["JuggleText"], swiftSettings: [.unsafeFlags(["-O"])]),
        .executableTarget(name: "juggle-cli", dependencies: ["JuggleCore", "JuggleHooks", "JuggleText"]),
        .executableTarget(
            name: "Juggle",
            dependencies: ["JuggleCore", "JuggleHooks", "JuggleSound", "JuggleText"],
            swiftSettings: selfTest ? [.define("SELFTEST")] : []
        ),
        .executableTarget(name: "EngineCheck", dependencies: ["JuggleCore", "JuggleText"]),
        .executableTarget(name: "SoundCheck", dependencies: ["JuggleSound", "JuggleText"]),
        .executableTarget(name: "TextCheck", dependencies: ["JuggleText"]),
    ]
)
