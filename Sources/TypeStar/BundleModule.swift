import Foundation

// SwiftPM 构建时自动生成 Bundle.module（目标含 resources 即可），
// Xcode（XcodeGen 工程）构建不会生成，这里补一个指向应用主包的同名访问器。
// SWIFT_PACKAGE 仅在 SwiftPM 编译路径下定义，两边互斥、不会重名。
#if !SWIFT_PACKAGE
private final class BundleToken {}

extension Bundle {
    static let module = Bundle(for: BundleToken.self)
}
#endif
