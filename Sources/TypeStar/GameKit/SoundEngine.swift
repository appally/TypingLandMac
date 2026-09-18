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
        /// 整局结算，stars 分档对齐视觉情绪（0 星页面是温柔安慰，不能配庆典号角）：
        /// 0 星 = 下行两音「没关系」；1–2 星 = 通关号角；3 星 = 号角 + 终止式加厚
        case sessionComplete(stars: Int)
        /// 结算页星星逐颗弹出（index 从 0 起，C6→E6→G6 递升）
        case starPing(index: Int)
        /// 档案升级（结算页星星音落定之后播）
        case levelUp
        /// 新徽章解锁
        case badgeUnlocked
    }

    private enum Wave {
        case sine          // 圆润（叠加少量二次谐波）
        /// 闷哑波：三角波为主体（谐波按 1/n² 衰减，柔和）+ 少量方波棱角。
        /// 旧版纯方波高次谐波刺耳，儿童教育里错误音要「中性偏温和」，不能吓怕犯错
        case dull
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
    private static let volumeKey = "TypingLand.soundVolume"

    var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.enabledKey)
            // 静音时真正停掉 engine：持续 running 会占住音频 HAL 通道，阻止 CPU 深睡
            if !newValue { shutdown() }
        }
    }

    /// 主音量 0...1（默认 0.4）。设置页滑块实时可调，拖动中即时生效
    var volume: Float {
        get { UserDefaults.standard.object(forKey: Self.volumeKey) as? Float ?? 0.4 }
        set {
            UserDefaults.standard.set(min(max(newValue, 0), 1), forKey: Self.volumeKey)
            if engine.isRunning { engine.mainMixerNode.outputVolume = volume }
        }
    }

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
        case .correct, .wrong, .comboMilestone, .starPing: return true
        case .unitComplete, .sessionComplete, .levelUp, .badgeUnlocked: return false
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

    /// 提前启动音频引擎，消除首键音的冷启动延迟（AVAudioEngine.start 需要创建
    /// HAL 通道，惰性启动会让第一次正确键的音效迟到）。落点在进练习场而非 app
    /// 启动：全局常驻会占住 HAL 通道阻止 CPU 深睡，练习前预热是省电与即时的平衡。
    /// 失败静默（无输出设备等），之后 play() 里还会再尝试。
    func prepareForPlayback() {
        guard isEnabled, !prepared else { return }
        prepare()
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
                Note(t: 0, dur: 0.14, f0: 170, f1: 140, amp: 0.26, wave: .dull, decay: 2),
                Note(t: 0, dur: 0.14, f0: 113, amp: 0.18, wave: .dull, decay: 2),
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

        case .sessionComplete(let stars):
            // 结算音必须跟视觉情绪同档：0 星的结算页是 gentle 吉祥物 + 「就差一点！」，
            // 配庆典号角是情绪错位（孩子打了低星还听到庆祝，挫败感加倍）
            if stars <= 0 {
                // 温柔下行小三度（E4→C4），低音区慢衰减 = 「没关系，再试一次」
                return [
                    Note(t: 0.00, dur: 0.16, f0: 330, amp: 0.22, wave: .sine, decay: 1.8),
                    Note(t: 0.14, dur: 0.34, f0: 262, amp: 0.20, wave: .sine, decay: 1.5),
                ]
            }
            // 通关号角：琶音 + 低音垫 + 高八度闪音。旧版与单词完成琶音前三音完全相同，
            // 听感混同；加入 C4 低音垫和 E6 尾音后，「过关」明显比「打完一个词」隆重
            var horn: [Note] = [
                Note(t: 0.00, dur: 0.11, f0: 523, amp: 0.30, wave: .sine),
                Note(t: 0.10, dur: 0.11, f0: 659, amp: 0.30, wave: .sine),
                Note(t: 0.20, dur: 0.11, f0: 784, amp: 0.30, wave: .sine),
                Note(t: 0.32, dur: 0.32, f0: 1_046, amp: 0.34, wave: .sine, decay: 2),
                Note(t: 0.30, dur: 0.50, f0: 262, amp: 0.22, wave: .sine, decay: 1.6),
                Note(t: 0.46, dur: 0.14, f0: 1_318, amp: 0.18, wave: .sine, decay: 2.5),
            ]
            if stars >= 3 {
                // 满星加终止式：尾音五度和音加厚 + G6→C7 快速上行双闪（「ta-da!」），
                // 让满星比普通过关再多一档隆重
                horn.append(Note(t: 0.32, dur: 0.32, f0: 1_318, amp: 0.14, wave: .sine, decay: 2))
                horn.append(Note(t: 0.50, dur: 0.30, f0: 1_568, amp: 0.26, wave: .sine, decay: 1.8))
                horn.append(Note(t: 0.62, dur: 0.42, f0: 2_093, amp: 0.24, wave: .sine, decay: 1.6))
            }
            return horn

        case .starPing(let index):
            // 星星逐颗弹出：C6→E6→G6 递升（与视觉逐颗弹跳对齐），高八度泛音给亮度。
            // 三颗同构即可——递升旋律本身就是激励，与 comboMilestone（C 大调四连琶音）拉开音区
            let freqs: [Float] = [1_046, 1_319, 1_568]
            let f = freqs[min(max(index, 0), freqs.count - 1)]
            return [
                Note(t: 0, dur: 0.09, f0: f, amp: 0.26, wave: .sine, decay: 2.5),
                Note(t: 0, dur: 0.05, f0: f * 2, amp: 0.08, wave: .sine, decay: 3),
            ]

        case .levelUp:
            // 升级：五连快速上行 + 低八度垫底的长终止音。比号角多两级台阶，
            // 听感是「又上了一层」而不只是「这一局打得好」
            return [
                Note(t: 0.00, dur: 0.07, f0: 523, amp: 0.26, wave: .sine),
                Note(t: 0.06, dur: 0.07, f0: 659, amp: 0.26, wave: .sine),
                Note(t: 0.12, dur: 0.07, f0: 784, amp: 0.26, wave: .sine),
                Note(t: 0.18, dur: 0.07, f0: 1_046, amp: 0.26, wave: .sine),
                Note(t: 0.24, dur: 0.40, f0: 1_318, amp: 0.30, wave: .sine, decay: 1.8),
                Note(t: 0.24, dur: 0.40, f0: 659, amp: 0.16, wave: .sine, decay: 1.8),
            ]

        case .badgeUnlocked:
            // 徽章解锁：纯五度上行双音（G6→C7）+ 一点噪声 shimmer，经典「成就弹出」语汇，
            // 与琶音家族（号角/升级/里程碑）在音色语汇上区分开
            return [
                Note(t: 0.00, dur: 0.10, f0: 1_568, amp: 0.26, wave: .sine, decay: 2.5),
                Note(t: 0.09, dur: 0.22, f0: 2_093, amp: 0.28, wave: .sine, decay: 1.8),
                Note(t: 0.09, dur: 0.10, f0: 0, amp: 0.06, wave: .noise, decay: 4),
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
                case .dull:
                    let f = note.f1.map { note.f0 + ($0 - note.f0) * x } ?? note.f0
                    phase += 2 * .pi * f / sr
                    let s = sin(phase)
                    let tri = 2 / .pi * asin(s)                   // 三角波：谐波衰减快，听感柔和
                    sample = tri * 0.75 + (s > 0 ? 0.25 : -0.25)  // 少量方波成分保留「错误」的棱角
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
