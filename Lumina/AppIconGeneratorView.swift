//
//  AppIconGeneratorView.swift
//  LUMINA
//
//  Procedural "shuttered aperture / slit eye" app icon + ImageRenderer export of
//  1024×1024 Standard, Dark and Tinted PNGs (iOS 18+ appearance variants).
//

import SwiftUI
import UIKit

enum AppIconVariant: String, CaseIterable, Identifiable {
    case standard
    case dark
    case tinted

    var id: String { rawValue }
    var title: String { rawValue.uppercased() }

    /// Standard + Tinted are opaque; Dark ships with a transparent background
    /// so iOS can composite its own dark backdrop.
    var isOpaque: Bool { self != .dark }

    var fileName: String { "LuminaIcon-\(rawValue)-1024.png" }
}

// MARK: - Artwork

struct AppIconArtwork: View {
    let variant: AppIconVariant
    var size: CGFloat = 1024

    var body: some View {
        Canvas { context, canvasSize in
            AppIconPainter.paint(context, size: canvasSize, variant: variant)
        }
        .frame(width: size, height: size)
    }
}

enum AppIconPainter {
    static func paint(_ context: GraphicsContext, size: CGSize, variant: AppIconVariant) {
        let s = size.width / 1024.0
        let full = CGRect(origin: .zero, size: size)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let tinted = variant == .tinted

        let slitColor = tinted ? Color.white : Color(hex: 0xFFF1D6)
        let beamColor = tinted ? Color.white : Color(hex: 0xFF9F0A)
        let pipColor = tinted ? Color.white : Color(hex: 0xFF3B30)
        let gridColor = Color.white.opacity(variant == .dark ? 0.16 : 0.11)

        // Background: matte #050505 with a #141414 radial lift.
        if variant != .dark {
            context.fill(Path(full), with: .color(Color(hex: 0x050505)))
            context.fill(
                Path(full),
                with: .radialGradient(
                    Gradient(colors: [Color(hex: tinted ? 0x101010 : 0x141414), Color(hex: 0x050505)]),
                    center: center,
                    startRadius: 0,
                    endRadius: 640 * s
                )
            )
        }

        let slitY = 470 * s
        let slitHalf = 236 * s
        let vanishing = CGPoint(x: center.x, y: slitY)

        // Dashed hairline floor grid, converging on the slit.
        let floorTop = 610 * s
        let floorBottom = 900 * s
        var grid = Path()
        for i in 0..<5 {
            let t = CGFloat(i) / 4
            let y = floorTop + (floorBottom - floorTop) * t * t
            let halfWidth = (200 + 220 * t) * s
            grid.move(to: CGPoint(x: center.x - halfWidth, y: y))
            grid.addLine(to: CGPoint(x: center.x + halfWidth, y: y))
        }
        for i in -4...4 {
            let bottomX = center.x + CGFloat(i) * 105 * s
            let t = (floorTop - vanishing.y) / (floorBottom - vanishing.y)
            let topX = vanishing.x + (bottomX - vanishing.x) * t
            grid.move(to: CGPoint(x: topX, y: floorTop))
            grid.addLine(to: CGPoint(x: bottomX, y: floorBottom))
        }
        context.stroke(grid, with: .color(gridColor),
                       style: StrokeStyle(lineWidth: 2 * s, lineCap: .round, dash: [8 * s, 14 * s]))

        // Triangular light beam falling from the slit.
        var beam = Path()
        beam.move(to: CGPoint(x: center.x - slitHalf, y: slitY))
        beam.addLine(to: CGPoint(x: center.x + slitHalf, y: slitY))
        beam.addLine(to: CGPoint(x: center.x + 400 * s, y: 920 * s))
        beam.addLine(to: CGPoint(x: center.x - 400 * s, y: 920 * s))
        beam.closeSubpath()
        context.fill(
            beam,
            with: .linearGradient(
                Gradient(colors: [beamColor.opacity(tinted ? 0.34 : 0.42), beamColor.opacity(0)]),
                startPoint: CGPoint(x: center.x, y: slitY),
                endPoint: CGPoint(x: center.x, y: 920 * s)
            )
        )

        // Upper eyelid / door-frame hairline.
        var lid = Path()
        lid.move(to: CGPoint(x: center.x - 330 * s, y: slitY))
        lid.addQuadCurve(to: CGPoint(x: center.x + 330 * s, y: slitY),
                         control: CGPoint(x: center.x, y: slitY - 200 * s))
        context.stroke(lid, with: .color(Color.white.opacity(0.14)),
                       style: StrokeStyle(lineWidth: 3 * s, lineCap: .round))

        // Slit glow + crisp slit.
        let slitRect = CGRect(x: center.x - slitHalf, y: slitY - 11 * s, width: slitHalf * 2, height: 22 * s)
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: 26 * s))
            layer.fill(Path(roundedRect: slitRect.insetBy(dx: -10 * s, dy: -14 * s), cornerRadius: 30 * s),
                       with: .color(beamColor.opacity(0.85)))
        }
        context.fill(Path(roundedRect: slitRect, cornerRadius: 11 * s), with: .color(slitColor))

        // ~2–3 % monochrome film grain (batched into four paths for speed).
        if variant != .dark {
            var rng = SeededGenerator(seed: 0x1A11_0C0D)
            var lightA = Path(), lightB = Path(), darkA = Path(), darkB = Path()
            let count = Int(max(1500, 26_000 * Double(s * s)))
            let dot = max(0.6, 1.6 * s)
            for _ in 0..<count {
                let r = CGRect(x: rng.unit() * size.width, y: rng.unit() * size.height, width: dot, height: dot)
                switch rng.next() % 4 {
                case 0: lightA.addRect(r)
                case 1: lightB.addRect(r)
                case 2: darkA.addRect(r)
                default: darkB.addRect(r)
                }
            }
            context.fill(lightA, with: .color(Color.white.opacity(0.03)))
            context.fill(lightB, with: .color(Color.white.opacity(0.05)))
            context.fill(darkA, with: .color(Color.black.opacity(0.25)))
            context.fill(darkB, with: .color(Color.black.opacity(0.4)))
        }

        // Sensor / recording pip, top-right inside the safe grid.
        let pip = CGPoint(x: 812 * s, y: 212 * s)
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: 10 * s))
            layer.fill(Path(ellipseIn: CGRect(x: pip.x - 16 * s, y: pip.y - 16 * s, width: 32 * s, height: 32 * s)),
                       with: .color(pipColor.opacity(0.8)))
        }
        context.fill(Path(ellipseIn: CGRect(x: pip.x - 7 * s, y: pip.y - 7 * s, width: 14 * s, height: 14 * s)),
                     with: .color(pipColor))
    }
}

// MARK: - Export

enum AppIconExportError: LocalizedError {
    case renderFailed(AppIconVariant)

    var errorDescription: String? {
        switch self {
        case .renderFailed(let variant): return "Could not render the \(variant.title) icon."
        }
    }
}

@MainActor
enum AppIconExporter {
    static var outputDirectory: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent("AppIcon", isDirectory: true)
    }

    /// Renders one variant at exactly 1024×1024 px and writes it as PNG.
    static func export(_ variant: AppIconVariant) throws -> URL {
        let renderer = ImageRenderer(content: AppIconArtwork(variant: variant, size: 1024))
        renderer.scale = 1
        renderer.isOpaque = variant.isOpaque
        guard let image = renderer.uiImage, let data = image.pngData() else {
            throw AppIconExportError.renderFailed(variant)
        }
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        let url = outputDirectory.appendingPathComponent(variant.fileName)
        try data.write(to: url, options: .atomic)
        return url
    }

    static func exportAll() throws -> [URL] {
        try AppIconVariant.allCases.map { try export($0) }
    }
}

// MARK: - Generator UI

struct AppIconGeneratorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var exported: [URL] = []
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("Procedural 1024×1024 icon. Export, then drag the PNGs into Assets.xcassets › AppIcon (Any / Dark / Tinted).")
                        .font(.mono(11))
                        .foregroundStyle(Palette.dim)

                    HStack(spacing: 14) {
                        ForEach(AppIconVariant.allCases) { variant in
                            VStack(spacing: 8) {
                                ZStack {
                                    if variant == .dark {
                                        // Checkerboard-free hint that this one is transparent.
                                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                                            .fill(Color(hex: 0x1C1C1E))
                                    }
                                    AppIconArtwork(variant: variant, size: 100)
                                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                                }
                                .frame(width: 100, height: 100)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                                        .strokeBorder(Palette.hairline, lineWidth: 1)
                                )
                                Text(variant.title)
                                    .font(.mono(10, weight: .semibold))
                                    .foregroundStyle(Palette.text)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)

                    AppIconArtwork(variant: .standard, size: 300)
                        .clipShape(RoundedRectangle(cornerRadius: 66, style: .continuous))
                        .frame(maxWidth: .infinity)

                    Button {
                        do {
                            exported = try AppIconExporter.exportAll()
                            errorMessage = nil
                            for url in exported {
                                print("LUMINA icon exported:", url.path)
                            }
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    } label: {
                        Label("EXPORT 3 × PNG", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(TerminalButtonStyle(color: Palette.amber, filled: true))

                    if !exported.isEmpty {
                        ShareLink(items: exported) {
                            Label("SHARE / SAVE TO FILES", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(TerminalButtonStyle(color: Palette.text))

                        VStack(alignment: .leading, spacing: 4) {
                            Text("WRITTEN TO")
                                .font(.mono(10, weight: .semibold))
                                .foregroundStyle(Palette.dim)
                            ForEach(exported, id: \.self) { url in
                                Text(url.path)
                                    .font(.mono(9))
                                    .foregroundStyle(Palette.text)
                                    .textSelection(.enabled)
                            }
                        }
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.mono(11))
                            .foregroundStyle(Palette.alert)
                    }
                }
                .padding(20)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("APP ICON")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("DONE") { dismiss() }
                        .font(.mono(13, weight: .semibold))
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

#Preview("Icon Generator") {
    AppIconGeneratorView()
}

#Preview("Standard 1024") {
    AppIconArtwork(variant: .standard, size: 512)
}
