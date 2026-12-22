//
//  GameModels.swift
//  LUMINA
//
//  Core value types: game / guard state machines, clue + decoy models,
//  per-level tuning, the brightness → visibility curve, palette and formatting.
//

import SwiftUI

// MARK: - Game State

enum GameState: Equatable {
    case title
    case playing
    case keypad
    case spotted
    case cleared

    /// True while the guard is patrolling and exposure is live.
    var isActiveRun: Bool { self == .playing || self == .keypad }
}

// MARK: - Guard

enum GuardState: String, CaseIterable, Equatable {
    case away
    case turning
    case watching

    /// Exposure gain multiplier while in this state.
    var multiplier: Double {
        switch self {
        case .away: return 0.25
        case .turning: return 1.0
        case .watching: return 3.5
        }
    }

    var label: String { rawValue.uppercased() }

    var color: Color {
        switch self {
        case .away: return Palette.safe
        case .turning: return Palette.amber
        case .watching: return Palette.alert
        }
    }

    /// Aperture openness used by the Guard Sensor Eye icon (0 = closed line, 1 = wide open).
    var openness: Double {
        switch self {
        case .away: return 0.0
        case .turning: return 0.42
        case .watching: return 1.0
        }
    }

    var next: GuardState {
        switch self {
        case .away: return .turning
        case .turning: return .watching
        case .watching: return .away
        }
    }
}

// MARK: - Clues

enum GlyphKind: Int, CaseIterable, Identifiable {
    case node      // Slot 1: ringed node / concentric target
    case delta     // Slot 2: hollow delta / split prism
    case diamond   // Slot 3: crossed diamond / notched rhombus
    case reticle   // Slot 4: corner-bracketed square / reticle frame

    var id: Int { rawValue }
    var slotNumber: Int { rawValue + 1 }

    var symbol: String {
        switch self {
        case .node: return "●"
        case .delta: return "△"
        case .diamond: return "◇"
        case .reticle: return "□"
        }
    }

    var name: String {
        switch self {
        case .node: return "NODE"
        case .delta: return "DELTA"
        case .diamond: return "DIAMOND"
        case .reticle: return "RETICLE"
        }
    }
}

struct ClueItem: Identifiable, Equatable {
    let id: Int
    let glyph: GlyphKind
    let digit: Int
    /// Normalized (0...1) position inside the room canvas.
    let position: CGPoint
    /// Degrees.
    let rotation: Double
    let scale: CGFloat

    var slot: Int { glyph.rawValue }
}

enum DecoyKind: Equatable {
    case scratch(length: CGFloat)
    case struckDigit(Int)
    case tally(Int)
    case smudge
}

struct DecoyMark: Identifiable, Equatable {
    let id: Int
    let kind: DecoyKind
    let position: CGPoint
    let rotation: Double
}

// MARK: - Level tuning

struct LevelConfig: Equatable {
    let level: Int
    let awayDuration: ClosedRange<Double>
    let turningDuration: Double
    let watchingDuration: ClosedRange<Double>
    /// Brightness at or below this value is "dark": exposure decays.
    let safeThreshold: Double
    /// Exposure points per second per unit of (brightness - safe) at 1x multiplier.
    let gainRate: Double
    /// Exposure points per second shed while dark.
    let decayRate: Double
    let decoyCount: Int
    let wrongCodePenalty: Double
    /// Extra seconds of AWAY at the start of a room.
    let graceTime: Double

    static func make(level: Int) -> LevelConfig {
        let lv = max(1, level)
        let s = Double(min(lv, 8) - 1) // 0...7, difficulty plateaus at level 8
        let awayLow = max(2.4, 6.0 - 0.75 * s)
        let awayHigh = max(awayLow + 1.2, 9.0 - 1.0 * s)
        let turning = max(1.0, 2.2 - 0.22 * s)
        let watchLow = 2.6 + 0.3 * s
        let watchHigh = watchLow + 1.2
        return LevelConfig(
            level: lv,
            awayDuration: awayLow...awayHigh,
            turningDuration: turning,
            watchingDuration: watchLow...watchHigh,
            safeThreshold: 0.20,
            gainRate: 22.0 + 2.0 * s,
            decayRate: max(14.0, 26.0 - 1.5 * s),
            decoyCount: min(10, 2 + lv),
            wrongCodePenalty: 12.0 + 2.0 * s,
            graceTime: lv == 1 ? 3.0 : 1.5
        )
    }
}

struct ClearResult: Equatable {
    let level: Int
    let time: Double
    let peakExposure: Double
    let previousBest: Double?
    let isNewBest: Bool
    let code: [Int]
}

// MARK: - Brightness → visibility curve

enum ClueVisibility {
    static let darkLimit = 0.25
    static let legibleStart = 0.55
    static let fullReveal = 0.85

    /// Non-linear chalk visibility for a given physical brightness (0...1).
    ///  0.00–0.25: invisible · 0.25–0.55: faint outline · 0.55–0.85: legible · 0.85+: full reveal.
    static func clue(_ brightness: Double) -> Double {
        let b = min(max(brightness, 0), 1)
        if b < darkLimit { return 0 }
        if b < legibleStart {
            let t = (b - darkLimit) / (legibleStart - darkLimit)
            return 0.38 * t * t
        }
        if b < fullReveal {
            let t = (b - legibleStart) / (fullReveal - legibleStart)
            let smooth = t * t * (3 - 2 * t)
            return 0.38 + 0.47 * smooth
        }
        return 1
    }

    /// Digits lag behind glyph outlines so the faint band shows *where* clues are, not *what* they say.
    static func digit(_ clueVisibility: Double) -> Double {
        min(1, max(0, (clueVisibility - 0.12) / 0.6))
    }

    static func zoneName(_ brightness: Double) -> String {
        switch brightness {
        case ..<darkLimit: return "DARK · HIDDEN"
        case ..<legibleStart: return "FAINT · LOW SPILL"
        case ..<fullReveal: return "LEGIBLE · SPILLING"
        default: return "FLOOD · EXPOSED"
        }
    }

    static func zoneColor(_ brightness: Double) -> Color {
        switch brightness {
        case ..<darkLimit: return Palette.safe
        case ..<legibleStart: return Palette.text
        case ..<fullReveal: return Palette.amber
        default: return Palette.alert
        }
    }
}

// MARK: - Deterministic RNG (procedural textures)

struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed &+ 0x9E37_79B9_7F4A_7C15
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Uniform Double in [0, 1).
    mutating func unit() -> Double {
        Double(next() >> 11) / 9_007_199_254_740_992.0
    }
}

// MARK: - Palette & typography

enum Palette {
    static let oled = Color.black
    static let panel = Color(hex: 0x0A0A0A)
    static let text = Color(hex: 0xE6E6E6)
    static let dim = Color(hex: 0x8A8A8A)
    static let chalk = Color(hex: 0xE9E5D6)
    static let safe = Color(hex: 0x30D158)
    static let amber = Color(hex: 0xFF9F0A)
    static let alert = Color(hex: 0xFF3B30)
    static let hairline = Color.white.opacity(0.16)
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: opacity
        )
    }
}

extension Font {
    static func mono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

enum Fmt {
    /// mm:ss.t
    static func time(_ seconds: Double) -> String {
        let clamped = max(0, seconds)
        let minutes = Int(clamped) / 60
        let rest = clamped - Double(minutes * 60)
        return String(format: "%02d:%04.1f", minutes, rest)
    }

    static func room(_ level: Int) -> String {
        String(format: "%02d", level)
    }

    static func percent(_ unit: Double) -> String {
        "\(Int((min(max(unit, 0), 1) * 100).rounded()))%"
    }
}
