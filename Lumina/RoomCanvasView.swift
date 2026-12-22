//
//  RoomCanvasView.swift
//  LUMINA
//
//  The dark room: brutalist perspective architecture, a door leaking the guard's
//  flashlight, procedural chalk dust, hidden chalk clues + decoys revealed by the
//  brightness visibility curve, bonus hint arrows, floating dust, vignette and
//  the inverse luminance mask.
//

import SwiftUI

struct RoomCanvasView: View {
    let clues: [ClueItem]
    let decoys: [DecoyMark]
    let seed: UInt64
    let brightness: Double
    let guardState: GuardState
    let guardFacing: Double
    let lockedSlots: Set<Int>
    let contrastMask: Bool

    private var maskStrength: Double { BrightnessMonitor.isSimulator ? 0.5 : 0.35 }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                paint(context, size: size, time: time)
            }
        }
        .background(Color.black)
        .accessibilityHidden(true)
    }

    // MARK: - Paint

    private func paint(_ context: GraphicsContext, size: CGSize, time: Double) {
        let rect = CGRect(origin: .zero, size: size)
        let b = min(max(brightness, 0), 1)
        let vis = ClueVisibility.clue(b)

        context.fill(Path(rect), with: .color(.black))

        drawArchitecture(context, size: size, brightness: b)
        drawDustTexture(context, size: size, brightness: b)
        drawDecoys(context, size: size, visibility: vis)
        drawLegend(context, size: size, visibility: vis, fullReveal: b >= ClueVisibility.fullReveal)
        drawClues(context, size: size, visibility: vis, fullReveal: b >= ClueVisibility.fullReveal)
        if b >= ClueVisibility.fullReveal {
            drawHintArrows(context, size: size)
        }
        drawLockedMarks(context, size: size, visibility: vis)
        drawFloatingDust(context, size: size, brightness: b, time: time)

        // Vignette.
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        context.fill(
            Path(rect),
            with: .radialGradient(
                Gradient(colors: [.clear, .black.opacity(0.85)]),
                center: center,
                startRadius: min(size.width, size.height) * 0.28,
                endRadius: max(size.width, size.height) * 0.75
            )
        )

        // Inverse luminance mask: contrast follows the brightness value directly.
        if contrastMask {
            context.fill(Path(rect), with: .color(.black.opacity((1 - b) * maskStrength)))
        }
    }

    // MARK: Architecture

    private func drawArchitecture(_ context: GraphicsContext, size: CGSize, brightness b: Double) {
        let w = size.width
        let h = size.height
        let ambient = 0.025 + 0.16 * b
        let wall = CGRect(x: w * 0.2, y: h * 0.26, width: w * 0.6, height: h * 0.36)
        let line = StrokeStyle(lineWidth: 1, lineCap: .round)

        var frame = Path()
        frame.addRect(wall)
        frame.move(to: .zero)
        frame.addLine(to: CGPoint(x: wall.minX, y: wall.minY))
        frame.move(to: CGPoint(x: w, y: 0))
        frame.addLine(to: CGPoint(x: wall.maxX, y: wall.minY))
        frame.move(to: CGPoint(x: 0, y: h))
        frame.addLine(to: CGPoint(x: wall.minX, y: wall.maxY))
        frame.move(to: CGPoint(x: w, y: h))
        frame.addLine(to: CGPoint(x: wall.maxX, y: wall.maxY))
        context.stroke(frame, with: .color(.white.opacity(ambient)), style: line)

        // Floor seams.
        var seams = Path()
        for i in 1..<6 {
            let t = CGFloat(i) / 6
            seams.move(to: CGPoint(x: wall.minX + wall.width * t, y: wall.maxY))
            seams.addLine(to: CGPoint(x: w * t, y: h))
        }
        for i in 1..<4 {
            let t = CGFloat(i) / 4
            let y = wall.maxY + (h - wall.maxY) * t * t
            let inset = wall.minX * (1 - t * t)
            seams.move(to: CGPoint(x: inset, y: y))
            seams.addLine(to: CGPoint(x: w - inset, y: y))
        }
        context.stroke(seams, with: .color(.white.opacity(ambient * 0.5)),
                       style: StrokeStyle(lineWidth: 0.8, lineCap: .round, dash: [3, 6]))

        // Door in the back wall.
        let door = CGRect(x: w * 0.5 - w * 0.08, y: wall.maxY - h * 0.2, width: w * 0.16, height: h * 0.2)
        context.stroke(Path(door), with: .color(.white.opacity(ambient * 1.3)), style: line)

        // Guard's flashlight leaking under the door.
        let leak = 0.06 + 0.7 * guardFacing
        var crack = Path()
        crack.move(to: CGPoint(x: door.minX + 2, y: door.maxY))
        crack.addLine(to: CGPoint(x: door.maxX - 2, y: door.maxY))
        context.stroke(crack, with: .color(guardState.color.opacity(leak)),
                       style: StrokeStyle(lineWidth: 1.5, lineCap: .round))

        var spill = Path()
        spill.move(to: CGPoint(x: door.minX, y: door.maxY))
        spill.addLine(to: CGPoint(x: door.maxX, y: door.maxY))
        spill.addLine(to: CGPoint(x: door.maxX + w * 0.12, y: door.maxY + h * 0.12))
        spill.addLine(to: CGPoint(x: door.minX - w * 0.12, y: door.maxY + h * 0.12))
        spill.closeSubpath()
        context.fill(
            spill,
            with: .linearGradient(
                Gradient(colors: [guardState.color.opacity(0.22 * guardFacing), .clear]),
                startPoint: CGPoint(x: door.midX, y: door.maxY),
                endPoint: CGPoint(x: door.midX, y: door.maxY + h * 0.12)
            )
        )
    }

    // MARK: Chalk dust texture

    private func drawDustTexture(_ context: GraphicsContext, size: CGSize, brightness b: Double) {
        var rng = SeededGenerator(seed: seed)
        var faint = Path()
        var strong = Path()
        for i in 0..<420 {
            let x = rng.unit() * size.width
            let y = rng.unit() * size.height
            let d = 0.6 + rng.unit() * 1.0
            let r = CGRect(x: x, y: y, width: d, height: d)
            if i % 4 == 0 { strong.addRect(r) } else { faint.addRect(r) }
        }
        let k = 0.25 + b
        context.fill(faint, with: .color(Palette.chalk.opacity(0.025 * k)))
        context.fill(strong, with: .color(Palette.chalk.opacity(0.06 * k)))

        // A few old chalk smears.
        var smears = Path()
        for _ in 0..<12 {
            let x = rng.unit() * size.width
            let y = rng.unit() * size.height
            let len = 10 + rng.unit() * 30
            let angle = rng.unit() * Double.pi
            smears.move(to: CGPoint(x: x, y: y))
            smears.addLine(to: CGPoint(x: x + CGFloat(cos(angle)) * len, y: y + CGFloat(sin(angle)) * len))
        }
        context.stroke(smears, with: .color(Palette.chalk.opacity(0.03 * k)),
                       style: StrokeStyle(lineWidth: 3, lineCap: .round))
    }

    // MARK: Decoys

    private func drawDecoys(_ context: GraphicsContext, size: CGSize, visibility vis: Double) {
        let alpha = vis * 0.55
        guard alpha > 0.005 else { return }
        let color = Palette.chalk.opacity(alpha)
        let style = StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round)

        for decoy in decoys {
            var c = context
            c.translateBy(x: decoy.position.x * size.width, y: decoy.position.y * size.height)
            c.rotate(by: .degrees(decoy.rotation))

            switch decoy.kind {
            case .scratch(let length):
                var rng = SeededGenerator(seed: seed &+ UInt64(decoy.id) &* 977)
                var p = Path()
                p.move(to: CGPoint(x: -length / 2, y: 0))
                let steps = 5
                for s in 1...steps {
                    let x = -length / 2 + length * CGFloat(s) / CGFloat(steps)
                    p.addLine(to: CGPoint(x: x, y: CGFloat(rng.unit() * 8 - 4)))
                }
                c.stroke(p, with: .color(color), style: style)

            case .struckDigit(let digit):
                c.draw(Text("\(digit)").font(.mono(24, weight: .light)).foregroundStyle(color),
                       at: .zero, anchor: .center)
                var strike = Path()
                strike.move(to: CGPoint(x: -12, y: 6))
                strike.addLine(to: CGPoint(x: 12, y: -6))
                c.stroke(strike, with: .color(color), style: style)

            case .tally(let count):
                var p = Path()
                for i in 0..<count {
                    let x = CGFloat(i) * 6 - CGFloat(count) * 3
                    p.move(to: CGPoint(x: x, y: -9))
                    p.addLine(to: CGPoint(x: x, y: 9))
                }
                if count >= 5 {
                    p.move(to: CGPoint(x: -CGFloat(count) * 3 - 3, y: 7))
                    p.addLine(to: CGPoint(x: CGFloat(count) * 3 - 3, y: -7))
                }
                c.stroke(p, with: .color(color), style: style)

            case .smudge:
                var p = Path()
                for i in 0..<4 {
                    let y = CGFloat(i) * 4 - 6
                    p.move(to: CGPoint(x: -10, y: y))
                    p.addLine(to: CGPoint(x: 10 - CGFloat(i) * 3, y: y + 1))
                }
                c.stroke(p, with: .color(color.opacity(0.6)),
                         style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            }
        }
    }

    // MARK: Legend (sequence key)

    private func drawLegend(_ context: GraphicsContext, size: CGSize, visibility vis: Double, fullReveal: Bool) {
        guard vis > 0.005 else { return }
        let alpha = min(1, vis * 0.9)
        let color = (fullReveal ? Palette.amber : Palette.chalk).opacity(alpha)
        let y = size.height * 0.195
        let spacing: CGFloat = 34
        let startX = size.width / 2 - spacing * 1.5 + 18
        let style = StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)

        context.draw(
            Text("SEQ").font(.mono(10, weight: .semibold)).foregroundStyle(color),
            at: CGPoint(x: startX - 38, y: y),
            anchor: .center
        )
        for (i, kind) in GlyphKind.allCases.enumerated() {
            let cx = startX + CGFloat(i) * spacing
            let glyphRect = CGRect(x: cx - 7, y: y - 7, width: 14, height: 14)
            context.stroke(ClueGlyphShape(kind: kind).path(in: glyphRect), with: .color(color), style: style)
            if i < 3 {
                var arrow = Path()
                arrow.move(to: CGPoint(x: cx + 13, y: y))
                arrow.addLine(to: CGPoint(x: cx + 21, y: y))
                arrow.move(to: CGPoint(x: cx + 18, y: y - 3))
                arrow.addLine(to: CGPoint(x: cx + 21, y: y))
                arrow.addLine(to: CGPoint(x: cx + 18, y: y + 3))
                context.stroke(arrow, with: .color(color.opacity(0.7)),
                               style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))
            }
        }
    }

    // MARK: Clues

    private func drawClues(_ context: GraphicsContext, size: CGSize, visibility vis: Double, fullReveal: Bool) {
        guard vis > 0.003 else { return }
        let digitAlpha = ClueVisibility.digit(vis)

        for clue in clues {
            var c = context
            c.translateBy(x: clue.position.x * size.width, y: clue.position.y * size.height)
            c.rotate(by: .degrees(clue.rotation))
            if fullReveal {
                c.addFilter(.shadow(color: Palette.chalk.opacity(0.55), radius: 6))
            }

            let glyphSize: CGFloat = 32 * clue.scale
            let glyphRect = CGRect(x: -18 - glyphSize / 2, y: -glyphSize / 2, width: glyphSize, height: glyphSize)
            let path = ClueGlyphShape(kind: clue.glyph).path(in: glyphRect)

            // Two offset passes give a dry, grainy chalk edge.
            c.stroke(path, with: .color(Palette.chalk.opacity(vis)),
                     style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            c.stroke(path.offsetBy(dx: 0.7, dy: 0.5), with: .color(Palette.chalk.opacity(vis * 0.4)),
                     style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round, dash: [2, 1.5]))

            if digitAlpha > 0.003 {
                let text = Text("\(clue.digit)")
                    .font(.mono(30 * clue.scale, weight: .light))
                    .foregroundStyle(Palette.chalk.opacity(digitAlpha))
                c.draw(text, at: CGPoint(x: 20, y: 0), anchor: .center)
                c.draw(
                    Text("\(clue.digit)")
                        .font(.mono(30 * clue.scale, weight: .light))
                        .foregroundStyle(Palette.chalk.opacity(digitAlpha * 0.3)),
                    at: CGPoint(x: 20.8, y: 0.6),
                    anchor: .center
                )
            }
        }
    }

    // MARK: Bonus hint arrows (full reveal only)

    private func drawHintArrows(_ context: GraphicsContext, size: CGSize) {
        let ordered = clues.sorted { $0.slot < $1.slot }
        let points = ordered.map { CGPoint(x: $0.position.x * size.width, y: $0.position.y * size.height) }
        let color = Palette.amber.opacity(0.75)

        for i in 0..<max(0, points.count - 1) {
            let a = points[i]
            let b = points[i + 1]
            let dx = b.x - a.x
            let dy = b.y - a.y
            let len = hypot(dx, dy)
            guard len > 80 else { continue }
            let ux = dx / len
            let uy = dy / len
            let start = CGPoint(x: a.x + ux * 40, y: a.y + uy * 40)
            let end = CGPoint(x: b.x - ux * 40, y: b.y - uy * 40)

            var line = Path()
            line.move(to: start)
            line.addLine(to: end)
            context.stroke(line, with: .color(color),
                           style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [4, 5]))

            let angle = atan2(dy, dx)
            var head = Path()
            for side: CGFloat in [-1, 1] {
                let theta: CGFloat = angle + CGFloat.pi - side * 0.45
                head.move(to: end)
                head.addLine(to: CGPoint(x: end.x + cos(theta) * 9, y: end.y + sin(theta) * 9))
            }
            context.stroke(head, with: .color(color), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
        }

        for (i, p) in points.enumerated() {
            context.draw(
                Text("\(i + 1)").font(.mono(10, weight: .bold)).foregroundStyle(Palette.amber),
                at: CGPoint(x: p.x - 40, y: p.y - 24),
                anchor: .center
            )
        }
    }

    // MARK: Locked marks

    private func drawLockedMarks(_ context: GraphicsContext, size: CGSize, visibility vis: Double) {
        guard !lockedSlots.isEmpty else { return }
        let alpha = max(0.12, vis)
        var marks = Path()
        for clue in clues where lockedSlots.contains(clue.slot) {
            let p = CGPoint(x: clue.position.x * size.width, y: clue.position.y * size.height)
            marks.move(to: CGPoint(x: p.x - 36, y: p.y + 26))
            marks.addLine(to: CGPoint(x: p.x - 36, y: p.y + 30))
            marks.addLine(to: CGPoint(x: p.x + 36, y: p.y + 30))
            marks.addLine(to: CGPoint(x: p.x + 36, y: p.y + 26))
        }
        context.stroke(marks, with: .color(Palette.amber.opacity(alpha)),
                       style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))
    }

    // MARK: Floating dust motes

    private func drawFloatingDust(_ context: GraphicsContext, size: CGSize, brightness b: Double, time: Double) {
        var rng = SeededGenerator(seed: seed ^ 0xD05D)
        for _ in 0..<44 {
            let baseX = rng.unit() * size.width
            let baseY = rng.unit() * size.height
            let speed = 4 + rng.unit() * 10
            let phase = rng.unit() * 2 * Double.pi
            let radius = 0.6 + rng.unit() * 1.4

            var y = (Double(baseY) - time * speed).truncatingRemainder(dividingBy: Double(size.height))
            if y < 0 { y += Double(size.height) }
            let x = Double(baseX) + sin(time * 0.3 + phase) * 14
            let alpha = (0.03 + 0.32 * b) * (0.5 + 0.5 * sin(time * 1.7 + phase))
            guard alpha > 0.005 else { continue }
            let r = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: r), with: .color(Palette.chalk.opacity(alpha)))
        }
    }
}
