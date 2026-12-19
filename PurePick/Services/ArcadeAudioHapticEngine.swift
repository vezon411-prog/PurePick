import Foundation
import Combine
import AVFoundation
import CoreHaptics
import UIKit

/// 3A 街机级游戏音效枚举（100% 端侧实时数学波形合成，零外部音频资源体积膨胀，零延迟响应）
enum ArcadeSFX: String, CaseIterable, Sendable {
    case coinLaunch
    case coinLand
    case wheelTick
    case wheelJackpot
    case scratchGrain
    case bubblePop
    case cameraShutter
    case suitcaseLatch
    case tugStrike
    case reactorCharge
    case countdownTick
    case victoryFanfare
    case keepChime
    case dropThud
}

/// 独立后台高优先级音频混音器：将 AVAudioSession 与 AVAudioPlayer 100% 隔离在后台专用队列，绝不阻塞 120Hz UI 主线程
private final class BackgroundArcadeAudioMixer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.purepick.arcade.audiomixer", qos: .userInteractive)
    private var wavBank: [ArcadeSFX: Data] = [:]
    private var activePlayers: [AVAudioPlayer] = []
    private var isSessionReady: Bool = false

    func install(bank: [ArcadeSFX: Data]) {
        queue.async { [weak self] in
            guard let self else { return }
            self.wavBank = bank
            #if !targetEnvironment(simulator)
            self.configureSessionIfNeeded()
            #endif
        }
    }

    func play(_ sfx: ArcadeSFX, volume: Float, rate: Float) {
        #if targetEnvironment(simulator)
        // 无头云端 iOS 模拟器无物理声卡 HAL，跳过 CoreAudio 守护进程阻塞，真机 100% 启用独立高优先级混音队列
        _ = (sfx, volume, rate)
        #else
        queue.async { [weak self] in
            guard let self, let data = self.wavBank[sfx] else { return }
            self.configureSessionIfNeeded()
            self.activePlayers.removeAll { !$0.isPlaying }
            if self.activePlayers.count > 8 {
                self.activePlayers.removeFirst()
            }
            guard let player = try? AVAudioPlayer(data: data) else { return }
            player.volume = max(0.05, min(1.0, volume))
            if abs(rate - 1.0) > 0.02 {
                player.enableRate = true
                player.rate = max(0.6, min(1.8, rate))
            }
            player.prepareToPlay()
            player.play()
            self.activePlayers.append(player)
        }
        #endif
    }

    private func configureSessionIfNeeded() {
        guard !isSessionReady else { return }
        isSessionReady = true
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true, options: [])
    }
}

/// 3A 级声学与 CoreHaptics 多瞬态触觉反馈引擎（自动混音不打断音乐，遵循静音键与页内音效开关）
@MainActor
final class ArcadeAudioHapticEngine: ObservableObject {
    static let shared = ArcadeAudioHapticEngine()

    @Published var isSoundEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isSoundEnabled, forKey: "pp_arcade_sound_enabled")
        }
    }

    private let mixer = BackgroundArcadeAudioMixer()
    private var hapticEngine: CHHapticEngine?
    private var supportsCoreHaptics: Bool = false
    private var lastScratchTimestamp: TimeInterval = 0
    private var lastTickTimestamp: TimeInterval = 0

    private init() {
        if UserDefaults.standard.object(forKey: "pp_arcade_sound_enabled") == nil {
            self.isSoundEnabled = true
        } else {
            self.isSoundEnabled = UserDefaults.standard.bool(forKey: "pp_arcade_sound_enabled")
        }
        prepareCoreHaptics()
        let targetMixer = self.mixer
        Task.detached(priority: .userInitiated) {
            let generated = Self.synthesizeAllWaveforms()
            targetMixer.install(bank: generated)
        }
    }

    private func prepareCoreHaptics() {
        #if targetEnvironment(simulator)
        supportsCoreHaptics = false
        #else
        let caps = CHHapticEngine.capabilitiesForHardware()
        supportsCoreHaptics = caps.supportsHaptics
        guard supportsCoreHaptics else { return }
        do {
            let engine = try CHHapticEngine()
            engine.isAutoShutdownEnabled = true
            engine.resetHandler = { [weak self] in
                Task { @MainActor in
                    try? self?.hapticEngine?.start()
                }
            }
            try engine.start()
            self.hapticEngine = engine
        } catch {
            supportsCoreHaptics = false
        }
        #endif
    }

    // MARK: - 音效播放（全异步后台队列派发，主线程零耗时）

    func play(_ sfx: ArcadeSFX, volume: Float = 0.75, rate: Float = 1.0) {
        guard isSoundEnabled else { return }
        mixer.play(sfx, volume: volume, rate: rate)
    }

    // MARK: - 10 款游戏专属声触一体交互事件

    /// ① 命运金币弹射升空：金属弹指泛音 + 空中翻转微颤触感序列
    func playCoinLaunch() {
        play(.coinLaunch, volume: 0.82)
        guard HapticEngine.shared.isEnabled else { return }
        playHapticEvents([
            (time: 0.00, intensity: 0.95, sharpness: 0.95),
            (time: 0.09, intensity: 0.42, sharpness: 0.80),
            (time: 0.19, intensity: 0.36, sharpness: 0.75),
            (time: 0.31, intensity: 0.30, sharpness: 0.70),
            (time: 0.45, intensity: 0.25, sharpness: 0.65),
            (time: 0.60, intensity: 0.22, sharpness: 0.60)
        ], fallback: { HapticEngine.shared.arenaChampionCrowned() })
    }

    /// ① 命运金币重锤落台：厚重金属双瞬态撞击
    func playCoinLand(isKeep: Bool) {
        play(.coinLand, volume: 0.88, rate: isKeep ? 1.04 : 0.92)
        guard HapticEngine.shared.isEnabled else { return }
        playHapticEvents([
            (time: 0.00, intensity: 1.00, sharpness: 0.85),
            (time: 0.055, intensity: 0.58, sharpness: 0.45)
        ], fallback: { HapticEngine.shared.arenaChampionCrowned() })
    }

    /// ② 星芒转轮撞针棘轮声：随转速动态音高与触感锐度
    func playWheelPegDetent(normalizedSpeed: Double) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastTickTimestamp >= 0.032 else { return }
        lastTickTimestamp = now

        let clamped = max(0.15, min(1.0, normalizedSpeed))
        play(.wheelTick, volume: Float(0.35 + 0.45 * clamped), rate: Float(0.85 + 0.45 * clamped))
        guard HapticEngine.shared.isEnabled else { return }
        playHapticEvents([
            (time: 0.0, intensity: Float(0.38 + 0.52 * clamped), sharpness: Float(0.75 + 0.22 * clamped))
        ], fallback: { HapticEngine.shared.thresholdTick() })
    }

    /// ② 转轮命中大奖和弦
    func playWheelJackpot() {
        play(.wheelJackpot, volume: 0.82)
        guard HapticEngine.shared.isEnabled else { return }
        playHapticEvents([
            (time: 0.00, intensity: 0.80, sharpness: 0.70),
            (time: 0.08, intensity: 0.90, sharpness: 0.82),
            (time: 0.18, intensity: 1.00, sharpness: 0.90)
        ], fallback: { HapticEngine.shared.sprintMilestoneReached() })
    }

    /// ⑤ 全息铝箔刮擦颗粒感（智能节流防音频爆音）
    func playFoilScratchGrain() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastScratchTimestamp >= 0.055 else { return }
        lastScratchTimestamp = now

        play(.scratchGrain, volume: 0.45, rate: Float.random(in: 0.90...1.18))
        guard HapticEngine.shared.isEnabled else { return }
        playHapticEvents([
            (time: 0.00, intensity: 0.46, sharpness: 0.88),
            (time: 0.025, intensity: 0.30, sharpness: 0.92)
        ], fallback: { HapticEngine.shared.thresholdTick() })
    }

    /// ⑥ 远航铝箱卡扣锁紧
    func playSuitcaseLatch(isLockingTrunk: Bool) {
        play(.suitcaseLatch, volume: isLockingTrunk ? 0.85 : 0.65, rate: isLockingTrunk ? 0.88 : 1.08)
        guard HapticEngine.shared.isEnabled else { return }
        if isLockingTrunk {
            playHapticEvents([
                (time: 0.00, intensity: 0.92, sharpness: 0.88),
                (time: 0.09, intensity: 1.00, sharpness: 0.92)
            ], fallback: { HapticEngine.shared.arenaChampionCrowned() })
        } else {
            playHapticEvents([
                (time: 0.00, intensity: 0.68, sharpness: 0.82)
            ], fallback: { HapticEngine.shared.keepConfirmed() })
        }
    }

    /// ⑦ 虹彩肥皂泡张力破裂
    func playBubblePop(pitchJitter: Float = 1.0) {
        play(.bubblePop, volume: 0.85, rate: pitchJitter)
        guard HapticEngine.shared.isEnabled else { return }
        playHapticEvents([
            (time: 0.00, intensity: 0.38, sharpness: 0.30),
            (time: 0.028, intensity: 0.96, sharpness: 0.98)
        ], fallback: { HapticEngine.shared.trashStaged() })
    }

    /// ⑧ 徕卡双幕帘机械快门声
    func playCameraShutter() {
        play(.cameraShutter, volume: 0.85)
        guard HapticEngine.shared.isEnabled else { return }
        playHapticEvents([
            (time: 0.00, intensity: 0.90, sharpness: 0.95),
            (time: 0.042, intensity: 0.65, sharpness: 0.80)
        ], fallback: { HapticEngine.shared.iceboxFrozen() })
    }

    /// ⑨ 能量拔河蓄力脉冲
    func playTugStrike(tensionRatio: Double) {
        let clamped = max(0.0, min(1.0, tensionRatio))
        play(.tugStrike, volume: Float(0.60 + 0.32 * clamped), rate: Float(0.88 + 0.36 * clamped))
        guard HapticEngine.shared.isEnabled else { return }
        playHapticEvents([
            (time: 0.00, intensity: Float(0.62 + 0.38 * clamped), sharpness: Float(0.65 + 0.30 * clamped))
        ], fallback: { HapticEngine.shared.trashStaged() })
    }

    /// ⑩ 聚变核心能量吸收
    func playReactorCharge(fillRatio: Double) {
        let clamped = max(0.0, min(1.2, fillRatio))
        play(.reactorCharge, volume: 0.78, rate: Float(0.86 + 0.42 * clamped))
        guard HapticEngine.shared.isEnabled else { return }
        playHapticEvents([
            (time: 0.00, intensity: 0.72, sharpness: 0.60),
            (time: 0.07, intensity: 0.88, sharpness: 0.82)
        ], fallback: { HapticEngine.shared.keepConfirmed() })
    }

    /// ③ 极速倒计时秒针脉冲
    func playCountdownTick(urgent: Bool) {
        play(.countdownTick, volume: urgent ? 0.75 : 0.48, rate: urgent ? 1.22 : 1.0)
        guard HapticEngine.shared.isEnabled else { return }
        playHapticEvents([
            (time: 0.0, intensity: urgent ? 0.75 : 0.42, sharpness: 0.90)
        ], fallback: { HapticEngine.shared.thresholdTick() })
    }

    /// 冠军加冕 / 50MB 满载礼花胜利交响
    func playVictoryFanfare() {
        play(.victoryFanfare, volume: 0.90)
        guard HapticEngine.shared.isEnabled else { return }
        playHapticEvents([
            (time: 0.00, intensity: 0.85, sharpness: 0.75),
            (time: 0.11, intensity: 0.75, sharpness: 0.80),
            (time: 0.22, intensity: 0.92, sharpness: 0.85),
            (time: 0.36, intensity: 1.00, sharpness: 0.92)
        ], fallback: { HapticEngine.shared.sprintMilestoneReached() })
    }

    func playDecisionOutcome(keep: Bool) {
        if keep {
            play(.keepChime, volume: 0.70)
            HapticEngine.shared.keepConfirmed()
        } else {
            play(.dropThud, volume: 0.68)
            HapticEngine.shared.trashStaged()
        }
    }

    private func playHapticEvents(
        _ points: [(time: TimeInterval, intensity: Float, sharpness: Float)],
        fallback: () -> Void
    ) {
        guard supportsCoreHaptics, let engine = hapticEngine else {
            fallback()
            return
        }
        let events: [CHHapticEvent] = points.map { pt in
            CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: pt.intensity),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: pt.sharpness)
                ],
                relativeTime: pt.time
            )
        }
        do {
            try engine.start()
            let pattern = try CHHapticPattern(events: events, parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            fallback()
        }
    }

    // MARK: - 纯数学 44.1kHz 16-bit 单声道 PCM WAV 离线波形合成器

    nonisolated private static func synthesizeAllWaveforms() -> [ArcadeSFX: Data] {
        let sr: Double = 44_100.0
        var out: [ArcadeSFX: Data] = [:]

        // 1. 金币弹指泛音叮声 (FM 金属钟琴泛音列)
        out[.coinLaunch] = renderWAV(duration: 0.42, sampleRate: sr) { t in
            let env = exp(-t * 8.5)
            let p1 = sin(2.0 * .pi * 2460.0 * t) * 0.52
            let p2 = sin(2.0 * .pi * 3890.0 * t) * 0.31 * exp(-t * 11.0)
            let p3 = sin(2.0 * .pi * 5640.0 * t) * 0.17 * exp(-t * 16.0)
            return (p1 + p2 + p3) * env
        }

        // 2. 金币重锤落台声 (低频木台冲击 + 金属余韵)
        out[.coinLand] = renderWAV(duration: 0.26, sampleRate: sr) { t in
            let thud = sin(2.0 * .pi * (240.0 * exp(-t * 18.0) + 95.0) * t) * exp(-t * 28.0) * 0.65
            let ring = (sin(2.0 * .pi * 1720.0 * t) + 0.5 * sin(2.0 * .pi * 2890.0 * t)) * exp(-t * 14.0) * 0.35
            return thud + ring
        }

        // 3. 转盘棘轮机械拨片清脆咔哒声
        out[.wheelTick] = renderWAV(duration: 0.028, sampleRate: sr) { t in
            let freq = 1650.0 * exp(-t * 75.0) + 320.0
            return sin(2.0 * .pi * freq * t) * exp(-t * 115.0) * 0.9
        }

        // 4. 转盘开奖四音琶音 (C5 - E5 - G5 - D6)
        out[.wheelJackpot] = renderWAV(duration: 0.56, sampleRate: sr) { t in
            let notes: [(start: Double, freq: Double)] = [
                (0.00, 523.25), (0.07, 659.25), (0.14, 783.99), (0.21, 1174.66)
            ]
            var acc = 0.0
            for n in notes where t >= n.start {
                let dt = t - n.start
                let env = exp(-dt * 7.2) * min(1.0, dt * 180.0)
                acc += (sin(2.0 * .pi * n.freq * dt) + 0.28 * sin(4.0 * .pi * n.freq * dt)) * env * 0.28
            }
            return acc
        }

        // 5. 刮刮卡金属箔细沙摩擦声
        out[.scratchGrain] = renderWAV(duration: 0.052, sampleRate: sr) { t in
            let pseudoNoise = sin(t * 97_431.0) * cos(t * 43_117.0)
            let carrier = sin(2.0 * .pi * 2950.0 * t)
            let env = sin(.pi * min(1.0, t / 0.052))
            return (0.65 * pseudoNoise + 0.35 * carrier) * env * 0.55
        }

        // 6. 行李箱金属锁扣清脆闭合声
        out[.suitcaseLatch] = renderWAV(duration: 0.09, sampleRate: sr) { t in
            let click1 = sin(2.0 * .pi * 1180.0 * t) * exp(-t * 85.0) * 0.7
            let click2 = t > 0.028 ? sin(2.0 * .pi * 1840.0 * (t - 0.028)) * exp(-(t - 0.028) * 70.0) * 0.65 : 0.0
            return click1 + click2
        }

        // 7. 肥皂泡张力破裂水滴啵声 (指数上扬扫频 + 气泡脆响)
        out[.bubblePop] = renderWAV(duration: 0.11, sampleRate: sr) { t in
            let sweepFreq = 340.0 + 1480.0 * pow(min(1.0, t / 0.065), 1.7)
            let blop = sin(2.0 * .pi * sweepFreq * t) * exp(-t * 26.0) * 0.82
            let snap = t > 0.045 ? sin(t * 81_200.0) * exp(-(t - 0.045) * 140.0) * 0.35 : 0.0
            return blop + snap
        }

        // 8. 徕卡机械双帘快门声
        out[.cameraShutter] = renderWAV(duration: 0.095, sampleRate: sr) { t in
            let curtainA = (sin(2.0 * .pi * 920.0 * t) + 0.6 * sin(t * 68_000.0)) * exp(-t * 95.0) * 0.68
            let curtainB = t > 0.042
                ? (sin(2.0 * .pi * 680.0 * (t - 0.042)) + 0.5 * sin((t - 0.042) * 54_000.0)) * exp(-(t - 0.042) * 85.0) * 0.62
                : 0.0
            return curtainA + curtainB
        }

        // 9. 拔河脉冲重击声
        out[.tugStrike] = renderWAV(duration: 0.12, sampleRate: sr) { t in
            let punch = sin(2.0 * .pi * (165.0 * exp(-t * 22.0) + 65.0) * t) * exp(-t * 24.0) * 0.78
            let spark = sin(2.0 * .pi * 1320.0 * t) * exp(-t * 55.0) * 0.28
            return punch + spark
        }

        // 10. 聚变能量吸收上扬晶音
        out[.reactorCharge] = renderWAV(duration: 0.24, sampleRate: sr) { t in
            let f = 440.0 + 660.0 * (t / 0.24)
            let env = sin(.pi * min(1.0, t / 0.24)) * exp(-t * 3.5)
            return (sin(2.0 * .pi * f * t) + 0.35 * sin(2.0 * .pi * f * 1.5 * t)) * env * 0.68
        }

        // 11. 极速倒计时精密秒表声
        out[.countdownTick] = renderWAV(duration: 0.035, sampleRate: sr) { t in
            sin(2.0 * .pi * 2150.0 * t) * exp(-t * 110.0) * 0.75
        }

        // 12. 冠军加冕辉煌和弦礼花
        out[.victoryFanfare] = renderWAV(duration: 0.85, sampleRate: sr) { t in
            let chord: [(start: Double, freq: Double)] = [
                (0.00, 523.25), (0.06, 659.25), (0.12, 783.99), (0.18, 1046.50), (0.25, 1318.51)
            ]
            var acc = 0.0
            for note in chord where t >= note.start {
                let dt = t - note.start
                let env = exp(-dt * 4.2) * min(1.0, dt * 140.0)
                acc += (sin(2.0 * .pi * note.freq * dt) + 0.3 * sin(4.0 * .pi * note.freq * dt)) * env * 0.22
            }
            return acc
        }

        // 13. 保留清脆双音
        out[.keepChime] = renderWAV(duration: 0.22, sampleRate: sr) { t in
            let a = sin(2.0 * .pi * 659.25 * t) * exp(-t * 16.0) * 0.55
            let b = t > 0.055 ? sin(2.0 * .pi * 987.77 * (t - 0.055)) * exp(-(t - 0.055) * 12.0) * 0.55 : 0.0
            return a + b
        }

        // 14. 淘汰柔和低沉落袋声
        out[.dropThud] = renderWAV(duration: 0.14, sampleRate: sr) { t in
            let freq = 260.0 * exp(-t * 16.0) + 90.0
            return sin(2.0 * .pi * freq * t) * exp(-t * 22.0) * 0.72
        }

        return out
    }

    nonisolated private static func renderWAV(
        duration: Double,
        sampleRate: Double,
        generator: (Double) -> Double
    ) -> Data {
        let frameCount = max(1, Int(duration * sampleRate))
        let dataByteCount = frameCount * 2
        var pcm = Data(capacity: 44 + dataByteCount)

        func appendUInt32LE(_ v: UInt32) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { pcm.append(contentsOf: $0) }
        }
        func appendUInt16LE(_ v: UInt16) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { pcm.append(contentsOf: $0) }
        }

        // 标准 RIFF WAVE Header
        pcm.append(contentsOf: [0x52, 0x49, 0x46, 0x46]) // "RIFF"
        appendUInt32LE(UInt32(36 + dataByteCount))
        pcm.append(contentsOf: [0x57, 0x41, 0x56, 0x45]) // "WAVE"
        pcm.append(contentsOf: [0x66, 0x6D, 0x74, 0x20]) // "fmt "
        appendUInt32LE(16)                                // PCM chunk size
        appendUInt16LE(1)                                 // Linear PCM
        appendUInt16LE(1)                                 // Mono
        appendUInt32LE(UInt32(sampleRate))
        appendUInt32LE(UInt32(sampleRate) * 2)            // ByteRate
        appendUInt16LE(2)                                 // BlockAlign
        appendUInt16LE(16)                                // BitsPerSample
        pcm.append(contentsOf: [0x64, 0x61, 0x74, 0x61]) // "data"
        appendUInt32LE(UInt32(dataByteCount))

        for i in 0..<frameCount {
            let t = Double(i) / sampleRate
            let clamped = max(-1.0, min(1.0, generator(t)))
            let sample = Int16(clamped * 31_000.0)
            var le = sample.littleEndian
            withUnsafeBytes(of: &le) { pcm.append(contentsOf: $0) }
        }
        return pcm
    }
}
