//
//  HapticAudioManager.swift
//  LUMINA
//
//  Core Haptics (heartbeat, clicks, capture buzz) with graceful fallback, plus a tiny
//  AVAudioEngine "synth": every sound is a PCM buffer generated in code at launch
//  (no audio assets) and played through a small pool of player nodes.
//

import AVFoundation
import CoreHaptics
import QuartzCore
import UIKit

@MainActor
final class HapticAudioManager {

    // MARK: Settings

    var audioEnabled = true {
        didSet { applyMute() }
    }
    var hapticsEnabled = true

    // MARK: Haptics

    private var hapticEngine: CHHapticEngine?
    private var hapticsNeedRestart = false
    private let supportsCoreHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    private let fallbackLight = UIImpactFeedbackGenerator(style: .light)
    private let fallbackHeavy = UIImpactFeedbackGenerator(style: .heavy)
    private let fallbackNotify = UINotificationFeedbackGenerator()

    // MARK: Audio

    private enum Sound: Hashable {
        case hum, clickA, clickB, ping, thud, discover, lock, wrong, unlock, capture, tap
    }

    private let audioEngine = AVAudioEngine()
    private let humPlayer = AVAudioPlayerNode()
    private var sfxPlayers: [AVAudioPlayerNode] = []
    private var sfxCursor = 0
    private let format: AVAudioFormat
    private var audioReady = false
    private var lastAudioRetry: CFTimeInterval = 0
    private var sounds: [Sound: AVAudioPCMBuffer] = [:]
    private var chimes: [AVAudioPCMBuffer] = []
    private var observers: [NSObjectProtocol] = []
    private var prepared = false

    // MARK: Runtime

    private var heartbeatClock: Double = 0
    private var humLevel: Float = 0

    init() {
        // Standard mono float format; this initializer only fails for invalid sample rates.
        format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    }

    // MARK: - Lifecycle

    func prepare() {
        guard !prepared else { return }
        prepared = true
        prepareHaptics()
        prepareAudio()
    }

    // MARK: - Per-frame update

    /// Drives the heartbeat haptic, Geiger light-spill clicks and the ambient hum level.
    func update(dt: Double, exposure: Double, brightness: Double, safeThreshold: Double,
                guardState: GuardState, active: Bool) {
        // Ambient hum swells with exposure.
        let target: Float = active ? Float(0.10 + 0.22 * exposure / 100.0) : 0.035
        humLevel += (target - humLevel) * Float(min(1.0, dt * 3.0))
        if audioReady {
            humPlayer.volume = audioEnabled ? humLevel : 0
        }

        guard active else {
            heartbeatClock = 0
            return
        }

        // Heartbeat: tempo steps up at 50 / 75 / 90 % exposure.
        let interval: Double?
        switch exposure {
        case 90...: interval = 0.36
        case 75..<90: interval = 0.58
        case 50..<75: interval = 0.88
        case 25..<50: interval = 1.6
        default: interval = nil
        }
        if let interval {
            heartbeatClock += dt
            if heartbeatClock >= interval {
                heartbeatClock = 0
                heartbeat(exposure: exposure)
            }
        } else {
            heartbeatClock = 0
        }

        // Geiger clicks: a Poisson process whose rate tracks light spill × guard attention.
        let spill = max(0, brightness - safeThreshold) / max(0.01, 1 - safeThreshold)
        guard spill > 0 else { return }
        let attention = 0.4 + 0.6 * min(guardState.multiplier, 3.5) / 3.5
        let rate = 0.6 + spill * spill * 26.0 * attention
        if Double.random(in: 0..<1) < rate * dt {
            play(Bool.random() ? .clickA : .clickB, volume: Float(0.18 + 0.3 * spill))
        }
    }

    func runStarted() {
        heartbeatClock = 0
        _ = ensureAudioRunning()
        if hapticsNeedRestart { restartHaptics() }
    }

    // MARK: - Cues

    func uiTap() {
        hapticTransients([(0, 0.35, 0.7)])
        play(.tap, volume: 0.25)
    }

    func clueDiscovered() {
        hapticTransients([(0, 0.45, 1.0)])
        play(.discover, volume: 0.35)
    }

    func clueLocked() {
        hapticTransients([(0, 0.8, 0.95)])
        play(.lock, volume: 0.45)
    }

    func keyPress(_ digit: Int) {
        hapticTransients([(0, 0.65, 0.85)])
        if chimes.indices.contains(digit) {
            playBuffer(chimes[digit], volume: 0.4)
        }
    }

    func turningWarning() {
        hapticTransients([(0, 0.6, 0.6), (0.11, 0.6, 0.6)])
        play(.ping, volume: 0.35)
    }

    func watchingAlert() {
        hapticTransients([(0, 0.9, 0.3)])
        play(.thud, volume: 0.5)
    }

    func wrongCode() {
        if supportsCoreHaptics {
            let events = [
                continuous(at: 0, duration: 0.28, intensity: 0.7, sharpness: 0.2),
                transient(at: 0, intensity: 0.9, sharpness: 0.5),
                transient(at: 0.12, intensity: 0.8, sharpness: 0.5),
                transient(at: 0.24, intensity: 0.7, sharpness: 0.5)
            ]
            playHaptic(events)
        } else if hapticsEnabled {
            fallbackNotify.notificationOccurred(.error)
        }
        play(.wrong, volume: 0.5)
    }

    func capture() {
        if supportsCoreHaptics {
            let events = [
                continuous(at: 0, duration: 0.75, intensity: 1.0, sharpness: 0.15),
                transient(at: 0, intensity: 1.0, sharpness: 1.0),
                transient(at: 0.06, intensity: 1.0, sharpness: 0.6),
                transient(at: 0.14, intensity: 1.0, sharpness: 0.3)
            ]
            let curve = CHHapticParameterCurve(
                parameterID: .hapticIntensityControl,
                controlPoints: [
                    CHHapticParameterCurve.ControlPoint(relativeTime: 0, value: 1.0),
                    CHHapticParameterCurve.ControlPoint(relativeTime: 0.5, value: 0.6),
                    CHHapticParameterCurve.ControlPoint(relativeTime: 0.75, value: 0.0)
                ],
                relativeTime: 0
            )
            playHaptic(events, curves: [curve])
        } else if hapticsEnabled {
            fallbackHeavy.impactOccurred(intensity: 1.0)
            fallbackNotify.notificationOccurred(.error)
        }
        play(.capture, volume: 0.75)
    }

    func unlock() {
        hapticTransients([(0, 0.5, 0.8), (0.1, 0.7, 0.9), (0.2, 1.0, 1.0)])
        play(.unlock, volume: 0.55)
    }

    // MARK: - Heartbeat

    private func heartbeat(exposure: Double) {
        let e = min(max(exposure, 0), 100) / 100.0
        if exposure < 50 {
            hapticTransients([(0, Float(0.18 + 0.2 * e), 0.3)])
            return
        }
        let lub = Float(0.35 + 0.6 * e)
        hapticTransients([(0, lub, 0.25), (0.12, lub * 0.7, 0.2)])
        play(.thud, volume: Float(0.08 + 0.2 * e))
    }

    // MARK: - Haptics engine

    private func prepareHaptics() {
        guard supportsCoreHaptics else {
            fallbackLight.prepare()
            fallbackHeavy.prepare()
            fallbackNotify.prepare()
            return
        }
        do {
            let engine = try CHHapticEngine()
            engine.playsHapticsOnly = true
            engine.isAutoShutdownEnabled = false
            engine.stoppedHandler = { @Sendable [weak self] _ in
                guard let manager = self else { return }
                Task { @MainActor in
                    manager.hapticsNeedRestart = true
                }
            }
            engine.resetHandler = { @Sendable [weak self] in
                guard let manager = self else { return }
                Task { @MainActor in
                    manager.restartHaptics()
                }
            }
            try engine.start()
            hapticEngine = engine
        } catch {
            hapticEngine = nil
        }
    }

    private func restartHaptics() {
        guard let engine = hapticEngine else { return }
        do {
            try engine.start()
            hapticsNeedRestart = false
        } catch {
            hapticsNeedRestart = true
        }
    }

    private func transient(at time: TimeInterval, intensity: Float, sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
            ],
            relativeTime: time
        )
    }

    private func continuous(at time: TimeInterval, duration: TimeInterval,
                            intensity: Float, sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
            ],
            relativeTime: time,
            duration: duration
        )
    }

    /// (time, intensity, sharpness) tuples.
    private func hapticTransients(_ taps: [(TimeInterval, Float, Float)]) {
        guard hapticsEnabled else { return }
        if supportsCoreHaptics {
            playHaptic(taps.map { transient(at: $0.0, intensity: $0.1, sharpness: $0.2) })
        } else if let first = taps.first {
            fallbackLight.impactOccurred(intensity: CGFloat(min(max(first.1, 0.1), 1.0)))
        }
    }

    private func playHaptic(_ events: [CHHapticEvent], curves: [CHHapticParameterCurve] = []) {
        guard hapticsEnabled, let engine = hapticEngine else { return }
        if hapticsNeedRestart { restartHaptics() }
        do {
            let pattern = try CHHapticPattern(events: events, parameterCurves: curves)
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            hapticsNeedRestart = true
        }
    }

    // MARK: - Audio engine

    private func prepareAudio() {
        let session = AVAudioSession.sharedInstance()
        do {
            // Ambient: respects the silent switch and mixes with the user's music.
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            // Non-fatal: the engine may still run with the default session.
        }

        buildSounds()

        audioEngine.attach(humPlayer)
        audioEngine.connect(humPlayer, to: audioEngine.mainMixerNode, format: format)
        for _ in 0..<6 {
            let player = AVAudioPlayerNode()
            audioEngine.attach(player)
            audioEngine.connect(player, to: audioEngine.mainMixerNode, format: format)
            sfxPlayers.append(player)
        }
        audioEngine.prepare()

        do {
            try audioEngine.start()
            audioReady = true
            startPlayers()
        } catch {
            audioReady = false
        }
        applyMute()

        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: audioEngine,
            queue: .main
        ) { [weak self] _ in
            guard let manager = self else { return }
            MainActor.assumeIsolated {
                manager.restartAudio()
            }
        })
        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let manager = self else { return }
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let ended = raw.flatMap { AVAudioSession.InterruptionType(rawValue: $0) } == .ended
            guard ended else { return }
            MainActor.assumeIsolated {
                manager.restartAudio()
            }
        })
    }

    private func restartAudio() {
        guard !sfxPlayers.isEmpty else { return }
        do {
            if !audioEngine.isRunning {
                try audioEngine.start()
            }
            audioReady = true
            startPlayers()
        } catch {
            audioReady = false
        }
    }

    private func startPlayers() {
        if let hum = sounds[.hum] {
            humPlayer.stop()
            humPlayer.scheduleBuffer(hum, at: nil, options: .loops, completionHandler: nil)
            humPlayer.volume = audioEnabled ? humLevel : 0
            humPlayer.play()
        }
        for player in sfxPlayers {
            player.play()
        }
    }

    private func ensureAudioRunning() -> Bool {
        if audioReady && audioEngine.isRunning { return true }
        guard !sfxPlayers.isEmpty else { return false }
        // Throttle restart attempts (e.g. during a phone-call interruption).
        let now = CACurrentMediaTime()
        guard now - lastAudioRetry > 1.0 else { return false }
        lastAudioRetry = now
        restartAudio()
        return audioReady && audioEngine.isRunning
    }

    private func applyMute() {
        audioEngine.mainMixerNode.outputVolume = audioEnabled ? 1.0 : 0.0
    }

    private func play(_ sound: Sound, volume: Float) {
        guard let buffer = sounds[sound] else { return }
        playBuffer(buffer, volume: volume)
    }

    private func playBuffer(_ buffer: AVAudioPCMBuffer, volume: Float) {
        guard audioEnabled, ensureAudioRunning(), !sfxPlayers.isEmpty else { return }
        let player = sfxPlayers[sfxCursor]
        sfxCursor = (sfxCursor + 1) % sfxPlayers.count
        player.volume = volume
        player.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
        if !player.isPlaying {
            player.play()
        }
    }

    // MARK: - Synthesis

    private func buildSounds() {
        let twoPi = 2.0 * Double.pi

        // Seamless 2 s loop: every partial completes an integer number of cycles.
        sounds[.hum] = synth(2.0) { t, _ in
            let lfo = 0.85 + 0.15 * sin(twoPi * 0.5 * t)
            let tone = 0.5 * sin(twoPi * 55 * t) + 0.25 * sin(twoPi * 110 * t) + 0.08 * sin(twoPi * 165 * t)
            return 0.4 * tone * lfo
        }

        sounds[.clickA] = synth(0.012) { t, _ in
            Double.random(in: -1...1) * exp(-t * 520)
        }
        sounds[.clickB] = synth(0.018) { t, _ in
            (0.7 * Double.random(in: -1...1) + 0.3 * sin(twoPi * 3200 * t)) * exp(-t * 380)
        }

        sounds[.ping] = synth(0.6) { t, _ in
            Self.attack(t) * (0.4 * sin(twoPi * 1320 * t) * exp(-t * 8) + 0.15 * sin(twoPi * 1980 * t) * exp(-t * 14))
        }

        sounds[.thud] = synth(0.22) { t, _ in
            let freq = 70.0 - 30.0 * min(1, t / 0.22)
            return Self.attack(t, 0.003) * 0.8 * sin(twoPi * freq * t) * exp(-t * 18)
        }

        sounds[.discover] = synth(0.08) { t, _ in
            Self.attack(t, 0.002) * 0.5 * sin(twoPi * 2400 * t) * exp(-t * 60)
        }

        sounds[.lock] = synth(0.16) { t, _ in
            let click = Double.random(in: -1...1) * exp(-t * 400) * 0.5
            let tone = sin(twoPi * 1760 * t) * exp(-t * 30) * 0.4
            return Self.attack(t, 0.001) * (click + tone)
        }

        sounds[.tap] = synth(0.04) { t, _ in
            Self.attack(t, 0.001) * 0.4 * sin(twoPi * 1100 * t) * exp(-t * 90)
        }

        sounds[.wrong] = synth(0.4) { t, p in
            let square: Double = sin(twoPi * 140 * t) >= 0 ? 1 : -1
            let gate: Double = (Int(t / 0.1) % 2 == 0) ? 1 : 0.35
            return Self.attack(t) * 0.25 * square * gate * (1 - p)
        }

        sounds[.unlock] = synth(1.0) { t, _ in
            let notes: [(start: Double, freq: Double)] = [(0, 784), (0.12, 988), (0.24, 1319)]
            var sum = 0.0
            for note in notes where t >= note.start {
                let local = t - note.start
                sum += Self.attack(local) * 0.28 * sin(twoPi * note.freq * local) * exp(-local * 5)
                sum += Self.attack(local) * 0.08 * sin(twoPi * note.freq * 2 * local) * exp(-local * 9)
            }
            return sum
        }

        sounds[.capture] = synth(1.2) { t, p in
            let fall = 90.0 - 55.0 * p
            let sawPhase = (fall * t).truncatingRemainder(dividingBy: 1.0)
            let saw = 2 * sawPhase - 1
            let noise = Double.random(in: -1...1)
            let env = (1 - p) * (1 - p)
            return Self.attack(t, 0.002) * env * (0.45 * saw + 0.35 * noise)
        }

        // Pentatonic chimes for keypad digits 0–9.
        let semitones: [Double] = [0, 2, 4, 7, 9, 12, 14, 16, 19, 21]
        chimes = semitones.compactMap { semi in
            let freq = 523.25 * pow(2.0, semi / 12.0)
            return synth(0.35) { t, _ in
                Self.attack(t, 0.002) * (0.35 * sin(twoPi * freq * t) * exp(-t * 11)
                    + 0.1 * sin(twoPi * freq * 3 * t) * exp(-t * 20))
            }
        }
    }

    private static func attack(_ t: Double, _ length: Double = 0.004) -> Double {
        min(1, t / length)
    }

    /// Renders `duration` seconds of mono audio. `sample(t, progress)` returns -1...1.
    private func synth(_ duration: Double, _ sample: (Double, Double) -> Double) -> AVAudioPCMBuffer? {
        let sampleRate = format.sampleRate
        let frames = AVAudioFrameCount(max(1.0, duration * sampleRate))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let data = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        for i in 0..<Int(frames) {
            let t = Double(i) / sampleRate
            let value = sample(t, t / duration)
            data[i] = Float(max(-1, min(1, value)))
        }
        return buffer
    }
}
