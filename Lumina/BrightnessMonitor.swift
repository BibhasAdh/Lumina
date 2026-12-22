//
//  BrightnessMonitor.swift
//  LUMINA
//
//  Reads the physical screen brightness (0...1) via polling + change notification.
//  On the iOS Simulator (where brightness is fixed) a manual override drives the game.
//

import SwiftUI
import UIKit

@MainActor
@Observable
final class BrightnessMonitor {

    #if targetEnvironment(simulator)
    static let isSimulator = true
    #else
    static let isSimulator = false
    #endif

    /// Last value read from the hardware screen.
    private(set) var hardwareBrightness: Double = 0.5

    /// Value set by the SIM BRIGHTNESS strip (simulator only).
    var simulatedBrightness: Double = 0.5

    /// When true (simulator only), `brightness` reports `simulatedBrightness`.
    var simulatorOverrideEnabled: Bool = BrightnessMonitor.isSimulator

    /// The value the game uses.
    var brightness: Double {
        if Self.isSimulator && simulatorOverrideEnabled {
            return simulatedBrightness
        }
        return hardwareBrightness
    }

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var observer: NSObjectProtocol?

    init() {
        sample()
        start()
    }

    func start() {
        guard timer == nil else { return }

        // Fast poll on the main run loop (common mode so it keeps ticking during scrolls/gestures).
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            MainActor.assumeIsolated {
                self.sample()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        // Instant updates when the user drags the Control Center slider.
        observer = NotificationCenter.default.addObserver(
            forName: UIScreen.brightnessDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            MainActor.assumeIsolated {
                self.sample()
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
        observer = nil
    }

    func sample() {
        let value = Double(Self.currentScreen().brightness)
        let clamped = min(max(value, 0), 1)
        // Only publish real changes to avoid needless SwiftUI invalidations.
        if abs(clamped - hardwareBrightness) > 0.0005 {
            hardwareBrightness = clamped
        }
    }

    private static func currentScreen() -> UIScreen {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let active = scenes.first(where: { $0.activationState == .foregroundActive }) {
            return active.screen
        }
        if let any = scenes.first {
            return any.screen
        }
        return UIScreen.main
    }
}
