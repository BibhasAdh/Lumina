//
//  IconShapes.swift
//  LUMINA
//
//  100% procedural vector icons: clue glyphs, animated Guard Sensor Eye,
//  live Brightness Filament, 3×3 keypad grid and consistent HUD SF Symbols.
//

import SwiftUI

// MARK: - Clue Glyph Set

/// Single-stroke geometric chalk marks. Stroke with 1.5pt rounded caps.
struct ClueGlyphShape: Shape {
    var kind: GlyphKind

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let r = side / 2
        let cx = rect.midX
        let cy = rect.midY
        var p = Path()

        switch kind {
        case .node:
            // Outer ring, inner ring, solid core (a tiny stroked circle reads as filled).
            p.addEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
            let mid = r * 0.55
            p.addEllipse(in: CGRect(x: cx - mid, y: cy - mid, width: mid * 2, height: mid * 2))
            let core = max(1.0, r * 0.12)
            p.addEllipse(in: CGRect(x: cx - core, y: cy - core, width: core * 2, height: core * 2))

        case .delta:
            // Hollow triangle split by a prism line from apex to base.
            let apex = CGPoint(x: cx, y: cy - r)
            let left = CGPoint(x: cx - r * 0.95, y: cy + r * 0.72)
            let right = CGPoint(x: cx + r * 0.95, y: cy + r * 0.72)
            p.move(to: apex)
            p.addLine(to: right)
            p.addLine(to: left)
            p.closeSubpath()
            p.move(to: CGPoint(x: cx, y: cy - r * 0.35))
            p.addLine(to: CGPoint(x: cx + r * 0.18, y: cy + r * 0.72))

        case .diamond:
            // Rhombus with a notched cross inside.
            p.move(to: CGPoint(x: cx, y: cy - r))
            p.addLine(to: CGPoint(x: cx + r * 0.82, y: cy))
            p.addLine(to: CGPoint(x: cx, y: cy + r))
            p.addLine(to: CGPoint(x: cx - r * 0.82, y: cy))
            p.closeSubpath()
            let arm = r * 0.42
            p.move(to: CGPoint(x: cx - arm, y: cy))
            p.addLine(to: CGPoint(x: cx + arm, y: cy))
            p.move(to: CGPoint(x: cx, y: cy - arm))
            p.addLine(to: CGPoint(x: cx, y: cy + arm))

        case .reticle:
            // Four corner brackets framing a small square.
            let h = r * 0.92
            let l = r * 0.42
            let corners: [(CGFloat, CGFloat)] = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
            for (sx, sy) in corners {
                let corner = CGPoint(x: cx + sx * h, y: cy + sy * h)
                p.move(to: CGPoint(x: corner.x, y: corner.y - sy * l))
                p.addLine(to: corner)
                p.addLine(to: CGPoint(x: corner.x - sx * l, y: corner.y))
            }
            let inner = r * 0.3
            p.addRect(CGRect(x: cx - inner, y: cy - inner, width: inner * 2, height: inner * 2))
        }
        return p
    }
}

struct ClueGlyphView: View {
    let kind: GlyphKind
    var size: CGFloat = 16
    var color: Color = Palette.chalk
    var lineWidth: CGFloat = 1.5

    var body: some View {
        ClueGlyphShape(kind: kind)
            .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .padding(lineWidth / 2)
    }
}

// MARK: - Guard Sensor Eye

/// Lens outline that morphs from a flat line (0) to a wide almond (1).
struct EyeApertureShape: Shape {
    var openness: Double

    var animatableData: Double {
        get { openness }
        set { openness = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let inset = rect.width * 0.16
        let left = CGPoint(x: rect.minX + inset, y: rect.midY)
        let right = CGPoint(x: rect.maxX - inset, y: rect.midY)
        // A quadratic's peak is half its control offset, so double it.
        let lift = rect.height * 0.5 * CGFloat(min(max(openness, 0), 1)) * 2 * 0.9
        var p = Path()
        p.move(to: left)
        p.addQuadCurve(to: right, control: CGPoint(x: rect.midX, y: rect.midY - lift))
        p.addQuadCurve(to: left, control: CGPoint(x: rect.midX, y: rect.midY + lift))
        p.closeSubpath()
        return p
    }
}

/// Vertical slit pupil + reticle ticks that only appear when the eye is wide open.
struct PupilShape: Shape {
    var openness: Double

    var animatableData: Double {
        get { openness }
        set { openness = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let t = CGFloat(min(max((openness - 0.55) / 0.45, 0), 1))
        var p = Path()
        guard t > 0.001 else { return p }
        let ph = rect.height * 0.62 * t
        let pw = max(1, rect.height * 0.2 * t)
        p.addRoundedRect(
            in: CGRect(x: rect.midX - pw / 2, y: rect.midY - ph / 2, width: pw, height: ph),
            cornerSize: CGSize(width: pw / 2, height: pw / 2)
        )
        // Reticle ticks above / below the lens.
        let tick = rect.height * 0.14 * t
        p.move(to: CGPoint(x: rect.midX, y: rect.minY - tick * 0.2))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.minY + tick))
        p.move(to: CGPoint(x: rect.midX, y: rect.maxY + tick * 0.2))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - tick))
        return p
    }
}

/// Horizontal warning ticks flanking the eye (TURNING state).
struct ApertureTicksShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let edge = rect.width * 0.11
        let rows: [(CGFloat, CGFloat)] = [(-0.28, 0.6), (0, 1.0), (0.28, 0.6)]
        for (dy, len) in rows {
            let y = rect.midY + rect.height * dy
            p.move(to: CGPoint(x: rect.minX + edge * (1 - len), y: y))
            p.addLine(to: CGPoint(x: rect.minX + edge, y: y))
            p.move(to: CGPoint(x: rect.maxX - edge, y: y))
            p.addLine(to: CGPoint(x: rect.maxX - edge * (1 - len), y: y))
        }
        return p
    }
}

/// Animated HUD icon showing what the guard is doing.
struct GuardSensorEye: View {
    let state: GuardState
    var size: CGFloat = 24

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let pulse = 0.5 + 0.5 * sin(t * (state == .watching ? 7.0 : 5.0))
            let style = StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
            ZStack {
                Circle()
                    .fill(Palette.alert)
                    .frame(width: size * 1.1, height: size * 1.1)
                    .blur(radius: size * 0.35)
                    .opacity(state == .watching ? 0.2 + 0.3 * pulse : 0)
                EyeApertureShape(openness: state.openness)
                    .stroke(state.color, style: style)
                PupilShape(openness: state.openness)
                    .stroke(state.color, style: style)
                ApertureTicksShape()
                    .stroke(state.color, style: style)
                    .opacity(state == .turning ? 0.25 + 0.75 * pulse : 0)
            }
            .frame(width: size * 1.5, height: size)
            .animation(.spring(duration: 0.45, bounce: 0.25), value: state)
        }
        .frame(width: size * 1.5, height: size)
        .accessibilityLabel("Guard \(state.label)")
    }
}

// MARK: - Brightness Filament ("thermometer" icon)

/// Bulb + filament whose radiating ticks lengthen and fade in with brightness.
struct BrightnessFilamentIcon: View {
    let level: Double
    var size: CGFloat = 20
    var color: Color = Palette.text

    var body: some View {
        Canvas { ctx, canvasSize in
            let l = min(max(level, 0), 1)
            let c = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
            let unit = min(canvasSize.width, canvasSize.height)
            let bulbR = unit * 0.17
            let lineW = max(1, unit * 0.06)
            let style = StrokeStyle(lineWidth: lineW, lineCap: .round, lineJoin: .round)

            if l > 0.02 {
                let glowR = bulbR * (1.2 + 0.8 * l)
                ctx.fill(
                    Path(ellipseIn: CGRect(x: c.x - glowR, y: c.y - glowR, width: glowR * 2, height: glowR * 2)),
                    with: .color(color.opacity(0.16 * l))
                )
            }

            ctx.stroke(
                Path(ellipseIn: CGRect(x: c.x - bulbR, y: c.y - bulbR, width: bulbR * 2, height: bulbR * 2)),
                with: .color(color.opacity(0.55 + 0.45 * l)),
                style: style
            )

            var filament = Path()
            filament.move(to: CGPoint(x: c.x - bulbR * 0.55, y: c.y + bulbR * 0.2))
            filament.addLine(to: CGPoint(x: c.x - bulbR * 0.25, y: c.y - bulbR * 0.3))
            filament.addLine(to: CGPoint(x: c.x, y: c.y + bulbR * 0.2))
            filament.addLine(to: CGPoint(x: c.x + bulbR * 0.25, y: c.y - bulbR * 0.3))
            filament.addLine(to: CGPoint(x: c.x + bulbR * 0.55, y: c.y + bulbR * 0.2))
            ctx.stroke(
                filament,
                with: .color(color.opacity(0.25 + 0.75 * l)),
                style: StrokeStyle(lineWidth: max(0.8, unit * 0.045), lineCap: .round, lineJoin: .round)
            )

            for i in 0..<12 {
                let angle = Double(i) / 12.0 * 2 * Double.pi
                let isMajor = i % 2 == 0
                let inner = bulbR + unit * 0.07
                let length = unit * (isMajor ? 0.06 + 0.2 * l : 0.03 + 0.12 * l)
                let alpha = isMajor ? (0.12 + 0.88 * l) : max(0, l * 1.3 - 0.3)
                guard alpha > 0.01 else { continue }
                let dx = CGFloat(cos(angle))
                let dy = CGFloat(sin(angle))
                var ray = Path()
                ray.move(to: CGPoint(x: c.x + dx * inner, y: c.y + dy * inner))
                ray.addLine(to: CGPoint(x: c.x + dx * (inner + length), y: c.y + dy * (inner + length)))
                ctx.stroke(ray, with: .color(color.opacity(alpha)), style: style)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Brightness \(Fmt.percent(level))")
    }
}

// MARK: - Keypad trigger (3×3 dot matrix)

struct KeypadGridIcon: View {
    var dotSize: CGFloat = 2
    var spacing: CGFloat = 5
    var color: Color = Palette.text

    var body: some View {
        let side = dotSize * 3 + spacing * 2
        Canvas { ctx, _ in
            for row in 0..<3 {
                for col in 0..<3 {
                    let rect = CGRect(
                        x: CGFloat(col) * (dotSize + spacing),
                        y: CGFloat(row) * (dotSize + spacing),
                        width: dotSize,
                        height: dotSize
                    )
                    ctx.fill(Path(ellipseIn: rect), with: .color(color))
                }
            }
        }
        .frame(width: side, height: side)
    }
}

// MARK: - HUD micro icons (SF Symbols, consistent light/monospaced styling)

enum HUDIcon {
    static let audioOn = "speaker.wave.2"
    static let audioOff = "speaker.slash"
    static let hapticsOn = "waveform.path"
    static let hapticsOff = "minus.circle"
    static let restart = "arrow.counterclockwise"
    static let settings = "slider.vertical.3"
    static let pause = "pause"
    static let resume = "play"
    static let delete = "delete.left"
    static let close = "xmark"
}

struct HUDSymbol: View {
    let name: String
    var size: CGFloat = 15

    var body: some View {
        Image(systemName: name)
            .font(.system(size: size, weight: .light, design: .monospaced))
            .symbolRenderingMode(.monochrome)
    }
}

#Preview("Icons") {
    VStack(spacing: 28) {
        HStack(spacing: 24) {
            ForEach(GlyphKind.allCases) { kind in
                ClueGlyphView(kind: kind, size: 36)
            }
        }
        HStack(spacing: 24) {
            GuardSensorEye(state: .away, size: 30)
            GuardSensorEye(state: .turning, size: 30)
            GuardSensorEye(state: .watching, size: 30)
        }
        HStack(spacing: 24) {
            BrightnessFilamentIcon(level: 0.0, size: 40)
            BrightnessFilamentIcon(level: 0.5, size: 40)
            BrightnessFilamentIcon(level: 1.0, size: 40)
            KeypadGridIcon(dotSize: 3, spacing: 6)
        }
    }
    .padding(40)
    .background(Color.black)
}
