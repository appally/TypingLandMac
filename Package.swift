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
        // Resources/HandGuide：手型引导素材（见目录 README —— 仅限本地学习/测试，
        // 分发前必须删除或替换；缺失时 HandsOverlayView 自动回退自绘剪影）
        .executableTarget(
            name: "TypeStar",
            dependencies: ["TypeStarCore"],
            resources: [.process("Resources")]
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
