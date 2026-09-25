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
        // 注意：本目标不声明任何 SPM 资源，Bundle.module 由 BundleModule.swift
        // 提供（指向应用主包）。手型引导素材提取自 TypingClub、禁止随应用分发
        // （见 docs/handguide-assets.md），存放在仓库 design/handguide/ 仅供本地
        // 学习/测试；运行时缺失由 HandsOverlayView 自动回退自绘剪影。若日后以
        // 自有授权素材替换，放回 Sources/TypeStar/Resources 并在此恢复
        // resources 声明，同时把 BundleModule.swift 改回 #if !SWIFT_PACKAGE 条件编译。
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
