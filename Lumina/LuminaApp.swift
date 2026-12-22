//
//  LuminaApp.swift
//  LUMINA
//
//  App entry point: forces dark mode, injects the GameEngine and keeps the idle
//  timer disabled during active play so the screen never auto-dims or locks.
//

import SwiftUI
import UIKit

@main
struct LuminaApp: App {
    @State private var engine = GameEngine()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(engine)
                .preferredColorScheme(.dark)
                .tint(Palette.amber)
                .onAppear { updateIdleTimer() }
                .onChange(of: engine.state) { _, _ in updateIdleTimer() }
                .onChange(of: engine.isPaused) { _, _ in updateIdleTimer() }
                .onChange(of: scenePhase) { _, phase in
                    engine.handleScenePhase(phase)
                    updateIdleTimer()
                }
        }
    }

    /// Auto-lock would fight the core mechanic (brightness *is* the controller),
    /// so it is disabled only while a run is live and restored everywhere else.
    private func updateIdleTimer() {
        let live = engine.state.isActiveRun && !engine.isPaused && scenePhase != .background
        UIApplication.shared.isIdleTimerDisabled = live
    }
}
