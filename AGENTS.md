# AGENTS.md — VoxFlow v3 Architecture (Wispr-Grade iOS Craft + Zero-Error Background Audio)

## Mission
Eliminate `com.apple.coreaudio.avfaudio` keyboard errors permanently by implementing the **real Wispr Flow iOS Background Audio Daemon + Darwin IPC bridge**, and redesign every screen (Keyboard + Main App) to match **Wispr Flow's calm, monochrome, Apple-native iOS aesthetic** — zero AI slop, zero neon gradients, zero emoji clutter.

## 1. Real iOS Voice Keyboard Architecture (Zero `avfaudio` Errors)
iOS strictly blocks `UIInputViewController` keyboard extensions from cold-starting `AVAudioSession` (`com.apple.coreaudio.avfaudio` error `561017449` / `'!rec'`).

### Solution: `BackgroundDictationDaemon` + `DictationIPCBridge`
- **Shared IPC Bridge (`VoxFlow/Shared/Storage/DictationIPCBridge.swift`)**:
  - Uses App Group (`group.com.voxflow.shared`) JSON state file (`ipc_state.json`) + `CFNotificationCenterGetDarwinNotifyCenter()` notifications:
    - `com.voxflow.ipc.cmd.start` (Keyboard → App: begin speech recognition)
    - `com.voxflow.ipc.cmd.stop` (Keyboard → App: stop, refine, and publish final text)
    - `com.voxflow.ipc.cmd.cancel` (Keyboard → App: cancel current recording)
    - `com.voxflow.ipc.event.stateChanged` (App → Keyboard: live waveform, partial text, or final result ready)
  - `struct DictationIPCState: Codable, Equatable`:
    - `daemonHeartbeat: Date` (updated every 1.5s while Main App background audio session is alive; daemon is considered warm if `Date().timeIntervalSince(daemonHeartbeat) < 5.0`)
    - `phase: DictationIPCPhase` (`.idle`, `.recording`, `.processing`, `.resultReady`, `.error`)
    - `sessionID: UUID`
    - `languageCode: String`
    - `style: WritingStylePreset`
    - `liveTranscript: String`
    - `finalText: String`
    - `audioLevel: Float`
    - `waveformSamples: [CGFloat]`
    - `elapsedSeconds: Double`
    - `errorMessage: String?`
    - `updatedAt: Date`
  - `@MainActor final class DictationIPCBridge: ObservableObject`:
    - `static let shared = DictationIPCBridge()`
    - `@Published public var state: DictationIPCState`
    - `public var isDaemonWarm: Bool`
    - `func readState() -> DictationIPCState`
    - `func writeState(_ state: DictationIPCState, notifyKeyboard: Bool)`
    - `func sendCommand(_ command: DictationIPCCommand, languageCode: String?, style: WritingStylePreset?)`
    - `func startObservingCommands(handler: @escaping (DictationIPCCommand, DictationIPCState) -> Void)`
    - `func startObservingStateUpdates(handler: @escaping (DictationIPCState) -> Void)`
    - `func stopObserving()`

- **Main App Background Audio Daemon (`VoxFlow/App/Services/BackgroundDictationDaemon.swift`)**:
  - `@MainActor final class BackgroundDictationDaemon: ObservableObject`
  - `static let shared = BackgroundDictationDaemon()`
  - `@Published public var isSessionWarm: Bool = false`
  - `@Published public var isRecordingForKeyboard: Bool = false`
  - Activates `AVAudioSession` with `.playAndRecord`, `mode: .spokenAudio`, `options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothHFP]` (with safe fallback) and runs a near-silent keep-alive `AVAudioEngine` / heartbeat timer (1.5s) for up to 15 minutes of inactivity so iOS keeps the audio session warm in the background (`UIBackgroundModes: audio`).
  - Listens to `DictationIPCBridge.shared.startObservingCommands`:
    - `.start`: Starts `SpeechTranscriptionService` inside the Main App (where iOS ALWAYS allows microphone access!), streams `liveTranscript`, `audioLevel`, `waveformSamples`, and `elapsedSeconds` into `DictationIPCBridge` every 120ms.
    - `.stop`: Stops `SpeechTranscriptionService`, runs `LocalTextRefiner.refine(..., languageCode:)` + `OptionalLLMRefiner.refineIfEnabled(...)`, saves `DictationItem` to `AppGroupStore.shared`, writes `.resultReady` with `finalText` to `DictationIPCBridge`, and keeps the background session warm for the next dictation!
    - `.cancel`: Cancels recording and resets `.idle`.
  - When the user opens `voxflow://session` from the keyboard: starts `warmUpSession()`, shows a calm, minimal Wispr-style "Flow is Active" bar so the user can either tap `< Back` to their app (and dictate straight inside WhatsApp/Messages with zero errors!) OR dictate right inside the sheet.

## 2. Wispr Flow iOS Design System (Anti-AI-Slop Rules)
- **Strict Visual Restraint**:
  - **NO neon orange/purple gradients.**
  - **NO emojis (`🇺🇸`, `🇮🇳`, `⚡`) inside UI chrome, pills, or buttons.** Use crisp SF Symbols (`weight: .medium`) and clean typography (`EN`, `Hinglish`, `Gujlish`).
  - **NO boxes-inside-boxes or noisy badges** (`Hybrid Auto`, `Whisper`, warning triangles, stacked banners).
  - **Monochrome Editorial Palette**:
    - Light Mode: Canvas `#F5F5F7`, Card `#FFFFFF`, Elevated `#ECECEF`, Primary Ink `#111113`, Secondary Ink `#6E6E73`, Hairline `rgba(0,0,0,0.08)`, Primary Action Fill `#111113` with `#FFFFFF` label.
    - Dark Mode: Canvas `#111113`, Keyboard Surface `#1C1C1E`, Card `#1C1C1E`, Elevated `#2C2C2E`, Primary Ink `#F5F5F7`, Secondary Ink `#8E8E93`, Hairline `rgba(255,255,255,0.09)`, Primary Action Fill `#FFFFFF` with `#111113` label.
    - Semantic accents used ONLY when meaningful: Recording dot/ring `#FF3B30` (iOS system red), Active/Connected dot `#30D158` (iOS system green).
- Keep all existing `VoxFlowTheme` and `Color` symbol names intact for backward compatibility, remapping their colors to this restrained monochrome palette!

## Strict File Ownership Boundaries
- `@core-engine`: Owns `VoxFlow/Shared/**` ONLY (including new `DictationIPCBridge.swift`).
- `@keyboard-ext`: Owns `VoxFlow/KeyboardExtension/**` ONLY.
- `@main-app`: Owns `VoxFlow/App/**` ONLY (including new `BackgroundDictationDaemon.swift`).
