//
//  GameEngine.swift
//  LUMINA
//
//  @Observable game brain: 60 fps display-link loop, guard state machine,
//  exposure ("thermometer") math, room generation, keypad + win/loss, persistence.
//

import SwiftUI
import QuartzCore
import UIKit

// MARK: - Display link driver

/// Wraps CADisplayLink (which needs an NSObject target) and reports clamped frame deltas.
@MainActor
final class DisplayLinkDriver: NSObject {
    private var link: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0
    private let onFrame: (Double) -> Void

    init(onFrame: @escaping (Double) -> Void) {
        self.onFrame = onFrame
        super.init()
    }

    var isRunning: Bool { link != nil }

    func start() {
        guard link == nil else { return }
        lastTimestamp = 0
        let newLink = CADisplayLink(target: self, selector: #selector(step(_:)))
        newLink.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        newLink.add(to: .main, forMode: .common)
        link = newLink
    }

    /// Invalidating also breaks the CADisplayLink → target retain cycle.
    func stop() {
        link?.invalidate()
        link = nil
        lastTimestamp = 0
    }

    @objc private func step(_ displayLink: CADisplayLink) {
        let now = displayLink.timestamp
        defer { lastTimestamp = now }
        guard lastTimestamp > 0 else { return }
        // Clamp so a hitch (or returning from background) never teleports the simulation.
        let dt = min(max(now - lastTimestamp, 0), 0.1)
        onFrame(dt)
    }
}

// MARK: - Game engine

@MainActor
@Observable
final class GameEngine {

    private enum Keys {
        static let audio = "lumina.audioEnabled"
        static let haptics = "lumina.hapticsEnabled"
        static let contrast = "lumina.contrastMask"
        static let highest = "lumina.highestLevel"
        static let bests = "lumina.bestTimes"
    }

    // MARK: Dependencies

    let monitor: BrightnessMonitor
    let fx: HapticAudioManager
    @ObservationIgnored private var driver: DisplayLinkDriver?

    // MARK: Run state

    private(set) var state: GameState = .title
    private(set) var isPaused = false
    private(set) var level = 1
    private(set) var config = LevelConfig.make(level: 1)
    private(set) var clues: [ClueItem] = []
    private(set) var decoys: [DecoyMark] = []
    private(set) var roomSeed: UInt64 = 1
    private(set) var exposure: Double = 0
    private(set) var peakExposure: Double = 0
    private(set) var elapsed: Double = 0
    private(set) var discoveredSlots: Set<Int> = []
    private(set) var lockedSlots: Set<Int> = []
    private(set) var enteredDigits: [Int] = []
    private(set) var keypadErrorCount = 0
    private(set) var flash: Double = 0
    private(set) var lastResult: ClearResult?

    // MARK: Guard

    private(set) var guardState: GuardState = .away
    /// 0 = looking away, 1 = staring straight at the room (smoothed).
    private(set) var guardFacing: Double = 0
    /// Radar position, -1...1 with 0 = the room.
    private(set) var guardRadarX: Double = 0.8
    private(set) var guardPhaseProgress: Double = 0
    @ObservationIgnored private var guardPhaseTime: Double = 0
    @ObservationIgnored private var guardPhaseDuration: Double = 6
    @ObservationIgnored private var guardSide: Double = 1
    @ObservationIgnored private var patrolT: Double = 0
    @ObservationIgnored private var evaluating = false

    // MARK: Settings & records (persisted)

    var audioEnabled: Bool {
        didSet {
            UserDefaults.standard.set(audioEnabled, forKey: Keys.audio)
            fx.audioEnabled = audioEnabled
        }
    }

    var hapticsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(hapticsEnabled, forKey: Keys.haptics)
            fx.hapticsEnabled = hapticsEnabled
        }
    }

    /// Inverse luminance mask: darkens the room proportionally to (1 - brightness)
    /// so on-screen contrast tracks the brightness value even in a bright room / Simulator.
    var contrastMaskEnabled: Bool {
        didSet { UserDefaults.standard.set(contrastMaskEnabled, forKey: Keys.contrast) }
    }

    private(set) var highestLevel: Int
    private(set) var bestTimes: [Int: Double]

    // MARK: Derived

    var brightness: Double { monitor.brightness }
    var clueVisibility: Double { ClueVisibility.clue(brightness) }
    var code: [Int] { clues.sorted { $0.slot < $1.slot }.map(\.digit) }
    var guardMultiplier: Double { guardState.multiplier }
    var isRising: Bool { brightness > config.safeThreshold }

    // MARK: Init

    init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [
            Keys.audio: true,
            Keys.haptics: true,
            Keys.contrast: true,
            Keys.highest: 1
        ])
        monitor = BrightnessMonitor()
        fx = HapticAudioManager()
        audioEnabled = defaults.bool(forKey: Keys.audio)
        hapticsEnabled = defaults.bool(forKey: Keys.haptics)
        contrastMaskEnabled = defaults.bool(forKey: Keys.contrast)
        highestLevel = max(1, defaults.integer(forKey: Keys.highest))
        bestTimes = GameEngine.loadBests(from: defaults)

        fx.audioEnabled = audioEnabled
        fx.hapticsEnabled = hapticsEnabled
        fx.prepare()
    }

    // MARK: - Flow

    func start(level newLevel: Int) {
        level = max(1, newLevel)
        config = LevelConfig.make(level: level)
        generateRoom()

        exposure = 0
        peakExposure = 0
        elapsed = 0
        discoveredSlots = []
        lockedSlots = []
        enteredDigits = []
        lastResult = nil
        flash = 0
        isPaused = false
        evaluating = false
        patrolT = 0
        guardFacing = 0
        enterGuardState(.away, announce: false)
        guardPhaseDuration += config.graceTime

        if level > highestLevel {
            highestLevel = level
            UserDefaults.standard.set(highestLevel, forKey: Keys.highest)
        }

        state = .playing
        monitor.sample()
        if driver == nil {
            driver = DisplayLinkDriver { [weak self] dt in
                self?.tick(dt)
            }
        }
        driver?.start()
        fx.runStarted()
        fx.uiTap()
    }

    func restartLevel() { start(level: level) }
    func retry() { start(level: level) }
    func nextLevel() { start(level: level + 1) }

    func backToTitle() {
        state = .title
        isPaused = false
        enteredDigits = []
        driver?.stop()
        fx.update(dt: 1, exposure: 0, brightness: 0, safeThreshold: config.safeThreshold,
                  guardState: .away, active: false)
        fx.uiTap()
    }

    func pause() {
        guard state.isActiveRun, !isPaused else { return }
        isPaused = true
        fx.uiTap()
    }

    func resume() {
        guard isPaused else { return }
        isPaused = false
        monitor.sample()
        fx.uiTap()
    }

    func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .background:
            // Note: .inactive (Control Center pulled down) deliberately keeps the game running.
            if state.isActiveRun { isPaused = true }
        case .active:
            monitor.sample()
        default:
            break
        }
    }

    // MARK: - Keypad

    func openKeypad() {
        guard state == .playing, !isPaused else { return }
        enteredDigits = []
        state = .keypad
        fx.uiTap()
    }

    func closeKeypad() {
        guard state == .keypad else { return }
        enteredDigits = []
        state = .playing
        fx.uiTap()
    }

    func pressDigit(_ digit: Int) {
        guard state == .keypad, !isPaused, !evaluating, enteredDigits.count < 4 else { return }
        enteredDigits.append(digit)
        fx.keyPress(digit)
        if enteredDigits.count == 4 {
            evaluating = true
            // Brief beat so the 4th digit is visible before the verdict.
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(200))
                self?.evaluateCode()
            }
        }
    }

    func deleteDigit() {
        guard state == .keypad, !evaluating, !enteredDigits.isEmpty else { return }
        enteredDigits.removeLast()
        fx.uiTap()
    }

    private func evaluateCode() {
        evaluating = false
        guard state == .keypad, enteredDigits.count == 4 else {
            enteredDigits = []
            return
        }
        if enteredDigits == code {
            clearRoom()
        } else {
            keypadErrorCount += 1
            enteredDigits = []
            fx.wrongCode()
            // The rejected keypad buzz is noisy: it costs exposure.
            exposure = min(100, exposure + config.wrongCodePenalty)
            peakExposure = max(peakExposure, exposure)
            if exposure >= 100 { triggerSpotted() }
        }
    }

    // MARK: - Room interaction

    /// Tap on the room canvas: locks the nearest visible clue into the HUD code tray.
    func tapRoom(at location: CGPoint, in size: CGSize) {
        guard state == .playing, !isPaused, size.width > 0, size.height > 0 else { return }
        guard clueVisibility > 0.12 else { return }
        var best: (clue: ClueItem, distance: CGFloat)?
        for clue in clues {
            let p = CGPoint(x: clue.position.x * size.width, y: clue.position.y * size.height)
            let d = hypot(p.x - location.x, p.y - location.y)
            if d < 60, d < (best?.distance ?? .greatestFiniteMagnitude) {
                best = (clue, d)
            }
        }
        guard let hit = best?.clue, !lockedSlots.contains(hit.slot) else { return }
        lockedSlots.insert(hit.slot)
        fx.clueLocked()
    }

    // MARK: - Settings / records

    func resetRecords() {
        bestTimes = [:]
        highestLevel = 1
        UserDefaults.standard.removeObject(forKey: Keys.bests)
        UserDefaults.standard.set(1, forKey: Keys.highest)
    }

    // MARK: - Game loop

    private func tick(_ dt: Double) {
        if flash > 0 {
            flash = max(0, flash - dt * 1.6)
        }

        guard state.isActiveRun, !isPaused else {
            fx.update(dt: dt, exposure: exposure, brightness: 0, safeThreshold: config.safeThreshold,
                      guardState: guardState, active: false)
            return
        }

        elapsed += dt
        updateGuard(dt)

        let b = brightness
        updateExposure(brightness: b, dt: dt)
        updateDiscovery(brightness: b)
        fx.update(dt: dt, exposure: exposure, brightness: b, safeThreshold: config.safeThreshold,
                  guardState: guardState, active: true)

        if exposure >= 100 {
            triggerSpotted()
        }
    }

    private func enterGuardState(_ newState: GuardState, announce: Bool) {
        guardState = newState
        guardPhaseTime = 0
        switch newState {
        case .away:
            guardPhaseDuration = Double.random(in: config.awayDuration)
            guardSide = Bool.random() ? 1 : -1
        case .turning:
            guardPhaseDuration = config.turningDuration
            if announce { fx.turningWarning() }
        case .watching:
            guardPhaseDuration = Double.random(in: config.watchingDuration)
            if announce { fx.watchingAlert() }
        }
    }

    private func updateGuard(_ dt: Double) {
        guardPhaseTime += dt
        patrolT += dt
        if guardPhaseTime >= guardPhaseDuration {
            enterGuardState(guardState.next, announce: true)
        }
        guardPhaseProgress = min(1, guardPhaseTime / max(0.01, guardPhaseDuration))

        let target: Double
        switch guardState {
        case .away: target = 0
        case .turning: target = 0.2 + 0.5 * guardPhaseProgress
        case .watching: target = 1
        }
        guardFacing += (target - guardFacing) * min(1, dt * 5)

        let wander = 0.35 + 0.6 * abs(sin(patrolT * 0.7))
        let jitter = sin(patrolT * 3.1) * 0.04
        guardRadarX = guardSide * wander * (1 - guardFacing) + jitter * guardFacing
    }

    /// exposure += (brightness - safe) * multiplier * gainRate * dt   (bright)
    /// exposure -= decay * dt                                         (dark)
    private func updateExposure(brightness b: Double, dt: Double) {
        let safe = config.safeThreshold
        if b > safe {
            var gain = (b - safe) * guardState.multiplier * config.gainRate
            if b >= ClueVisibility.fullReveal {
                gain *= 1.6 // flood light: rapid spike
            }
            exposure += gain * dt
        } else {
            let darkness = safe > 0 ? (safe - b) / safe : 1
            let awayBonus = guardState == .away ? 1.6 : 1.0
            exposure -= config.decayRate * awayBonus * (0.55 + 0.45 * darkness) * dt
        }
        exposure = min(100, max(0, exposure))
        peakExposure = max(peakExposure, exposure)
    }

    private func updateDiscovery(brightness b: Double) {
        guard ClueVisibility.clue(b) >= 0.55 else { return }
        var foundNew = false
        for clue in clues where !discoveredSlots.contains(clue.slot) {
            discoveredSlots.insert(clue.slot)
            foundNew = true
        }
        if foundNew { fx.clueDiscovered() }
    }

    private func triggerSpotted() {
        guard state.isActiveRun else { return }
        exposure = 100
        peakExposure = 100
        state = .spotted
        flash = 1
        evaluating = false
        enteredDigits = []
        fx.capture()
    }

    private func clearRoom() {
        let previous = bestTimes[level]
        let isBest = previous.map { elapsed < $0 } ?? true
        if isBest {
            bestTimes[level] = elapsed
            saveBests()
        }
        if level + 1 > highestLevel {
            highestLevel = level + 1
            UserDefaults.standard.set(highestLevel, forKey: Keys.highest)
        }
        lastResult = ClearResult(
            level: level,
            time: elapsed,
            peakExposure: peakExposure,
            previousBest: previous,
            isNewBest: isBest,
            code: code
        )
        state = .cleared
        fx.unlock()
    }

    // MARK: - Room generation

    /// Distance in points on a reference 390×800 portrait canvas.
    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot((a.x - b.x) * 390, (a.y - b.y) * 800)
    }

    private func generateRoom() {
        roomSeed = UInt64.random(in: 1...(UInt64.max / 2))

        // 4 non-overlapping clue positions (rejection sampling with periodic restarts).
        var points: [CGPoint] = []
        var attempts = 0
        while points.count < 4 && attempts < 4000 {
            attempts += 1
            let p = CGPoint(x: CGFloat.random(in: 0.16...0.80), y: CGFloat.random(in: 0.25...0.76))
            if points.allSatisfy({ Self.distance(p, $0) >= 125 }) {
                points.append(p)
            }
            if attempts % 500 == 0 && points.count < 4 {
                points.removeAll()
            }
        }
        if points.count < 4 {
            let anchors = [CGPoint(x: 0.3, y: 0.33), CGPoint(x: 0.7, y: 0.42),
                           CGPoint(x: 0.3, y: 0.6), CGPoint(x: 0.68, y: 0.7)]
            points = anchors.shuffled().map {
                CGPoint(x: $0.x + CGFloat.random(in: -0.04...0.04), y: $0.y + CGFloat.random(in: -0.03...0.03))
            }
        }

        clues = GlyphKind.allCases.enumerated().map { index, glyph in
            ClueItem(
                id: index,
                glyph: glyph,
                digit: Int.random(in: 0...9),
                position: points[index],
                rotation: Double.random(in: -12...12),
                scale: CGFloat.random(in: 0.9...1.15)
            )
        }

        // Decoy chalk: scratches, tallies, smudges and (level 2+) crossed-out digits.
        var decoyList: [DecoyMark] = []
        var tries = 0
        while decoyList.count < config.decoyCount && tries < 800 {
            tries += 1
            let p = CGPoint(x: CGFloat.random(in: 0.1...0.9), y: CGFloat.random(in: 0.23...0.8))
            let farFromClues = points.allSatisfy { Self.distance(p, $0) >= 85 }
            let farFromDecoys = decoyList.allSatisfy { Self.distance(p, $0.position) >= 55 }
            guard farFromClues && farFromDecoys else { continue }
            let kind: DecoyKind
            switch Int.random(in: 0..<4) {
            case 0: kind = .scratch(length: CGFloat.random(in: 18...40))
            case 1: kind = level >= 2 ? .struckDigit(Int.random(in: 0...9)) : .tally(Int.random(in: 2...5))
            case 2: kind = .tally(Int.random(in: 2...5))
            default: kind = .smudge
            }
            decoyList.append(DecoyMark(id: decoyList.count, kind: kind, position: p,
                                       rotation: Double.random(in: -25...25)))
        }
        decoys = decoyList
    }

    // MARK: - Persistence helpers

    private func saveBests() {
        var dict: [String: Double] = [:]
        for (key, value) in bestTimes {
            dict[String(key)] = value
        }
        UserDefaults.standard.set(dict, forKey: Keys.bests)
    }

    private static func loadBests(from defaults: UserDefaults) -> [Int: Double] {
        guard let raw = defaults.dictionary(forKey: Keys.bests) else { return [:] }
        var result: [Int: Double] = [:]
        for (key, value) in raw {
            if let level = Int(key), let time = value as? Double {
                result[level] = time
            }
        }
        return result
    }
}
