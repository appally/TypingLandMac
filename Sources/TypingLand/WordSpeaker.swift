import AVFoundation
import Observation

/// 单词发音（AVSpeechSynthesizer，完全离线）。听写模式自动朗读 + 手动 🔊 重听共用。
/// 主线程隔离：isSpeaking 是 @Observable 状态，必须只在 UI 线程被读写。
@MainActor
@Observable
final class WordSpeaker {
    static let shared = WordSpeaker()

    private let synthesizer = AVSpeechSynthesizer()

    /// 是否正在朗读（驱动 🔊 按钮的动画态）
    private(set) var isSpeaking = false

    private init() {}

    /// 朗读英文单词/例句（重复调用会打断上一次）
    func speak(_ text: String) {
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = 0.44 * AVSpeechUtteranceMaximumSpeechRate
        synthesizer.speak(utterance)
        // 合成器无跨版本可靠的完成回调，按短语长度估算朗读时长复位按钮态
        isSpeaking = true
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0.8, Double(text.count) * 0.09)))
            self?.isSpeaking = false
        }
    }
}
