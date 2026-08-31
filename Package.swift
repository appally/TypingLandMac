// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "TypingLandMac",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "TypingLandCore", targets: ["TypingLandCore"]),
        .executable(name: "TypingLand", targets: ["TypingLand"]),
    ],
    targets: [
        // 纯逻辑层：打字引擎、数据模型、课程数据。不依赖任何 UI 框架，可完整单测。
        .target(
            name: "TypingLandCore",
            resources: [
                .process("KeyboardLayouts"),
                .process("Curriculum"),
            ]
        ),
        // 应用层：SwiftUI 界面 + SpriteKit 游戏宿主（M3 起加入）。
        .executableTarget(
            name: "TypingLand",
            dependencies: ["TypingLandCore"]
        ),
        // CLT 无 XCTest 期间的零依赖测试执行器（装好 Xcode 后改用 swift test）。
        .executableTarget(
            name: "TypingLandCoreSpec",
            dependencies: ["TypingLandCore"]
        ),
        .testTarget(
            name: "TypingLandCoreTests",
            dependencies: ["TypingLandCore"]
        ),
    ],
    swiftLanguageModes: [.v5]
)
