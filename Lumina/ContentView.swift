//
//  ContentView.swift
//  LUMINA
//
//  Orchestrates the title / calibration screen, the in-game HUD (guard eye + radar,
//  brightness filament, exposure thermometer, timer), keypad, pause, SPOTTED and
//  ROOM CLEARED overlays, settings, and the Simulator brightness strip.
//

import SwiftUI

struct ContentView: View {
    @Environment(GameEngine.self) private var engine
    @State private var showSettings = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if engine.state == .title {
                TitleScreen(showSettings: $showSettings)
                    .transition(.opacity)
            } else {
                GameScreen(showSettings: $showSettings)
                    .transition(.opacity)
            }

            if BrightnessMonitor.isSimulator && engine.monitor.simulatorOverrideEnabled {
                HStack {
                    Spacer()
                    SimBrightnessStrip()
                }
            }
        }
        .animation(.easeInOut(duration: 0.35), value: engine.state == .title)
        .sheet(isPresented: $showSettings) {
            SettingsSheet()
                .environment(engine)
        }
        .statusBarHidden(engine.state != .title)
        .persistentSystemOverlays(engine.state.isActiveRun ? .hidden : .automatic)
    }
}

// MARK: - Shared styles

struct TerminalButtonStyle: ButtonStyle {
    var color: Color = Palette.text
    var filled = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.mono(14, weight: .semibold))
            .tracking(2)
            .foregroundStyle(filled ? Color.black : color)
            .padding(.vertical, 14)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
            .background(Rectangle().fill(filled ? color : Color.black.opacity(0.6)))
            .overlay(Rectangle().strokeBorder(color.opacity(0.85), lineWidth: 1))
            .opacity(configuration.isPressed ? 0.6 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .contentShape(Rectangle())
    }
}

struct HUDIconButton: View {
    let symbol: String
    var tint: Color = Palette.text
    var label: String = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HUDSymbol(name: symbol)
                .foregroundStyle(tint)
                .frame(width: 38, height: 38)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label.isEmpty ? symbol : label)
    }
}

struct StatRow: View {
    let label: String
    let value: String
    var valueColor: Color = Palette.text

    var body: some View {
        HStack {
            Text(label)
                .foregroundStyle(Palette.dim)
            Spacer()
            Text(value)
                .foregroundStyle(valueColor)
                .monospacedDigit()
        }
        .font(.mono(13))
        .padding(.vertical, 6)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Palette.hairline).frame(height: 1)
        }
    }
}

// MARK: - Title / calibration

struct TitleScreen: View {
    @Environment(GameEngine.self) private var engine
    @Binding var showSettings: Bool

    var body: some View {
        let b = engine.brightness
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("SYS/LUMINA · v1.0")
                Spacer()
                Circle().fill(Palette.alert).frame(width: 5, height: 5)
                Text("REC")
            }
            .font(.mono(10))
            .foregroundStyle(Palette.dim)

            Spacer(minLength: 20)

            AppIconArtwork(variant: .standard, size: 84)
                .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 19, style: .continuous)
                        .strokeBorder(Palette.hairline, lineWidth: 1)
                )
                .padding(.bottom, 18)

            Text("LUMINA")
                .font(.mono(42, weight: .light))
                .tracking(14)
                .foregroundStyle(Palette.text)
            Text("A SCREEN-BRIGHTNESS STEALTH GAME")
                .font(.mono(10))
                .tracking(2)
                .foregroundStyle(Palette.dim)
                .padding(.top, 6)

            Spacer(minLength: 20)

            CalibrationPanel(brightness: b)

            Spacer(minLength: 20)

            VStack(alignment: .leading, spacing: 5) {
                Text("› RAISE BRIGHTNESS → CHALK CLUES APPEAR")
                Text("› EYE TURNS RED → DROP TO DARK, FAST")
                Text("› READ ● △ ◇ □ IN ORDER → TAP ⋮⋮⋮ TO ENTER")
            }
            .font(.mono(10))
            .foregroundStyle(Palette.dim)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 18)

            VStack(spacing: 10) {
                Button("START") {
                    engine.start(level: 1)
                }
                .buttonStyle(TerminalButtonStyle(color: Palette.text, filled: true))

                if engine.highestLevel > 1 {
                    Button("CONTINUE · ROOM \(Fmt.room(engine.highestLevel))") {
                        engine.start(level: engine.highestLevel)
                    }
                    .buttonStyle(TerminalButtonStyle(color: Palette.amber))
                }
            }

            HStack {
                Text("BEST R01 \(engine.bestTimes[1].map(Fmt.time) ?? "--:--.-")")
                Spacer()
                Text("MAX ROOM \(Fmt.room(engine.highestLevel))")
            }
            .font(.mono(10))
            .foregroundStyle(Palette.dim)
            .padding(.top, 12)

            HStack(spacing: 4) {
                HUDIconButton(symbol: engine.audioEnabled ? HUDIcon.audioOn : HUDIcon.audioOff,
                              label: "Audio") {
                    engine.audioEnabled.toggle()
                }
                HUDIconButton(symbol: engine.hapticsEnabled ? HUDIcon.hapticsOn : HUDIcon.hapticsOff,
                              label: "Haptics") {
                    engine.hapticsEnabled.toggle()
                }
                Spacer()
                HUDIconButton(symbol: HUDIcon.settings, label: "Settings") {
                    showSettings = true
                }
            }
            .padding(.top, 4)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .frame(maxWidth: 520)
    }
}

struct CalibrationPanel: View {
    let brightness: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                BrightnessFilamentIcon(level: brightness, size: 44, color: Palette.text)
                VStack(alignment: .leading, spacing: 4) {
                    Text("BRIGHTNESS: \(Fmt.percent(brightness))")
                        .font(.mono(18, weight: .semibold))
                        .foregroundStyle(Palette.text)
                        .monospacedDigit()
                    Text(ClueVisibility.zoneName(brightness))
                        .font(.mono(10, weight: .semibold))
                        .tracking(1)
                        .foregroundStyle(ClueVisibility.zoneColor(brightness))
                }
                Spacer()
            }

            // Zone bar with the four visibility bands.
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.white.opacity(0.06))
                    Rectangle()
                        .fill(ClueVisibility.zoneColor(brightness).opacity(0.7))
                        .frame(width: w * CGFloat(min(max(brightness, 0), 1)))
                    ForEach([ClueVisibility.darkLimit, ClueVisibility.legibleStart, ClueVisibility.fullReveal],
                            id: \.self) { mark in
                        Rectangle()
                            .fill(Color.white.opacity(0.5))
                            .frame(width: 1)
                            .offset(x: w * CGFloat(mark))
                    }
                }
            }
            .frame(height: 6)

            HStack {
                Text("DARK")
                Spacer()
                Text("FAINT")
                Spacer()
                Text("LEGIBLE")
                Spacer()
                Text("FLOOD")
            }
            .font(.mono(8))
            .foregroundStyle(Palette.dim)

            VStack(alignment: .leading, spacing: 3) {
                Text("Swipe Control Center down to lower brightness.")
                Text("Press START when ready.")
            }
            .font(.mono(11))
            .foregroundStyle(Palette.text.opacity(0.85))
            .padding(.top, 2)
        }
        .padding(16)
        .overlay(Rectangle().strokeBorder(Palette.hairline, lineWidth: 1))
    }
}

// MARK: - Game screen

struct GameScreen: View {
    @Environment(GameEngine.self) private var engine
    @Binding var showSettings: Bool

    var body: some View {
        ZStack {
            GeometryReader { geo in
                RoomCanvasView(
                    clues: engine.clues,
                    decoys: engine.decoys,
                    seed: engine.roomSeed,
                    brightness: engine.brightness,
                    guardState: engine.guardState,
                    guardFacing: engine.guardFacing,
                    lockedSlots: engine.lockedSlots,
                    contrastMask: engine.contrastMaskEnabled
                )
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .local) { location in
                    engine.tapRoom(at: location, in: geo.size)
                }
            }
            .ignoresSafeArea()

            AlertEdgeGlow(guardState: engine.guardState)

            VStack(spacing: 0) {
                HUDTopBar(showSettings: $showSettings)
                Spacer()
                HUDBottomBar()
            }

            if engine.state == .keypad {
                Color.black.opacity(0.35)
                    .ignoresSafeArea()
                    .onTapGesture { engine.closeKeypad() }
                    .transition(.opacity)
                VStack {
                    Spacer()
                    KeypadOverlayView()
                }
                .transition(.move(edge: .bottom))
            }

            if engine.isPaused {
                PauseOverlay()
                    .transition(.opacity)
            }

            if engine.state == .spotted {
                SpottedOverlay()
                    .transition(.opacity)
            }

            if engine.state == .cleared {
                ClearedOverlay()
                    .transition(.opacity)
            }

            FlashOverlay(flash: engine.flash)
        }
        .animation(.spring(duration: 0.35, bounce: 0.1), value: engine.state)
        .animation(.easeInOut(duration: 0.2), value: engine.isPaused)
    }
}

// MARK: - HUD

struct HUDTopBar: View {
    @Environment(GameEngine.self) private var engine
    @Binding var showSettings: Bool

    var body: some View {
        let b = engine.brightness
        let indicatorOpacity = max(0.5, b)
        let buttonOpacity = max(0.18, b)

        VStack(spacing: 8) {
            HStack(spacing: 10) {
                GuardSensorEye(state: engine.guardState, size: 22)
                Text(engine.guardState.label)
                    .font(.mono(11, weight: .semibold))
                    .foregroundStyle(engine.guardState.color)
                    .frame(width: 72, alignment: .leading)
                RadarBar(x: engine.guardRadarX, facing: engine.guardFacing, state: engine.guardState)
                    .frame(height: 22)
            }
            .opacity(indicatorOpacity)

            ExposureThermometer(exposure: engine.exposure)
                .opacity(max(0.6, b))

            HStack(spacing: 12) {
                Text("R\(Fmt.room(engine.level))")
                Text("T \(Fmt.time(engine.elapsed))")
                    .monospacedDigit()
                HStack(spacing: 4) {
                    BrightnessFilamentIcon(level: b, size: 18, color: Palette.text)
                    Text(Fmt.percent(b))
                        .monospacedDigit()
                        .frame(width: 38, alignment: .leading)
                }
                Spacer(minLength: 0)
                HUDIconButton(symbol: engine.audioEnabled ? HUDIcon.audioOn : HUDIcon.audioOff, label: "Audio") {
                    engine.audioEnabled.toggle()
                }
                HUDIconButton(symbol: engine.hapticsEnabled ? HUDIcon.hapticsOn : HUDIcon.hapticsOff, label: "Haptics") {
                    engine.hapticsEnabled.toggle()
                }
                HUDIconButton(symbol: HUDIcon.settings, label: "Settings") {
                    engine.pause()
                    showSettings = true
                }
            }
            .font(.mono(11))
            .foregroundStyle(Palette.text)
            .opacity(buttonOpacity)
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
    }
}

struct HUDBottomBar: View {
    @Environment(GameEngine.self) private var engine

    var body: some View {
        let floorOpacity = max(0.18, engine.brightness)
        HStack(alignment: .center, spacing: 4) {
            HUDIconButton(symbol: HUDIcon.restart, label: "Restart room") {
                engine.restartLevel()
            }
            HUDIconButton(symbol: HUDIcon.pause, label: "Pause") {
                engine.pause()
            }
            Spacer(minLength: 6)
            CodeTray(clues: engine.clues, locked: engine.lockedSlots)
            Spacer(minLength: 6)
            Button {
                engine.openKeypad()
            } label: {
                KeypadGridIcon(dotSize: 2, spacing: 5, color: Palette.text)
                    .frame(width: 54, height: 54)
                    .overlay(Rectangle().strokeBorder(Palette.text.opacity(0.35), lineWidth: 1))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open keypad")
        }
        .opacity(floorOpacity)
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }
}

/// Digits the player has locked in by tapping visible clues.
struct CodeTray: View {
    let clues: [ClueItem]
    let locked: Set<Int>

    var body: some View {
        HStack(spacing: 10) {
            ForEach(GlyphKind.allCases) { kind in
                let clue = clues.first { $0.glyph == kind }
                let isLocked = locked.contains(kind.rawValue)
                HStack(spacing: 3) {
                    ClueGlyphView(kind: kind, size: 10,
                                  color: isLocked ? Palette.amber : Palette.dim, lineWidth: 1.2)
                    Text(isLocked ? "\(clue?.digit ?? 0)" : "_")
                        .font(.mono(14, weight: .medium))
                        .foregroundStyle(isLocked ? Palette.text : Palette.dim)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Locked clues \(locked.count) of 4")
    }
}

struct RadarBar: View {
    let x: Double
    let facing: Double
    let state: GuardState

    var body: some View {
        Canvas { ctx, size in
            let midY = size.height / 2
            let cx = size.width / 2

            var base = Path()
            base.move(to: CGPoint(x: 0, y: midY))
            base.addLine(to: CGPoint(x: size.width, y: midY))
            ctx.stroke(base, with: .color(.white.opacity(0.18)), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))

            var ticks = Path()
            for i in 0...10 {
                let px = size.width * CGFloat(i) / 10
                let h: CGFloat = i % 5 == 0 ? 5 : 2.5
                ticks.move(to: CGPoint(x: px, y: midY - h))
                ticks.addLine(to: CGPoint(x: px, y: midY + h))
            }
            ctx.stroke(ticks, with: .color(.white.opacity(0.2)), lineWidth: 1)

            // The room.
            ctx.stroke(Path(CGRect(x: cx - 4, y: midY - 4, width: 8, height: 8)),
                       with: .color(.white.opacity(0.75)), lineWidth: 1)

            // The guard and its view cone.
            let gx = cx + CGFloat(x) * (size.width / 2 - 8)
            let color = state.color
            let distance = abs(cx - gx)
            if distance > 6 {
                let dir: CGFloat = gx > cx ? -1 : 1
                let length = 10 + CGFloat(facing) * (distance + 6)
                let spread = 4 + 6 * CGFloat(facing)
                var cone = Path()
                cone.move(to: CGPoint(x: gx, y: midY))
                cone.addLine(to: CGPoint(x: gx + dir * length, y: midY - spread))
                cone.addLine(to: CGPoint(x: gx + dir * length, y: midY + spread))
                cone.closeSubpath()
                ctx.fill(cone, with: .color(color.opacity(0.2 + 0.35 * facing)))
            } else {
                let r = 6 + 4 * CGFloat(facing)
                ctx.fill(Path(ellipseIn: CGRect(x: gx - r, y: midY - r, width: r * 2, height: r * 2)),
                         with: .color(color.opacity(0.3)))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: gx - 3, y: midY - 3, width: 6, height: 6)), with: .color(color))
        }
        .accessibilityHidden(true)
    }
}

struct ExposureThermometer: View {
    let exposure: Double

    private var color: Color {
        switch exposure {
        case ..<50: return Palette.safe
        case ..<75: return Palette.amber
        default: return Palette.alert
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Text("EXP")
                .font(.mono(10, weight: .semibold))
                .foregroundStyle(Palette.dim)
            Canvas { ctx, size in
                let segments = 25
                let gap: CGFloat = 2
                let segW = (size.width - gap * CGFloat(segments - 1)) / CGFloat(segments)
                let lit = Int((exposure / 100 * Double(segments)).rounded(.up))
                for i in 0..<segments {
                    let position = Double(i) / Double(segments) * 100
                    let segColor: Color = position < 50 ? Palette.safe : (position < 75 ? Palette.amber : Palette.alert)
                    let rect = CGRect(x: CGFloat(i) * (segW + gap), y: 0, width: segW, height: size.height - 3)
                    ctx.fill(Path(rect), with: .color(segColor.opacity(i < lit ? 0.95 : 0.12)))
                }
                var marks = Path()
                for mark in [50.0, 75.0, 90.0] {
                    let mx = size.width * CGFloat(mark / 100)
                    marks.move(to: CGPoint(x: mx, y: size.height - 2))
                    marks.addLine(to: CGPoint(x: mx, y: size.height))
                }
                ctx.stroke(marks, with: .color(.white.opacity(0.6)), lineWidth: 1)
            }
            .frame(height: 11)
            Text(String(format: "%05.1f", exposure))
                .font(.mono(12, weight: .semibold))
                .foregroundStyle(color)
                .monospacedDigit()
                .frame(width: 48, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Exposure \(Int(exposure)) percent")
    }
}

struct AlertEdgeGlow: View {
    let guardState: GuardState

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Rectangle()
                .strokeBorder(guardState.color, lineWidth: 26)
                .blur(radius: 28)
                .opacity(intensity(at: t))
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.4), value: guardState)
    }

    private func intensity(at t: Double) -> Double {
        switch guardState {
        case .away:
            return 0
        case .turning:
            return 0.18 + 0.15 * (0.5 + 0.5 * sin(t * 4))
        case .watching:
            return 0.45 + 0.25 * (0.5 + 0.5 * sin(t * 6))
        }
    }
}

struct FlashOverlay: View {
    let flash: Double

    var body: some View {
        ZStack {
            Palette.alert.opacity(flash * 0.6)
            Color.white.opacity(max(0, flash - 0.6) * 2.5)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

// MARK: - Overlays

struct PauseOverlay: View {
    @Environment(GameEngine.self) private var engine

    var body: some View {
        ZStack {
            Color.black.opacity(0.88).ignoresSafeArea()
            VStack(spacing: 14) {
                Text("PAUSED")
                    .font(.mono(34, weight: .light))
                    .tracking(10)
                    .foregroundStyle(Palette.text)
                Text("THE GUARD IS FROZEN. FOR NOW.")
                    .font(.mono(10))
                    .foregroundStyle(Palette.dim)
                    .padding(.bottom, 10)
                Button {
                    engine.resume()
                } label: {
                    Label("RESUME", systemImage: HUDIcon.resume)
                }
                .buttonStyle(TerminalButtonStyle(color: Palette.text, filled: true))
                Button {
                    engine.restartLevel()
                } label: {
                    Label("RESTART ROOM", systemImage: HUDIcon.restart)
                }
                .buttonStyle(TerminalButtonStyle(color: Palette.text))
                Button("MENU") {
                    engine.backToTitle()
                }
                .buttonStyle(TerminalButtonStyle(color: Palette.dim))
            }
            .padding(28)
            .frame(maxWidth: 420)
        }
    }
}

struct SpottedOverlay: View {
    @Environment(GameEngine.self) private var engine

    var body: some View {
        ZStack {
            Color.black.opacity(0.85).ignoresSafeArea()
            VStack(spacing: 14) {
                Text("// LIGHT SPILL DETECTED")
                    .font(.mono(11))
                    .tracking(2)
                    .foregroundStyle(Palette.alert.opacity(0.8))
                Text("SPOTTED")
                    .font(.mono(44, weight: .bold))
                    .tracking(10)
                    .foregroundStyle(Palette.alert)
                    .padding(.bottom, 6)
                VStack(spacing: 0) {
                    StatRow(label: "ROOM", value: Fmt.room(engine.level))
                    StatRow(label: "SURVIVED", value: Fmt.time(engine.elapsed))
                    StatRow(label: "PEAK EXPOSURE", value: "100%", valueColor: Palette.alert)
                    StatRow(label: "CLUES LOCKED", value: "\(engine.lockedSlots.count)/4")
                }
                .padding(.bottom, 10)
                Button {
                    engine.retry()
                } label: {
                    Label("RETRY", systemImage: HUDIcon.restart)
                }
                .buttonStyle(TerminalButtonStyle(color: Palette.alert, filled: true))
                Button("MENU") {
                    engine.backToTitle()
                }
                .buttonStyle(TerminalButtonStyle(color: Palette.dim))
            }
            .padding(28)
            .frame(maxWidth: 420)
        }
    }
}

struct ClearedOverlay: View {
    @Environment(GameEngine.self) private var engine

    var body: some View {
        ZStack {
            Color.black.opacity(0.9).ignoresSafeArea()
            if let result = engine.lastResult {
                VStack(spacing: 14) {
                    Text("// ACCESS GRANTED")
                        .font(.mono(11))
                        .tracking(2)
                        .foregroundStyle(Palette.safe)
                    Text("ROOM \(Fmt.room(result.level)) CLEARED")
                        .font(.mono(26, weight: .semibold))
                        .tracking(4)
                        .foregroundStyle(Palette.text)
                        .padding(.bottom, 6)
                    VStack(spacing: 0) {
                        StatRow(label: "CODE", value: result.code.map { String($0) }.joined(separator: " "))
                        StatRow(label: "TIME", value: Fmt.time(result.time),
                                valueColor: result.isNewBest ? Palette.amber : Palette.text)
                        StatRow(label: "PEAK EXPOSURE", value: String(format: "%.0f%%", result.peakExposure),
                                valueColor: result.peakExposure >= 75 ? Palette.alert : Palette.text)
                        StatRow(label: "BEST", value: result.isNewBest
                                ? "NEW BEST"
                                : Fmt.time(result.previousBest ?? result.time),
                                valueColor: result.isNewBest ? Palette.amber : Palette.text)
                    }
                    .padding(.bottom, 10)
                    Button("NEXT ROOM →") {
                        engine.nextLevel()
                    }
                    .buttonStyle(TerminalButtonStyle(color: Palette.text, filled: true))
                    Button("MENU") {
                        engine.backToTitle()
                    }
                    .buttonStyle(TerminalButtonStyle(color: Palette.dim))
                }
                .padding(28)
                .frame(maxWidth: 420)
            }
        }
    }
}

// MARK: - Settings

struct SettingsSheet: View {
    @Environment(GameEngine.self) private var engine
    @Environment(\.dismiss) private var dismiss
    @State private var showIconGenerator = false
    @State private var confirmReset = false

    var body: some View {
        @Bindable var bindableEngine = engine
        @Bindable var monitor = engine.monitor

        NavigationStack {
            List {
                Section("FEEDBACK") {
                    Toggle(isOn: $bindableEngine.audioEnabled) {
                        Label("AUDIO", systemImage: engine.audioEnabled ? HUDIcon.audioOn : HUDIcon.audioOff)
                    }
                    Toggle(isOn: $bindableEngine.hapticsEnabled) {
                        Label("HAPTICS", systemImage: engine.hapticsEnabled ? HUDIcon.hapticsOn : HUDIcon.hapticsOff)
                    }
                }

                Section {
                    Toggle(isOn: $bindableEngine.contrastMaskEnabled) {
                        Label("LUMINANCE MASK", systemImage: "circle.lefthalf.filled")
                    }
                    HStack {
                        Text("CURRENT")
                        Spacer()
                        Text("\(Fmt.percent(engine.brightness)) · \(ClueVisibility.zoneName(engine.brightness))")
                            .foregroundStyle(ClueVisibility.zoneColor(engine.brightness))
                    }
                } header: {
                    Text("DISPLAY")
                } footer: {
                    Text("Darkens the room in proportion to (1 − brightness) so on-screen contrast follows the brightness value even in a bright room.")
                }

                #if targetEnvironment(simulator)
                Section {
                    Toggle(isOn: $monitor.simulatorOverrideEnabled) {
                        Label("SIM BRIGHTNESS STRIP", systemImage: "sun.max")
                    }
                    Slider(value: $monitor.simulatedBrightness, in: 0...1)
                } header: {
                    Text("SIMULATOR")
                } footer: {
                    Text("The Simulator cannot change real brightness. Drag the strip on the right edge instead.")
                }
                #endif

                Section("RECORDS") {
                    HStack {
                        Text("HIGHEST ROOM")
                        Spacer()
                        Text(Fmt.room(engine.highestLevel))
                    }
                    ForEach(engine.bestTimes.keys.sorted(), id: \.self) { level in
                        HStack {
                            Text("BEST · ROOM \(Fmt.room(level))")
                            Spacer()
                            Text(Fmt.time(engine.bestTimes[level] ?? 0))
                                .monospacedDigit()
                        }
                    }
                    Button("RESET RECORDS", role: .destructive) {
                        confirmReset = true
                    }
                }

                #if DEBUG
                Section("DEVELOPER") {
                    Button {
                        showIconGenerator = true
                    } label: {
                        Label("APP ICON GENERATOR", systemImage: "app.badge")
                    }
                }
                #endif
            }
            .scrollContentBackground(.hidden)
            .background(Color.black)
            .navigationTitle("CALIBRATION")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("DONE") { dismiss() }
                }
            }
            .confirmationDialog("Erase all best times and progress?", isPresented: $confirmReset,
                                titleVisibility: .visible) {
                Button("RESET", role: .destructive) { engine.resetRecords() }
                Button("CANCEL", role: .cancel) {}
            }
        }
        .fontDesign(.monospaced)
        .font(.system(size: 14, design: .monospaced))
        .tint(Palette.amber)
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
        .fullScreenCover(isPresented: $showIconGenerator) {
            AppIconGeneratorView()
        }
    }
}

// MARK: - Simulator brightness strip

/// Discreet vertical drag strip that stands in for the hardware brightness slider.
struct SimBrightnessStrip: View {
    @Environment(GameEngine.self) private var engine

    var body: some View {
        let value = engine.monitor.simulatedBrightness
        GeometryReader { geo in
            let h = geo.size.height
            ZStack(alignment: .bottom) {
                Rectangle().fill(Color.white.opacity(0.04))
                Rectangle()
                    .fill(Palette.amber.opacity(0.35))
                    .frame(height: h * CGFloat(value))
                ForEach([ClueVisibility.darkLimit, ClueVisibility.legibleStart, ClueVisibility.fullReveal],
                        id: \.self) { mark in
                    Rectangle()
                        .fill(Color.white.opacity(0.4))
                        .frame(height: 1)
                        .offset(y: -h * CGFloat(mark))
                }
                Text("SIM BRIGHTNESS \(Fmt.percent(value))")
                    .font(.mono(9, weight: .semibold))
                    .foregroundStyle(Palette.amber)
                    .fixedSize()
                    .rotationEffect(.degrees(-90))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .overlay(Rectangle().strokeBorder(Palette.amber.opacity(0.5), lineWidth: 1))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let v = 1 - Double(gesture.location.y / max(1, h))
                        engine.monitor.simulatedBrightness = min(1, max(0, v))
                    }
            )
        }
        .frame(width: 30)
        .padding(.top, 190)
        .padding(.bottom, 130)
        .padding(.trailing, 2)
        .accessibilityLabel("Simulated brightness")
        .accessibilityValue(Fmt.percent(value))
    }
}

#Preview {
    ContentView()
        .environment(GameEngine())
        .preferredColorScheme(.dark)
}
