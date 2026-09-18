import AVFoundation

/// 程序化合成音效引擎：零音频文件，全部用 AVAudioPCMBuffer 实时生成。
/// 好处：无授权负担、体积为零、参数（音高/时长/包络）可随游戏状态变化——
/// 例如连击正确时音高逐步上扬。
final class SoundEngine {

    static let shared = SoundEngine()

    // MARK: 音效语义

    enum Effect {
        /// 正确键。streak 为连击数（音高随连击上扬，一个八度封顶）
        case correct(streak: Int)
        case wrong
        /// 每 10 连击的里程碑小琶音（升调封顶后给个新刺激，拉住注意力）
        case comboMilestone
        /// 单元完成：按游戏形式给不同音色
        case unitComplete(GameKind)
        case sessionComplete
    }

    private enum Wave {
        case sine          // 圆润（叠加少量二次谐波）
        case square        // 低沉刺耳（错误）
        case noise         // 噪声（爆裂/敲击）
    }

    private struct Note {
        let t: Double            // 起始时间（秒）
        let dur: Double
        let f0: Float            // 起始频率
        var f1: Float?           // 滑音目标
        let amp: Float
        let wave: Wave
        var decay: Double = 3    // 包络衰减幂
    }

    // MARK: 状态

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private let sampleRate: Double = 44_100
    private var prepared = false

    private static let enabledKey = "TypingLand.soundEnabled"

    var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.enabledKey)
            // 静音时真正停掉 engine：持续 running 会占住音频 HAL 通道，阻止 CPU 深睡
            if !newValue { shutdown() }
        }
    }

    private var volume: Float = 0.4

    private init() {
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        // 插拔耳机/切换输出设备/睡眠唤醒都会让 engine 停转——不重置 prepared 的话，
        // 之后所有 play() 都打在已停止的 engine 上，音效从此静默直到重启
        NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            self?.prepared = false
        }
    }

    // MARK: 播放

    func play(_ effect: Effect) {
        guard isEnabled else { return }
        if !engine.isRunning { prepared = false }
        guard prepared || prepare() else { return }
        let buffer = render(notes: notes(for: effect))
        // 长音效（号角/琶音）先清队列：无清理时极快连打会让 0.4s+ 的缓冲越积越多
        if !isShort(effect) { player.stop() }
        player.scheduleBuffer(buffer, at: nil)
        player.play()
    }

    /// 短音效可以互相重叠（连打的即时感）；长音效要独占队列
    private func isShort(_ effect: Effect) -> Bool {
        switch effect {
        case .correct, .wrong, .comboMilestone: return true
        case .unitComplete, .sessionComplete: return false
        }
    }

    @discardableResult
    private func prepare() -> Bool {
        engine.mainMixerNode.outputVolume = volume
        do {
            try engine.start()
            prepared = true
        } catch {
            // 无输出设备等场景：保持沉默，不崩
            prepared = false
        }
        return prepared
    }

    private func shutdown() {
        player.stop()
        engine.stop()
        prepared = false
    }

    // MARK: 音色定义

    private func notes(for effect: Effect) -> [Note] {
        switch effect {
        case .correct(let streak):
            // 连击 24 次内升满一个八度
            let semitone = Float(min(streak, 24)) / 24 * 12
            let freq = 520 * pow(2, semitone / 12)
            return [Note(t: 0, dur: 0.06, f0: freq, amp: 0.32, wave: .sine, decay: 4)]

        case .wrong:
            return [
                Note(t: 0, dur: 0.14, f0: 170, f1: 140, amp: 0.26, wave: .square, decay: 2),
                Note(t: 0, dur: 0.14, f0: 113, amp: 0.18, wave: .square, decay: 2),
            ]

        case .comboMilestone:
            // 轻快的四连上行（C6 起，比按键音高一个八度，听感是"奖励"不是"继续"）
            return [
                Note(t: 0.00, dur: 0.06, f0: 1_046, amp: 0.24, wave: .sine),
                Note(t: 0.05, dur: 0.06, f0: 1_318, amp: 0.24, wave: .sine),
                Note(t: 0.10, dur: 0.06, f0: 1_567, amp: 0.24, wave: .sine),
                Note(t: 0.15, dur: 0.14, f0: 2_093, amp: 0.26, wave: .sine, decay: 2.5),
            ]

        case .unitComplete(let game):
            switch game {
            case .plain:
                // 三连琶音 C5 E5 G5
                return [
                    Note(t: 0.00, dur: 0.08, f0: 523, amp: 0.30, wave: .sine),
                    Note(t: 0.07, dur: 0.08, f0: 659, amp: 0.30, wave: .sine),
                    Note(t: 0.14, dur: 0.11, f0: 784, amp: 0.32, wave: .sine),
                ]
            case .appleCatch:
                // 扑通落篮：下滑音 + 轻噪声
                return [
                    Note(t: 0, dur: 0.12, f0: 300, f1: 170, amp: 0.32, wave: .sine, decay: 2),
                    Note(t: 0.02, dur: 0.04, f0: 0, amp: 0.10, wave: .noise, decay: 6),
                ]
            case .whackMoles:
                // 锤击：闷响 + 噪声
                return [
                    Note(t: 0, dur: 0.03, f0: 0, amp: 0.22, wave: .noise, decay: 8),
                    Note(t: 0.01, dur: 0.12, f0: 190, f1: 120, amp: 0.34, wave: .sine, decay: 2),
                ]
            case .sword:
                // 斩击：噪声扫频 + 高频短音
                return [
                    Note(t: 0, dur: 0.10, f0: 0, amp: 0.26, wave: .noise, decay: 3),
                    Note(t: 0.02, dur: 0.06, f0: 1_400, f1: 900, amp: 0.16, wave: .sine),
                ]
            case .balloons:
                // 爆裂：锐噪声 + 短促高频
                return [
                    Note(t: 0, dur: 0.05, f0: 0, amp: 0.34, wave: .noise, decay: 9),
                    Note(t: 0.01, dur: 0.05, f0: 900, f1: 500, amp: 0.14, wave: .sine),
                ]
            }

        case .sessionComplete:
            // 通关号角：琶音 + 低音垫 + 高八度闪音。旧版与单词完成琶音前三音完全相同，
            // 听感混同；加入 C4 低音垫和 E6 尾音后，"过关"明显比"打完一个词"隆重
            return [
                Note(t: 0.00, dur: 0.11, f0: 523, amp: 0.30, wave: .sine),
                Note(t: 0.10, dur: 0.11, f0: 659, amp: 0.30, wave: .sine),
                Note(t: 0.20, dur: 0.11, f0: 784, amp: 0.30, wave: .sine),
                Note(t: 0.32, dur: 0.32, f0: 1_046, amp: 0.34, wave: .sine, decay: 2),
                Note(t: 0.30, dur: 0.50, f0: 262, amp: 0.22, wave: .sine, decay: 1.6),
                Note(t: 0.46, dur: 0.14, f0: 1_318, amp: 0.18, wave: .sine, decay: 2.5),
            ]
        }
    }

    // MARK: 合成

    /// 把一组音符渲染进单个缓冲区（时序烘焙进采样，一次调度即完整播放）
    private func render(notes: [Note]) -> AVAudioPCMBuffer {
        let total = notes.map { $0.t + $0.dur }.max() ?? 0
        let frames = AVAudioFrameCount((total + 0.05) * sampleRate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: max(frames, 1))!
        buffer.frameLength = max(frames, 1)
        guard let channel = buffer.floatChannelData?[0] else { return buffer }
        let samples = UnsafeMutableBufferPointer(start: channel, count: Int(buffer.frameLength))
        for i in samples.indices { samples[i] = 0 }

        let sr = Float(sampleRate)
        var rng = SystemRandomNumberGenerator()

        for note in notes {
            let startFrame = Int(note.t * sampleRate)
            let count = max(1, Int(note.dur * sampleRate))
            var phase: Float = 0
            for i in 0..<count {
                let idx = startFrame + i
                guard idx < samples.count else { break }
                let x = Float(i) / Float(count)                    // 0...1
                // 包络：3ms 起音 + 指数衰减
                let attack = min(1, Float(i) / (0.003 * sr))
                let env = attack * pow(1 - x, Float(note.decay))
                let sample: Float
                switch note.wave {
                case .sine:
                    let f = note.f1.map { note.f0 + ($0 - note.f0) * x } ?? note.f0
                    phase += 2 * .pi * f / sr
                    sample = sin(phase) + 0.25 * sin(2 * phase)   // 基波 + 二次谐波
                case .square:
                    let f = note.f1.map { note.f0 + ($0 - note.f0) * x } ?? note.f0
                    phase += 2 * .pi * f / sr
                    let s = sin(phase)
                    sample = (s > 0 ? 1.0 : -1.0) * 0.6 + 0.3 * s
                case .noise:
                    sample = Float.random(in: -1...1, using: &rng) * 2 * Float.random(in: 0...1, using: &rng)
                }
                samples[idx] += note.amp * env * sample
            }
        }
        // 防削波
        let peak = samples.max() ?? 1
        if peak > 0.95 {
            let gain = 0.95 / peak
            for i in samples.indices { samples[i] *= gain }
        }
        return buffer
    }
}
