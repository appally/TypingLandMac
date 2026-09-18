// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "TypeStarMac",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "TypeStarCore", targets: ["TypeStarCore"]),
        .executable(name: "TypeStar", targets: ["TypeStar"]),
    ],
    targets: [
        // 纯逻辑层：打字引擎、数据模型、课程数据。不依赖任何 UI 框架，可完整单测。
        .target(
            name: "TypeStarCore",
            resources: [
                .process("KeyboardLayouts"),
                .process("Curriculum"),
            ]
        ),
        // 应用层：SwiftUI 界面 + SpriteKit 游戏宿主（M3 起加入）。
        .executableTarget(
            name: "TypeStar",
            dependencies: ["TypeStarCore"]
        ),
        // CLT 无 XCTest 期间的零依赖测试执行器（装好 Xcode 后改用 swift test）。
        .executableTarget(
            name: "TypeStarCoreSpec",
            dependencies: ["TypeStarCore"]
        ),
        .testTarget(
            name: "TypeStarCoreTests",
            dependencies: ["TypeStarCore"]
        ),
    ],
    swiftLanguageModes: [.v5]
)
