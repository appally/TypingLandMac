# ⚠️ 仅限本地学习 / 测试 —— 禁止随应用分发

`design/handguide/` 下的 `hand-both.svg` / `hand-left.svg` / `hand-right.svg`
提取自 edclub.com（TypingClub）的手型引导图形，版权归 TypingClub（edclub）所有。

- 用途：本仓库开发者的本地学习、效果验证与测试（`HandsOverlayView` 的手型渲染）
- 素材不在任何构建目标的资源声明内（Package.swift 的 TypeStar 目标未声明
  resources），**不存在被误打进 .app 的可能**；仓库里留档仅供本地比对与回归
- 若要以自有授权素材启用真实手型图：把替换素材放入
  `Sources/TypeStar/Resources/HandGuide/`，在 Package.swift 恢复 resources
  声明，并把 BundleModule.swift 改回 `#if !SWIFT_PACKAGE` 条件编译
- 替换方案：`HandsOverlayView` 内置了自绘贝塞尔剪影渲染（无该资源时自动回退），
  分发版功能不受影响
