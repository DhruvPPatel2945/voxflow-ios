# VoxFlow — Free, On-Device AI Voice Keyboard & Meeting Notetaker for iOS

VoxFlow is a 100% free, open-source, privacy-first iOS application (iOS 17+) inspired by Wispr Flow. It runs speech recognition, filler-word removal, mid-sentence self-correction, smart formatting, personal dictionary replacement, voice snippets, quick notes, and in-person meeting summarization **completely on-device for $0** — with no subscriptions, no word limits, and no required cloud accounts.

## Features

- **System-Wide AI Voice Keyboard (`VoxFlowKeyboard`)**: Works in Messages, Mail, WhatsApp, Slack, Notion, Notes, ChatGPT, and any standard iOS text field. Includes a live audio waveform, one-tap style & language switcher, quick snippet chips, 5-minute auto-submit, one-tap Undo, error recovery retry, and a seamless compact QWERTY fallback keyboard.
- **Zero-Cost On-Device Transcription & Whisper Mode**: Uses Apple's on-device `SFSpeechRecognizer` (with software Automatic Gain Control for quiet/whispered speech) plus a ready-to-wire `WhisperLocalTranscriber` protocol adapter for local `WhisperKit` / `whisper.cpp` models.
- **Automatic Cleanup & Self-Correction (`LocalTextRefiner`)**: Strips filler words (*"um"*, *"uh"*, *"you know"*, *"basically"*), resolves mid-sentence self-corrections (*"let's meet at 5... actually 6pm"* → *"Let's meet at 6pm."*), formats spoken lists into bullets or numbered items, and adapts tone across 6 writing styles (`Natural`, `Casual`, `Professional`, `Email`, `Code / Prompt`, `Concise`).
- **Personal Dictionary & Voice Snippets**: Teach VoxFlow custom names, acronyms, and spoken phonetic aliases, or speak a short trigger phrase (*"my intro"*) to expand an entire text block.
- **Quick Voice Notes & Siri / Action Button Shortcuts**: Capture thoughts instantly from the app, Siri, or the iPhone Action Button via `AppIntents`.
- **In-Person Meeting Notetaker & Local Q&A**: Record meetings with live timestamped transcripts and moment bookmarks, automatically generate summaries, key decisions, and checkable action items, and search across all past meetings using on-device BM25 Q&A.
- **Optional Local / BYOK LLM Polish**: Completely off by default. Power users can optionally point VoxFlow at a local Ollama/LM Studio server or any OpenAI-compatible free-tier endpoint.
- **Zero Data Retention Privacy Mode**: Toggle one switch in Settings to disable local dictation history storage.

## Quick Start (Xcode 15+ / 16+)

1. Open `VoxFlow.xcodeproj` in Xcode on macOS (or regenerate it anytime via `xcodegen generate` using `project.yml`).
2. Select your Apple Developer Team (a free personal Apple ID works for installing on your own iPhone) in **Signing & Capabilities** for both the `VoxFlow` and `VoxFlowKeyboard` targets.
3. Ensure both targets have the **App Groups** capability enabled with `group.com.voxflow.shared` (if your personal Apple ID requires a unique App Group prefix, update `AppGroupStore.appGroupID` in `VoxFlow/Shared/Storage/AppGroupStore.swift` and both `.entitlements` files to match).
4. Build and run the `VoxFlow` scheme on your iPhone (iOS 17.0+).
5. Follow the in-app 4-step onboarding:
   - Grant **Microphone** and **Speech Recognition** permissions.
   - Open **iOS Settings → General → Keyboard → Keyboards → Add New Keyboard → VoxFlow**.
   - Tap **VoxFlow** in the keyboard list and enable **Allow Full Access** (required by iOS for microphone access and shared App Group storage inside a keyboard extension).
6. In any app, press and hold the **Globe** key to switch to **VoxFlow**, tap the amber microphone, speak naturally, and tap the checkmark.

## Architecture

```
VoxFlow/
├── AGENTS.md                        # Multi-agent engineering rules & API contract
├── project.yml                      # XcodeGen project specification
├── VoxFlow.xcodeproj/               # Ready-to-open Xcode project (App + Keyboard + Tests)
├── VoxFlow/
│   ├── Shared/                      # Compiled into both App & Keyboard targets
│   │   ├── Models/                  # Codable data models & 100+ language definitions
│   │   ├── Storage/                 # App Group JSON + UserDefaults cross-process store
│   │   ├── Engine/                  # SpeechTranscription, LocalTextRefiner, OptionalLLM, MeetingIntelligence
│   │   └── DesignSystem/            # Tactile Studio Editorial theme, haptics, live waveform
│   ├── KeyboardExtension/           # Custom UIInputViewController + SwiftUI Voice/QWERTY UI
│   └── App/                         # Main SwiftUI app (Home, Notes, Meetings, Library, Onboarding, Settings, Intents)
└── VoxFlowTests/                    # Unit tests for text refinement & meeting intelligence
```

## Running Tests

Press `Cmd + U` in Xcode to run `VoxFlowTests`, covering filler removal, self-correction resolution, personal dictionary replacement, voice snippet expansion, list formatting, meeting summarization, and BM25 Q&A search.
