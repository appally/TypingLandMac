import Foundation

// 本目标不声明 SPM 资源（见 Package.swift），SwiftPM 不会自动生成
// Bundle.module，这里统一补一个指向应用主包的同名访问器，SwiftPM 与
// Xcode（XcodeGen 工程）两条构建路径通用。资源查找失败返回 nil，
// 调用方各自回退（如手型引导自绘剪影）。若日后恢复 resources 声明，
// 须把本定义改回 #if !SWIFT_PACKAGE 条件编译，避免与 SPM 生成的访问器重名。
private final class BundleToken {}

extension Bundle {
    static let module = Bundle(for: BundleToken.self)
}
