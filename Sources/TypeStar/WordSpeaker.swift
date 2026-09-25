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

    /// 当前朗读音色：启动时挑系统里质量最高的英语音色（premium > enhanced > default，
    /// 优先 en-US）。enhanced/premium 是用户在系统设置里下载的神经网络音色，比基础音色
    /// 自然得多——听写题「读音即题目」，音色质量直接决定听写体验。
    private(set) var voice: AVSpeechSynthesisVoice?

    private init() {
        refreshVoice()
    }

    /// 重新挑选最优音色（用户在系统设置下载增强音色后，设置页 onAppear 调用刷新状态）
    func refreshVoice() {
        voice = Self.bestEnglishVoice()
    }

    /// 音色是否为增强档以上（设置页展示用；基础音色提示用户去系统下载）
    var isEnhancedVoice: Bool {
        guard let voice else { return false }
        return voice.quality == .enhanced || voice.quality == .premium
    }

    /// 遍历系统已装英语音色，按 质量 → 地区 挑最优；没有增强音色时回落系统默认。
    nonisolated static func bestEnglishVoice() -> AVSpeechSynthesisVoice? {
        let english = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") }
        let qualities: [AVSpeechSynthesisVoiceQuality] = [.premium, .enhanced, .default]
        for quality in qualities {
            if let v = english.first(where: { $0.quality == quality && $0.language == "en-US" }) {
                return v
            }
        }
        for quality in qualities {
            if let v = english.first(where: { $0.quality == quality }) {
                return v
            }
        }
        return AVSpeechSynthesisVoice(language: "en-US")
    }

    /// 朗读英文单词/例句（重复调用会打断上一次）
    func speak(_ text: String) {
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice ?? AVSpeechSynthesisVoice(language: "en-US")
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
