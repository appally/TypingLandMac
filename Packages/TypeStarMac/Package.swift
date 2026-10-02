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
                .process("BuiltinPacks"),
                .process("WordFrequency"),
            ]
        ),
        // 应用层：SwiftUI 界面 + SpriteKit 游戏宿主（M3 起加入）。
        // Resources/HandGuide：TypingClub 手型 SVG，本地开发常驻（版权见目录
        // README 与 docs/handguide-assets.md）；分发安全由 build-app.sh 保证——
        // 组装 .app 时自动剔除该目录，运行时回退自绘剪影。本地留档另存
        // LocalAssets/HandGuide/ 与 design/handguide/。
        .executableTarget(
            name: "TypeStar",
            dependencies: ["TypeStarCore"],
            resources: [.copy("Resources")]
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
        // 应用层测试：GameScoreKit 记分公式等纯逻辑（@testable import TypeStar）
        .testTarget(
            name: "TypeStarAppTests",
            dependencies: ["TypeStar"]
        ),
    ],
    swiftLanguageModes: [.v5]
)
