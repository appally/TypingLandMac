import SwiftUI
import Carbon.HIToolbox

// MARK: - 输入法检测

/// 当前输入源是否为中文输入法（按语言属性判断，覆盖系统拼音/注音及搜狗、百度等第三方）。
/// 课程数据是 ASCII，IME 组字窗会吞掉首键且 SwiftUI onKeyPress 收不到任何事件。
func currentInputSourceIsChineseIME() -> Bool {
    guard let tisSource = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
          let raw = TISGetInputSourceProperty(tisSource, kTISPropertyInputSourceLanguages)
    else { return false }
    let languages = Unmanaged<CFArray>.fromOpaque(raw).takeUnretainedValue() as? [String] ?? []
    return languages.contains { $0.hasPrefix("zh") }
}

/// 系统输入源切换监视：中文 IME 提示条的自动收起依赖"用户切走了"这个事件。
/// DistributedNotificationCenter 与 NotificationCenter 不互通，必须独立注册观察者；
/// 同时监听"选中源变化"（⌃空格切换）与"启用源集合变化"（设置增删输入法）两个信号。
@Observable
final class InputSourceMonitor {
    static let shared = InputSourceMonitor()
    /// 每次系统输入源变化 +1，视图层用 onChange(of:) 订阅
    private(set) var changeTick = 0

    private init() {
        let bump: (Notification) -> Void = { [weak self] _ in
            DispatchQueue.main.async { self?.changeTick += 1 }
        }
        let center = DistributedNotificationCenter.default()
        // Carbon 常量以 CFString? 桥入 Swift，先解包再转名
        for cfName in [kTISNotifySelectedKeyboardInputSourceChanged,
                       kTISNotifyEnabledKeyboardInputSourcesChanged] {
            guard let cfName else { continue }
            center.addObserver(forName: Notification.Name(cfName as String),
                               object: nil, queue: .main, using: bump)
        }
    }
}
