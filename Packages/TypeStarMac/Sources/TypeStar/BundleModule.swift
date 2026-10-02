import Foundation

// 2026-09-25：TypeStar 目标恢复声明 Resources（手型引导素材，本地学习/测试用，
// 见 Resources/HandGuide/README.md 与 docs/handguide-assets.md）。SPM 会自动
// 生成 Bundle.module 访问器，本文件只在 Xcode（XcodeGen 工程）路径下编译——
// 那条路径把素材直接打进应用主包，Bundle.module 指向主包即可命中。
#if !SWIFT_PACKAGE
private final class BundleToken {}

extension Bundle {
    static let module = Bundle(for: BundleToken.self)
}
#endif
