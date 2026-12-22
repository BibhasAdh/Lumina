# LUMINA — a screen-brightness stealth game (iOS 17+, SwiftUI, zero dependencies)

Your iPhone's **physical screen brightness** is the controller. Turn it up and hidden chalk
clues show on the walls of a pitch-black room. But light spills out, and a patrolling guard
notices. Turn it down to cool off. Read the four-digit code (● → △ → ◇ → □), tap the 3×3
dot grid in the bottom-right corner and enter the code before the Exposure meter reaches 100.

```
Lumina/
├── LuminaApp.swift            entry point, dark mode, idle-timer management
├── GameModels.swift           GameState, GuardState, ClueItem, LevelConfig, visibility curve, palette
├── IconShapes.swift           clue glyphs, animated Guard Sensor Eye, Brightness Filament, keypad grid, HUD symbols
├── AppIconGeneratorView.swift procedural 1024² icon (Standard / Dark / Tinted) + ImageRenderer PNG export
├── BrightnessMonitor.swift    30 Hz poll + brightnessDidChangeNotification, Simulator override
├── HapticAudioManager.swift   CHHapticEngine heartbeat/clicks/buzz + synthesized AVAudioEngine cues
├── GameEngine.swift           @Observable CADisplayLink loop, guard AI, exposure math, rooms, win/loss, persistence
├── RoomCanvasView.swift       procedural room Canvas, chalk clues, dust, vignette, luminance mask
├── KeypadOverlayView.swift    brutalist 4-digit access panel
└── ContentView.swift          title/calibration, HUD, overlays, settings, SIM BRIGHTNESS strip
```

## 1. Create the Xcode project

1. Xcode 15 or newer → **File › New › Project › iOS › App**.
   - Product Name: `Lumina` · Interface: **SwiftUI** · Language: **Swift** · Storage: None · no tests needed.
2. In the target's **General** tab, set **Minimum Deployments → iOS 17.0**.
   Under *Deployment Info*, tick **Portrait** only. The HUD layout is designed for portrait.
3. Delete the template's `ContentView.swift` and `<Name>App.swift`.
4. Drag all ten `.swift` files from `Lumina/` into the project navigator. Tick **Copy items if needed** and your app target.
5. Build and run (⌘R). You don't need to change Info.plist or request any permissions. Core Haptics, AVAudioEngine and screen brightness all work without them.

> Swift 6 language mode and Xcode 26's "Default Actor Isolation = MainActor" are both fine.
> Every type that touches UI is `@MainActor`. System callbacks (haptic engine reset, notifications, timers)
> move back to the main actor explicitly.

## 2. Export the app icon

1. Run a **Debug** build in the Simulator or on a device.
2. On the title screen, tap **slider.vertical.3 (settings)** › **DEVELOPER › APP ICON GENERATOR** › **EXPORT 3 × PNG**.
3. Get the files:
   - **On a device:** tap **SHARE / SAVE TO FILES**, then AirDrop or save them to your Mac.
   - **In the Simulator:** the paths are shown on screen and printed to the Xcode console. Open them with
     `open "$(xcrun simctl get_app_container booted <your.bundle.id> data)/Documents/AppIcon"`.
   - **Or from Xcode Previews:** open `AppIconGeneratorView.swift`, then use the *Standard 1024* preview and **Export Preview**.
4. In **Assets.xcassets › AppIcon**, use the Attributes inspector to set *iOS → Single Size* and *Appearances → Any, Dark, Tinted*. Then drop in:
   - `LuminaIcon-standard-1024.png` → **Any**. It's opaque, as the App Store requires.
   - `LuminaIcon-dark-1024.png` → **Dark**. Its background is transparent so iOS can draw its own dark backdrop.
   - `LuminaIcon-tinted-1024.png` → **Tinted**. It's grayscale on black, and iOS applies the tint from its luminance.

## 3. Test it

### Simulator
The Simulator can't change screen brightness, so an amber **SIM BRIGHTNESS** strip appears on the right edge
(compiled in only under `#if targetEnvironment(simulator)`). Drag it up and down. The lines mark the
25 / 55 / 85 % visibility bands. You can hide it, or use a slider instead, from Settings › SIMULATOR.
The Simulator has no haptics, so those calls do nothing. Audio plays through your Mac.

### Real iPhone
1. Select your device, set a signing team (*Signing & Capabilities*) and run.
2. On the title screen, swipe down **Control Center** and drag the brightness slider. The `BRIGHTNESS: xx%`
   readout and the filament icon follow it live.
3. Pulling down Control Center makes the app *inactive*, not paused. The guard keeps patrolling while you adjust,
   which is the core tension. The game pauses only when it goes fully to the background.
4. Turn off **Auto-Brightness** (Settings › Accessibility › Display & Text Size) so iOS doesn't fight you.
   True Tone and Night Shift don't matter.
5. The silent switch mutes the game's audio, because the session category is `.ambient` and mixes with other audio.

## 4. CI: build an IPA with GitHub Actions

`.github/workflows/build-ipa.yml` runs on a `macos-15` runner. It uses the latest stable Xcode, generates
`Lumina.xcodeproj` from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen), archives the app
and uploads the `.ipa` as a build artifact.

It runs on pushes to `main`, on pull requests, on `v*` tags (which also attach the IPA to a GitHub Release)
and manually via **Actions › Build IPA › Run workflow**.

**Unsigned (default, no setup).** The workflow produces `Lumina-unsigned.ipa`. Install it with a tool that re-signs it
using your own Apple ID, such as Sideloadly or AltStore. It won't install directly onto a stock iPhone.

**Signed.** Add these under *Settings › Secrets and variables › Actions*:

| Secret | Value |
|---|---|
| `BUILD_CERTIFICATE_BASE64` | `base64 -i dist.p12 \| pbcopy`: your Apple Distribution (or Development) certificate *with private key*, exported from Keychain Access |
| `P12_PASSWORD` | the password you set when exporting the .p12 |
| `BUILD_PROVISION_PROFILE_BASE64` | `base64 -i Lumina.mobileprovision \| pbcopy`: an Ad Hoc / Development / App Store profile for your bundle ID |

The workflow reads the optional repository **variables** `EXPORT_METHOD` (`ad-hoc` by default, or `development` / `app-store`)
and `BUNDLE_ID` (used only with wildcard profiles). Otherwise it takes the team ID, bundle ID and
profile UUID from the profile itself. Ad Hoc builds install only on devices whose UDIDs are in the profile.

**App icon.** The asset catalog has empty Any/Dark/Tinted slots. That's fine for development and Ad Hoc builds, but App Store
uploads need an icon. Export the PNGs (section 2), drag them into `Lumina/Assets.xcassets/AppIcon.appiconset` in Xcode
and commit the result.

**Building locally on a Mac with the same project:** `brew install xcodegen && xcodegen generate && open Lumina.xcodeproj`.
This replaces the manual project setup in section 1.

## Rules at a glance

| Brightness | Clues | Exposure |
|---|---|---|
| 0–25 % | invisible | ≤ 20 %: decays (fast while the guard is AWAY) |
| 25–55 % | faint glyph outlines | slow build |
| 55–85 % | legible digits | moderate → high |
| 85–100 % | full reveal + amber hint arrows | rapid spike (×1.6) |

Exposure rises by `(brightness − 0.20) × guardMultiplier × gainRate × dt`, where the guard multiplier is
AWAY ×0.25, TURNING ×1.0 and WATCHING ×3.5. When Exposure reaches 100 you are **SPOTTED**.
Tap a visible clue to lock its digit into the HUD tray. A wrong code adds an exposure penalty.
Guard timing tightens each room up to room 8.
