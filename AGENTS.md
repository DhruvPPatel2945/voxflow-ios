# AGENTS.md — VoxFlow v2 iOS Engineering Rules (100X Upgrade)

## Mission
Upgrade **VoxFlow** (100% free, privacy-first, open-source iOS 17+ Wispr Flow alternative) to fix all speech-recognition & error bugs, add ultra-fast **Plain English, Hinglish, and Gujlish** detection with perfect sentence polishing, and elevate the UI/UX to an Apple Design Award–level **Liquid Studio** experience.

## Critical Bug Fixes Required (v2)
1. **Audio Session**: Use `.record` + `.spokenAudio` (with graceful fallback to `.playAndRecord` + `.default`) — NEVER `.measurement` which kills iOS voice AGC and makes speech undetectable.
2. **On-Device Recognition Trap**: In `.hybridAuto` (default), set `requiresOnDeviceRecognition = false` so Apple Speech works reliably for `en-IN`, `hi-IN`, `gu-IN`, and `en-US` even if offline assets aren't pre-downloaded. Only set `requiresOnDeviceRecognition = true` when user explicitly chooses `.appleOnDevice` AND `recognizer.supportsOnDeviceRecognition == true`.
3. **Native Hardware Tap Format**: Install `AVAudioEngine` tap with `format: nil` (never force stale `inputFormat` that can crash or go silent after route changes).
4. **Empty Final Callback Guard**: Maintain `bestNonEmptyTranscript` in `SpeechTranscriptionService` so an empty `isFinal` or benign error (`kAFAssistantErrorDomain` codes `203`, `216`, `301`, `1110`) NEVER wipes out captured spoken words.
5. **Locale Fallback & Gujlish/Hinglish Contextual Biasing**: Resolve `gujlish` and `hinglish` to `en-IN` (with fallback to `en-US`), resolve `gu-IN` with safe fallback to `hi-IN` → `en-IN` if unavailable on device, and attach `request.contextualStrings` with curated Gujlish/Hinglish/English vocabulary + user's Personal Dictionary terms!
6. **Keyboard Extension Permissions**: Check BOTH `microphonePermissionGranted()` AND `speechPermissionGranted()`, surface clear 1-tap fix actions, and support seamless `voxflow://record` handoff with a 1-tap "Paste Last Dictation" pill in the keyboard.

## Shared API Contract (Additions to v1 — Keep All Existing v1 APIs Intact!)
App Group Identifier: `group.com.voxflow.shared`

### Models (`VoxFlow/Shared/Models/VoxFlowModels.swift`)
- Keep all v1 types (`WritingStylePreset`, `TranscriptionEngineMode`, `DictionaryEntry`, `VoiceSnippet`, `DictationStatus`, `DictationItem`, `VoiceNote`, `MeetingSegment`, `MeetingActionItem`, `MeetingRecord`, `AppSettings`, `LanguageOption`).
- Add `LanguageOption.quickModes: [LanguageOption]` containing the 3 hero modes:
  - `en-US` ("English", flag `"🇺🇸"`, shortLabel `"EN"`)
  - `en-IN-hinglish` ("Hinglish", flag `"🇮🇳"`, shortLabel `"Hinglish"`)
  - `en-IN-gujlish` ("Gujlish", flag `"🇮🇳"`, shortLabel `"Gujlish"`)
- Add `shortLabel: String` and `speechLocaleIdentifier: String` computed properties on `LanguageOption` (where `en-IN-hinglish` and `en-IN-gujlish` map to `"en-IN"` for `SFSpeechRecognizer`, and all standard locales map to `id`).
- Default `AppSettings.languageCode` = `"en-IN-hinglish"`? No — default `"en-US"` or `"en-IN"`? Keep default `"en-US"` with 1-tap switching to `"en-IN-hinglish"` and `"en-IN-gujlish"` everywhere! Default `AppSettings.engineMode` = `.hybridAuto`.

### Shared Engine (`VoxFlow/Shared/Engine/`)
- `SpeechTranscriptionService`:
  - Keep all existing `@Published` properties and methods!
  - Add `@Published public var activeResolvedLocale: String = "en-US"`
  - Add `@Published public var statusHint: String? = nil`
  - Update `startRecording(...)` with optional `contextualWords: [String] = []` and `preferOfflineOnly: Bool = false` (default values so existing callers never break!).
- `LocalTextRefiner`:
  - Keep `static func refine(rawText:style:dictionary:snippets:removeFillers:smartFormatting:)` AND add optional `languageCode: String = "en-US"` parameter (with default `"en-US"` so all existing callers compile unchanged!).
  - Full Gujlish, Hinglish, and Plain English pipeline:
    - Transliterate stray Devanagari/Gujarati words to clean Romanized Hinglish/Gujlish when `languageCode` is `en-IN-hinglish` or `en-IN-gujlish`.
    - Remove English + Hinglish + Gujlish fillers cleanly.
    - Resolve English + Hinglish + Gujlish self-corrections (`nahi wait`, `nahi actually`, `etle nahi`, `sorry`).
    - Fix Indian-English / Hinglish / Gujlish ASR spelling & spacing (`kem cho`, `majama`, `su kare che`, `kya haal hai`, `theek hai`, `aaje`, `kaale`, `chalo`, `bhai`, `yaar`).
    - Automatic question mark detection for English, Hinglish (`kya`, `kab`, `kahan`, `kaise`, `kyun`, `hai na`), and Gujlish (`kem`, `su`, `shu`, `kyare`, `kevi rite`, `che ne`).
    - Natural sentence segmentation & perfect capitalization/punctuation.

### Design System (`VoxFlow/Shared/DesignSystem/VoxFlowTheme.swift`)
- Keep all existing `Color` and `VoxFlowTheme` tokens, `VoxFlowHaptics`, `VoxFlowCardModifier`, `LiveWaveformView`, and `RecordingPulseButton`.
- Add `public struct VoiceStudioOrbButton: View` (animated multi-ring reactive studio orb with `isRecording: Bool`, `isProcessing: Bool`, `audioLevel: Float`, `size: CGFloat = 84`, `action: () -> Void`).
- Add `public struct QuickLanguagePillBar: View` (sleek 3-pill selector for `English`, `Hinglish`, `Gujlish` with `selectedLanguageCode: String`, `compact: Bool = false`, `onSelect: (LanguageOption) -> Void`).

## Strict File Ownership Boundaries
- `@core-engine`: Owns `VoxFlow/Shared/**` ONLY.
- `@keyboard-ext`: Owns `VoxFlow/KeyboardExtension/**` ONLY.
- `@main-app`: Owns `VoxFlow/App/**` ONLY.
