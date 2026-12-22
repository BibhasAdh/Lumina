//
//  KeypadOverlayView.swift
//  LUMINA
//
//  Brutalist monochrome 4-digit access panel. The game keeps running underneath:
//  the guard still patrols and exposure is still live while you type.
//

import SwiftUI

private enum KeypadKey: Identifiable, Hashable {
    case digit(Int)
    case delete
    case close

    var id: String {
        switch self {
        case .digit(let d): return "d\(d)"
        case .delete: return "del"
        case .close: return "close"
        }
    }

    static let layout: [KeypadKey] = [
        .digit(1), .digit(2), .digit(3),
        .digit(4), .digit(5), .digit(6),
        .digit(7), .digit(8), .digit(9),
        .close, .digit(0), .delete
    ]
}

struct KeypadOverlayView: View {
    @Environment(GameEngine.self) private var engine
    @State private var shake: CGFloat = 0

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

    var body: some View {
        VStack(spacing: 16) {
            Capsule()
                .fill(Color.white.opacity(0.25))
                .frame(width: 36, height: 4)

            HStack {
                Text("ACCESS PANEL")
                Spacer()
                Text("ROOM \(Fmt.room(engine.level))")
            }
            .font(.mono(10, weight: .semibold))
            .tracking(2)
            .foregroundStyle(Palette.dim)

            codeSlots
                .modifier(ShakeEffect(travel: shake))

            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(KeypadKey.layout) { key in
                    keyButton(key)
                }
            }

            HStack(spacing: 6) {
                Circle()
                    .fill(exposureColor)
                    .frame(width: 5, height: 5)
                Text("EXPOSURE LIVE · \(String(format: "%05.1f", engine.exposure))")
                Spacer()
                Text(engine.guardState.label)
                    .foregroundStyle(engine.guardState.color)
            }
            .font(.mono(10))
            .foregroundStyle(Palette.dim)
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 18)
        .frame(maxWidth: 460)
        .background(
            Palette.panel
                .overlay(alignment: .top) {
                    Rectangle().fill(Palette.hairline).frame(height: 1)
                }
                .ignoresSafeArea(edges: .bottom)
        )
        .onChange(of: engine.keypadErrorCount) { _, _ in
            withAnimation(.linear(duration: 0.4)) {
                shake += 1
            }
        }
    }

    private var exposureColor: Color {
        switch engine.exposure {
        case ..<50: return Palette.safe
        case ..<75: return Palette.amber
        default: return Palette.alert
        }
    }

    private var codeSlots: some View {
        HStack(spacing: 12) {
            ForEach(0..<4, id: \.self) { index in
                let kind = GlyphKind.allCases[index]
                let filled = index < engine.enteredDigits.count
                let isCursor = index == engine.enteredDigits.count
                VStack(spacing: 6) {
                    ClueGlyphView(kind: kind, size: 11, color: Palette.dim, lineWidth: 1.2)
                    Text(filled ? "\(engine.enteredDigits[index])" : "_")
                        .font(.mono(30, weight: .light))
                        .foregroundStyle(filled ? Palette.text : Palette.dim.opacity(0.6))
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .overlay(
                            Rectangle()
                                .strokeBorder(isCursor ? Palette.amber.opacity(0.8) : Palette.hairline, lineWidth: 1)
                        )
                }
            }
        }
    }

    @ViewBuilder
    private func keyButton(_ key: KeypadKey) -> some View {
        switch key {
        case .digit(let digit):
            Button {
                engine.pressDigit(digit)
            } label: {
                Text("\(digit)")
                    .font(.mono(24, weight: .light))
            }
            .buttonStyle(KeyButtonStyle())
            .accessibilityLabel("Digit \(digit)")

        case .delete:
            Button {
                engine.deleteDigit()
            } label: {
                HUDSymbol(name: HUDIcon.delete, size: 18)
            }
            .buttonStyle(KeyButtonStyle(tint: Palette.dim))
            .accessibilityLabel("Delete")

        case .close:
            Button {
                engine.closeKeypad()
            } label: {
                HUDSymbol(name: HUDIcon.close, size: 16)
            }
            .buttonStyle(KeyButtonStyle(tint: Palette.dim))
            .accessibilityLabel("Close keypad")
        }
    }
}

struct KeyButtonStyle: ButtonStyle {
    var tint: Color = Palette.text

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(configuration.isPressed ? Color.black : tint)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Rectangle().fill(configuration.isPressed ? tint : Color.black))
            .overlay(Rectangle().strokeBorder(Palette.hairline, lineWidth: 1))
            .contentShape(Rectangle())
    }
}

/// Horizontal "access denied" shake.
struct ShakeEffect: GeometryEffect {
    var travel: CGFloat

    var animatableData: CGFloat {
        get { travel }
        set { travel = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 10 * sin(travel * .pi * 4), y: 0))
    }
}
