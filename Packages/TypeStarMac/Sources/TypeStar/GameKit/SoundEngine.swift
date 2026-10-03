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
        /// 键位记忆闪现：新词在键盘条上逐键亮起时按五声音阶爬升一音——
        /// Simon 玩法的「听觉-位置」编码通道（只见键帽闪烁不见词文，词
        /// 就是一段旋律）。固定八音盒音色，音量压在击键音之下
        case keyFlash(step: Int)
        /// 浇水：轻水珠声（花园局的倒水陪伴音，音量压远，不与击键音阶抢戏）
        case waterPour
        /// 光弹射击（流星护卫）：短促上扫 "pew"
        case laserShot
        /// 陨石撞上护罩（流星护卫）：事件级反馈，比键级 wrong 更重
        case shieldImpact
        /// 险情心跳（流星护卫）：陨石逼近到红档时的低音双拍，背景紧迫感
        case heartbeat
        /// 每 10 连击的里程碑小琶音（升调封顶后给个新刺激，拉住注意力）
        case comboMilestone
        /// 单元完成：按游戏形式给不同音色
        case unitComplete(GameKind)
        /// 星雀穿门成功：场景签名时刻的专属音（与词完成音分离——
        /// 「钻过一道门」和「打完一个词」是两件事，不能共用一个声音）
        case gatePass
        /// 星豆迷宫被抓：下行「噗」+ 轻噪声（挠痒痒向，中性温和不吓怕犯错）
        case ghostCatch
        /// 星豆迷宫吃满一圈：小号角（比 comboMilestone 隆重、比通关号角轻）
        case lapComplete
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

    // MARK: 音色工坊（v1.2 美之章）

    /// 击键音色：击键是「乐器」不是「蜂鸣」——同一套五声音阶（宫商角徵羽，
    /// 怎么打都和谐），五种配方从柔到亮。语义音效（落篮/锤击/爆裂等游戏音）
    /// 不换音色：它们是「发生了什么」的声音，不是「打字的手感」。
    enum Timbre: String, CaseIterable, Identifiable {
        case classic    // 圆润正弦（默认，与 v1.1 听感一致）
        case marimba    // 木琴：非谐分音 + 快衰减，木质敲击的厚
        case chime      // 风铃：失谐双分音 + 长衰减，散落的亮
        case celesta    // 八音盒：高八度清脆，转动的颗粒感
        case tubular    // 管钟：慢衰减泛音，回荡的钟鸣

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .classic: return "圆润"
            case .marimba: return "木琴"
            case .chime: return "风铃"
            case .celesta: return "八音盒"
            case .tubular: return "管钟"
            }
        }

        /// 击键基准八度（半音偏移）：木琴/管钟坐低音区给厚度，风铃/八音盒走高音区
        var semitoneOffset: Double {
            switch self {
            case .classic: return 0
            case .marimba: return -12
            case .chime: return 12
            case .celesta: return 12
            case .tubular: return -12
            }
        }

        /// 击键音长与衰减（音色人格的一半在包络里）
        var keystrokeDuration: Double {
            switch self {
            case .classic, .celesta: return 0.06
            case .marimba: return 0.07
            case .chime: return 0.10
            case .tubular: return 0.12
            }
        }

        var keystrokeDecay: Double {
            switch self {
            case .classic: return 4
            case .marimba: return 6      // 快衰减 = 敲击感
            case .chime: return 2.2      // 慢衰减 = 余韵
            case .celesta: return 4.5
            case .tubular: return 1.8
            }
        }
    }

    /// 当前击键音色（偏好持久化；设置页音色工坊切换）
    var timbre: Timbre {
        get { Timbre(rawValue: AppPreferences.string(forKey: AppPreferences.soundTimbre) ?? "")
                ?? .classic }
        set { AppPreferences.set(newValue.rawValue, forKey: AppPreferences.soundTimbre) }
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
        /// 音色配方（nil = 经典正弦）。谐波配方的意义见 render(mark:)
        var timbre: Timbre? = nil
    }

    // MARK: 状态

    private let engine = AVAudioEngine()
    /// 长音效专用 player：号角/结算音必须独占队列，开播前清掉排队的旧长音
    private let longPlayer = AVAudioPlayerNode()
    /// 短音效轮换池。AVAudioPlayerNode 的 scheduleBuffer 是**顺序队列**而非混音：
    /// 单 player 连打时短音效排队、延迟逐步累积（打得越快越迟——恰好惩罚
    /// 最好的学生），长音效 stop() 还会无声冲掉队列里还没播到的击键音。
    /// 3 个轮换足以让短音效真正重叠（一轮 ≥3 键才可能绕回同一 player）
    private var shortPlayers: [AVAudioPlayerNode] = []
    private var shortCursor = 0
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private let sampleRate: Double = 44_100
    private var prepared = false

    private static let enabledKey = AppPreferences.soundEnabled
    private static let volumeKey = AppPreferences.soundVolume

    var isEnabled: Bool {
        get { AppPreferences.object(forKey: Self.enabledKey) as? Bool ?? true }
        set {
            AppPreferences.set(newValue, forKey: Self.enabledKey)
            // 静音时真正停掉 engine：持续 running 会占住音频 HAL 通道，阻止 CPU 深睡
            if !newValue { shutdown() }
        }
    }

    /// 主音量 0...1（默认 0.4）。设置页滑块实时可调，拖动中即时生效
    var volume: Float {
        get { AppPreferences.object(forKey: Self.volumeKey) as? Float ?? 0.4 }
        set {
            AppPreferences.set(min(max(newValue, 0), 1), forKey: Self.volumeKey)
            if engine.isRunning { engine.mainMixerNode.outputVolume = volume }
        }
    }

    private init() {
        engine.attach(longPlayer)
        engine.connect(longPlayer, to: engine.mainMixerNode, format: format)
        shortPlayers = (0..<3).map { _ in
            let node = AVAudioPlayerNode()
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            return node
        }
        // 插拔耳机/切换输出设备/睡眠唤醒都会让 engine 停转——不重置 prepared 的话，
        // 之后所有 play() 都打在已停止的 engine 上，音效从此静默直到重启
        NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            self?.prepared = false
        }
    }

    // MARK: 播放

    /// 非 classic 音色的速记（classic 走默认正弦配方，nil 即可）
    private var nonClassic: Timbre? { timbre == .classic ? nil : timbre }

    /// C 宫调五声音阶（宫商角徵羽 = C D E G A）基准频率。提为静态常量：
    /// 击键音的缓存分桶（见 cacheKey）与 pentatonic 的取模必须同源，改音阶不会失同步
    private static let pentatonicScale: [Double] = [261.626, 293.665, 329.628, 391.995, 440.0]

    /// 五声音阶取频：C 宫调（宫商角徵羽 = C D E G A）两八度 10 音，
    /// 连击沿音阶爬升后循环。streak 封顶不爆音区（两八度已是人耳最舒服的击键带）
    private static func pentatonic(streak: Int, timbre: Timbre) -> Float {
        let scale = pentatonicScale
        let index = max(streak, 0) % (scale.count * 2)
        let octave = index < scale.count ? 0 : 1
        let base = scale[index % scale.count] * pow(2, Double(octave))
        let shifted = base * pow(2, timbre.semitoneOffset / 12)
        return Float(shifted)
    }

    func play(_ effect: Effect) {
        guard isEnabled else { return }
        if !engine.isRunning { prepared = false }
        guard prepared || prepare() else { return }
        let buffer = cachedBuffer(for: effect)
        if isShort(effect) {
            // 短音效进轮换池：相邻击键落在不同 player 上，真正重叠不排队
            let node = shortPlayers[shortCursor]
            shortCursor = (shortCursor + 1) % shortPlayers.count
            node.scheduleBuffer(buffer, at: nil)
            node.play()
        } else {
            // 长音效（号角/琶音）独占队列：开播前先清掉上一条长音的残余，
            // 极快连打不会让 0.4s+ 的缓冲越积越多
            longPlayer.stop()
            longPlayer.scheduleBuffer(buffer, at: nil)
            longPlayer.play()
        }
    }

    /// 短音效走轮换池实现重叠（连打的即时感）；长音效要独占队列
    private func isShort(_ effect: Effect) -> Bool {
        switch effect {
        case .correct, .wrong, .comboMilestone, .starPing, .waterPour,
             .keyFlash, .laserShot, .shieldImpact, .heartbeat, .gatePass,
             .ghostCatch, .lapComplete: return true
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

    /// 离开练习场时挂起引擎：HAL 通道一旦启动就会常驻到进程退出（阻止 CPU
    /// 深睡，对儿童机型是实打实的电池税）。练习场 onDisappear 调用；下次
    /// play()/prepareForPlayback() 会自动再启动，冷启动延迟由那一次承担
    func suspend() {
        guard prepared else { return }
        shutdown()
    }

    private func shutdown() {
        longPlayer.stop()
        shortPlayers.forEach { $0.stop() }
        engine.stop()
        prepared = false
    }

    // MARK: 缓冲缓存

    /// 渲染结果缓存。play() 每次实时合成会把逐样本渲染压在调用线程（主线程）上，
    /// 与 SpriteKit 渲染、音频 IO 线程抢时间片——HALC_ProxyIOContext overload
    /// 警告的诱因之一。音效空间是有穷集合（击键音 = 音阶档 × 音色，语义音效
    /// 参数固定），首播渲染后驻留即可。AVAudioPCMBuffer 是引用类型：缓存的
    /// buffer 被多个 player 同时调度是安全的，前提是渲染后不再改写样本——
    /// render() 返回后本类不持有可写引用。与 play() 一样只在主线程访问
    /// （shortCursor 同一约定），无需加锁
    private var bufferCache: [String: AVAudioPCMBuffer] = [:]

    private func cachedBuffer(for effect: Effect) -> AVAudioPCMBuffer {
        let key = cacheKey(for: effect)
        if let cached = bufferCache[key] { return cached }
        let buffer = render(notes: notes(for: effect))
        bufferCache[key] = buffer
        return buffer
    }

    /// 缓存键必须覆盖 render 的全部输入，否则会拿旧档的音频凑数：击键按
    /// pentatonic 同式取模分桶，结算按乐句分档（0 / 1–2 / 3 星是三张谱），
    /// .plain 完成音与击键音随音色工坊变，键里带上当前 timbre
    private func cacheKey(for effect: Effect) -> String {
        switch effect {
        case .correct(let streak):
            return "correct-\(max(streak, 0) % (Self.pentatonicScale.count * 2))-\(timbre.rawValue)"
        case .wrong: return "wrong"
        case .keyFlash(let step):
            return "keyFlash-\(max(step, 0) % (Self.pentatonicScale.count * 2))"
        case .waterPour: return "waterPour"
        case .laserShot: return "laserShot"
        case .shieldImpact: return "shieldImpact"
        case .heartbeat: return "heartbeat"
        case .comboMilestone: return "comboMilestone"
        case .unitComplete(let game):
            return game == .plain ? "unit-plain-\(timbre.rawValue)" : "unit-\(game.rawValue)"
        case .gatePass: return "gatePass"
        case .ghostCatch: return "ghostCatch"
        case .lapComplete: return "lapComplete"
        case .sessionComplete(let stars):
            return "session-\(stars <= 0 ? 0 : (stars >= 3 ? 3 : 1))"
        case .starPing(let index):
            return "starPing-\(min(max(index, 0), 2))"
        case .levelUp: return "levelUp"
        case .badgeUnlocked: return "badgeUnlocked"
        }
    }

    // MARK: 音色定义

    private func notes(for effect: Effect) -> [Note] {
        switch effect {
        case .correct(let streak):
            // 五声音阶击键（v1.2）：宫商角徵羽（C D E G A）两八度共 10 音，
            // 连击沿音阶爬升（封顶循环）——任意乱打都构成五声调式，
            // 「怎么弹都和谐」是儿童乐器（奥尔夫）的既有共识；
            // 音色决定基准八度与包络，孩子们打字 = 在弹一件自己的乐器
            let freq = Self.pentatonic(streak: streak, timbre: timbre)
            return [Note(t: 0, dur: timbre.keystrokeDuration, f0: freq,
                         amp: 0.32, wave: .sine, decay: timbre.keystrokeDecay,
                         timbre: timbre == .classic ? nil : timbre)]

        case .wrong:
            return [
                Note(t: 0, dur: 0.14, f0: 170, f1: 140, amp: 0.26, wave: .dull, decay: 2),
                Note(t: 0, dur: 0.14, f0: 113, amp: 0.18, wave: .dull, decay: 2),
            ]

        case .keyFlash(let step):
            // 与击键同一架五声「乐器」，但换八音盒音色 + 压低音量：闪现是
            // 「看与听」的引导通道，不能盖过孩子复述时自己的击键音
            let freq = Self.pentatonic(streak: step, timbre: .celesta)
            return [Note(t: 0, dur: 0.14, f0: freq, amp: 0.20, wave: .sine,
                         decay: 2.6, timbre: .celesta)]

        case .waterPour:
            // 两粒轻水珠：短噪声起 + 下滑正音落。音量压到击键音的 1/4 量级——
            // 是"土壤喝到水"的陪伴音，与五声音阶击键叠放时不抢戏
            return [
                Note(t: 0, dur: 0.05, f0: 0, amp: 0.06, wave: .noise, decay: 6),
                Note(t: 0.04, dur: 0.07, f0: 880, f1: 587, amp: 0.07, wave: .sine, decay: 3),
            ]

        case .laserShot:
            // 光弹 "pew"：快速上扫，短促不抢击键五声音的戏
            return [Note(t: 0, dur: 0.07, f0: 620, f1: 1_560, amp: 0.13, wave: .sine, decay: 3)]

        case .shieldImpact:
            // 撞盾：噪声砰 + 低频下坠 + 次低音嗡——「护罩吃了一击」的分量，
            // 与键级 wrong（两声闷哑）明确分层
            return [
                Note(t: 0, dur: 0.05, f0: 0, amp: 0.28, wave: .noise, decay: 7),
                Note(t: 0.01, dur: 0.30, f0: 96, f1: 58, amp: 0.32, wave: .sine, decay: 2),
                Note(t: 0.02, dur: 0.22, f0: 192, f1: 128, amp: 0.12, wave: .dull, decay: 2.5),
            ]

        case .heartbeat:
            // 险情心跳：低音「咚-咚」双拍。比 shieldImpact 轻两个量级——是
            // 背景紧迫感不是事件反馈，每 0.9s 循环播放，音量必须压低不与
            // 击键五声音抢戏
            return [
                Note(t: 0, dur: 0.09, f0: 82, f1: 62, amp: 0.15, wave: .sine, decay: 2.4),
                Note(t: 0.16, dur: 0.11, f0: 76, f1: 54, amp: 0.11, wave: .sine, decay: 2.4),
            ]

        case .comboMilestone:
            // 轻快的四连上行（C6 起，比按键音高一个八度，听感是"奖励"不是"继续"）
            return [
                Note(t: 0.00, dur: 0.06, f0: 1_046, amp: 0.24, wave: .sine),
                Note(t: 0.05, dur: 0.06, f0: 1_318, amp: 0.24, wave: .sine),
                Note(t: 0.10, dur: 0.06, f0: 1_567, amp: 0.24, wave: .sine),
                Note(t: 0.15, dur: 0.14, f0: 2_093, amp: 0.26, wave: .sine, decay: 2.5),
            ]

        case .gatePass:
            // 穿门：气流噪声 + 短促上扫，"扑棱一下钻过去"（自 starFlap 词完成音
            // 迁来——这个声音的语义就是穿门，由场景在真正穿门的物理帧触发）
            return [
                Note(t: 0, dur: 0.09, f0: 0, amp: 0.20, wave: .noise, decay: 4),
                Note(t: 0.03, dur: 0.10, f0: 660, f1: 1_020, amp: 0.24, wave: .sine, decay: 2),
            ]

        case .ghostCatch:
            // 被抓：下滑「噗」+ 轻噪声。挠痒痒向的惩罚音——低音区短促下行，
            // 比键级 wrong 更低沉但不刺耳，与「不判负」的惩罚力度对齐
            return [
                Note(t: 0, dur: 0.10, f0: 320, f1: 210, amp: 0.22, wave: .dull, decay: 2),
                Note(t: 0.05, dur: 0.10, f0: 0, amp: 0.07, wave: .noise, decay: 5),
            ]

        case .lapComplete:
            // 绕场一圈：四连上行 + 低音垫。比 comboMilestone（四连高音琶音）
            // 多一层低音厚度，听感是「完成了一大步」而非「又一个小奖励」
            return [
                Note(t: 0.00, dur: 0.08, f0: 523, amp: 0.26, wave: .sine),
                Note(t: 0.08, dur: 0.08, f0: 659, amp: 0.26, wave: .sine),
                Note(t: 0.16, dur: 0.08, f0: 784, amp: 0.28, wave: .sine),
                Note(t: 0.24, dur: 0.26, f0: 1_046, amp: 0.30, wave: .sine, decay: 2),
                Note(t: 0.24, dur: 0.30, f0: 262, amp: 0.14, wave: .sine, decay: 1.6),
            ]

        case .unitComplete(let game):
            switch game {
            case .plain:
                // 三连琶音 C5 E5 G5（音色工坊：换配方不换音高结构——旋律记号不变）
                return [
                    Note(t: 0.00, dur: 0.08, f0: 523, amp: 0.30, wave: .sine, timbre: nonClassic),
                    Note(t: 0.07, dur: 0.08, f0: 659, amp: 0.30, wave: .sine, timbre: nonClassic),
                    Note(t: 0.14, dur: 0.11, f0: 784, amp: 0.32, wave: .sine, timbre: nonClassic),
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
            case .growGarden:
                // 开花：柔和的大三度上行，像冒出新芽
                return [
                    Note(t: 0, dur: 0.10, f0: 587, amp: 0.28, wave: .sine, decay: 3),
                    Note(t: 0.09, dur: 0.16, f0: 740, amp: 0.30, wave: .sine, decay: 2.5),
                ]
            case .starMemory:
                // 记星：高频双闪 + 五度泛音，"叮铃"的水晶感
                return [
                    Note(t: 0, dur: 0.06, f0: 1_568, amp: 0.22, wave: .sine, decay: 4),
                    Note(t: 0.07, dur: 0.12, f0: 2_093, amp: 0.24, wave: .sine, decay: 3),
                ]
            case .cometTrain:
                // 到站：两下低音"哐切" + 一声汽笛
                return [
                    Note(t: 0, dur: 0.05, f0: 160, amp: 0.30, wave: .dull, decay: 3),
                    Note(t: 0.08, dur: 0.05, f0: 160, amp: 0.26, wave: .dull, decay: 3),
                    Note(t: 0.16, dur: 0.18, f0: 880, f1: 830, amp: 0.20, wave: .sine, decay: 2),
                ]
            case .rocketHop:
                // 穿环：上扫音（升调"嗖"）+ 顶点短音
                return [
                    Note(t: 0, dur: 0.14, f0: 320, f1: 960, amp: 0.26, wave: .sine, decay: 2),
                    Note(t: 0.13, dur: 0.07, f0: 1_280, amp: 0.20, wave: .sine, decay: 4),
                ]
            case .meteorGuard:
                // 击碎：爆炸噪声 + 低频残响
                return [
                    Note(t: 0, dur: 0.12, f0: 0, amp: 0.32, wave: .noise, decay: 5),
                    Note(t: 0.02, dur: 0.16, f0: 130, f1: 80, amp: 0.30, wave: .dull, decay: 2),
                ]
            case .starMaze:
                // 吃豆：快速的"哇卡"双音
                return [
                    Note(t: 0, dur: 0.06, f0: 520, amp: 0.28, wave: .sine, decay: 3),
                    Note(t: 0.06, dur: 0.06, f0: 390, amp: 0.28, wave: .sine, decay: 3),
                ]
            case .starFlap:
                // 词完成轻快双啾（E5→A5 上行）：与穿门音（气流 whoosh，见 gatePass）
                // 分离——「打完一个词」和「钻过一道门」是两件事
                return [
                    Note(t: 0, dur: 0.07, f0: 659, amp: 0.26, wave: .sine, decay: 3),
                    Note(t: 0.06, dur: 0.12, f0: 880, amp: 0.28, wave: .sine, decay: 2.5),
                ]
            case .risingWords:
                // 升空：连续上行双音（气泡离地）
                return [
                    Note(t: 0, dur: 0.07, f0: 587, amp: 0.26, wave: .sine, decay: 3),
                    Note(t: 0.07, dur: 0.14, f0: 880, amp: 0.28, wave: .sine, decay: 2.5),
                ]
            case .keyMemory:
                // 序列复述成功：回声感的高频 ping + 纯五度
                return [
                    Note(t: 0, dur: 0.07, f0: 1_568, amp: 0.22, wave: .sine, decay: 4),
                    Note(t: 0.08, dur: 0.16, f0: 2_349, amp: 0.24, wave: .sine, decay: 3),
                ]
            case .starDefense:
                // 击落敌舰（星舰防线）：爆炸噪声打底 + 亮芯下滑音——比流星护卫的
                // 击碎多一层高频「星尘」金属感，与舰体碎裂的星星爆点同气质
                return [
                    Note(t: 0, dur: 0.10, f0: 0, amp: 0.30, wave: .noise, decay: 6),
                    Note(t: 0.02, dur: 0.18, f0: 1_180, f1: 620, amp: 0.22, wave: .sine, decay: 2.5),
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

    /// 音色配方：正弦族波形 = 基波 + 一组（多为准谐/失谐）分音。
    /// 分音比与配比是这五种「乐器」的人格——木琴的非谐 4.0、风铃的失谐
    /// 2.76/5.40、管钟的 1.19/2.74 均为真实乐器的分音特征近似。
    private static func timbreSample(phase: Float, timbre: Timbre?) -> Float {
        switch timbre {
        case nil, .classic:
            return sin(phase) + 0.25 * sin(2 * phase)      // 基波 + 二次谐波
        case .marimba:
            return sin(phase) + 0.35 * sin(4.0 * phase)    // 非谐四倍分音（木质）
        case .chime:
            return sin(phase) + 0.30 * sin(2.76 * phase)   // 失谐分音（铃的「散」）
                + 0.14 * sin(5.40 * phase)
        case .celesta:
            return sin(phase) + 0.15 * sin(3.0 * phase)    // 高八度清脆颗粒
        case .tubular:
            return sin(phase) + 0.40 * sin(1.19 * phase)   // 管钟拍频 + 慢衰减
                + 0.22 * sin(2.74 * phase)
        }
    }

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
                    sample = Self.timbreSample(phase: phase, timbre: note.timbre)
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
        // 防削波（reduce 带初值 0 恒有结果、peak ≥ 0，无可选可解）
        let peak = samples.reduce(0) { max($0, abs($1)) }   // abs 峰：负半波超限同样会削波
        if peak > 0.95 {
            let gain = 0.95 / peak
            for i in samples.indices { samples[i] *= gain }
        }
        return buffer
    }
}
