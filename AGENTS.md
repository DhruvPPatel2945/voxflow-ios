# AGENTS.md — VoxFlow iOS Engineering Rules

## Mission
Build **VoxFlow**, a 100% free, privacy-first, open-source iOS app (iOS 17+) with full Wispr Flow feature parity: system-wide AI voice keyboard extension, on-device speech-to-text, automatic filler-word removal & mid-sentence self-correction, smart list/paragraph formatting, personal dictionary, voice snippets, per-app writing styles, quick voice notes, and an in-person meeting notetaker with summaries, action items, and local Q&A search.

## Design System (Non-Generic Visual Brief)
- **Aesthetic**: Tactile Studio Editorial — crisp, calm, high-contrast ink & warm paper in Light Mode, deep studio obsidian in Dark Mode, accented with Signal Amber (`#F59E0B`) for active voice energy and Studio Coral (`#EF4444`) for recording state. No generic purple gradients.
- **Colors**:
  - `canvasBackground`: Light `#F8F7F4` / Dark `#0F1115`
  - `surfaceCard`: Light `#FFFFFF` / Dark `#181B22`
  - `surfaceElevated`: Light `#F1EFEA` / Dark `#222630`
  - `inkPrimary`: Light `#111318` / Dark `#F5F6F8`
  - `inkSecondary`: Light `#5A6070` / Dark `#9CA3AF`
  - `accentAmber`: `#F59E0B`
  - `recordingCoral`: `#EF4444`
  - `successSage`: `#10B981`
- **Motion**: Use SwiftUI spring animations (`Animation.spring(response: 0.32, dampingFraction: 0.78)`) and tactile `UIImpactFeedbackGenerator` / `UINotificationFeedbackGenerator` haptics.

## Shared API Contract (All Workers Must Match Exactly)
App Group Identifier: `group.com.voxflow.shared`

### Models (`VoxFlow/Shared/Models/VoxFlowModels.swift`)
- `enum WritingStylePreset: String, Codable, CaseIterable, Identifiable`: `.natural`, `.casual`, `.professional`, `.email`, `.codePrompt`, `.concise` (with `id`, `displayName`, `iconName`, `description`).
- `enum TranscriptionEngineMode: String, Codable, CaseIterable, Identifiable`: `.appleOnDevice`, `.localWhisper`, `.hybridAuto` (with `id`, `displayName`, `subtitle`).
- `struct DictionaryEntry: Codable, Identifiable, Equatable`: `id: UUID`, `term: String`, `spokenAliases: [String]`, `category: String`, `createdAt: Date`.
- `struct VoiceSnippet: Codable, Identifiable, Equatable`: `id: UUID`, `triggerPhrase: String`, `expansionText: String`, `category: String`, `usageCount: Int`, `createdAt: Date`.
- `struct DictationItem: Codable, Identifiable, Equatable`: `id: UUID`, `rawText: String`, `cleanedText: String`, `style: WritingStylePreset`, `languageCode: String`, `durationSeconds: Double`, `wordCount: Int`, `createdAt: Date`, `status: DictationStatus` (`.completed`, `.failed`), `errorMessage: String?`, `audioFileName: String?`.
- `struct VoiceNote: Codable, Identifiable, Equatable`: `id: UUID`, `title: String`, `body: String`, `tags: [String]`, `isPinned: Bool`, `durationSeconds: Double`, `createdAt: Date`, `updatedAt: Date`.
- `struct MeetingSegment: Codable, Identifiable, Equatable`: `id: UUID`, `timestampSeconds: Double`, `speakerLabel: String`, `text: String`, `isBookmarked: Bool`.
- `struct MeetingActionItem: Codable, Identifiable, Equatable`: `id: UUID`, `text: String`, `owner: String?`, `isCompleted: Bool`.
- `struct MeetingRecord: Codable, Identifiable, Equatable`: `id: UUID`, `title: String`, `createdAt: Date`, `durationSeconds: Double`, `segments: [MeetingSegment]`, `summary: String`, `keyDecisions: [String]`, `actionItems: [MeetingActionItem]`, `audioFileName: String?`.
- `struct AppSettings: Codable, Equatable`: `defaultStyle: WritingStylePreset`, `languageCode: String`, `engineMode: TranscriptionEngineMode`, `whisperBoostEnabled: Bool`, `removeFillersEnabled: Bool`, `smartFormattingEnabled: Bool`, `zeroDataRetention: Bool`, `hasCompletedOnboarding: Bool`, `optionalLLMEndpoint: String`, `optionalLLMModel: String`, `optionalLLMAPIKey: String`, `optionalLLMEnabled: Bool`.
- `struct LanguageOption: Identifiable, Hashable`: `id: String` (locale identifier), `name: String`, `flag: String`; static `supportedLanguages: [LanguageOption]`.

### Shared Store (`VoxFlow/Shared/Storage/AppGroupStore.swift`)
- `@MainActor final class AppGroupStore: ObservableObject`
- `static let appGroupID = "group.com.voxflow.shared"`
- `static let shared = AppGroupStore()`
- `@Published var settings: AppSettings`
- `@Published var dictionary: [DictionaryEntry]`
- `@Published var snippets: [VoiceSnippet]`
- `@Published var history: [DictationItem]`
- `@Published var notes: [VoiceNote]`
- `@Published var meetings: [MeetingRecord]`
- `@Published var isNotetakerRecording: Bool`
- Methods: `reloadAll()`, `saveSettings(_:)`, `addDictionaryEntry(_:)`, `deleteDictionaryEntry(id:)`, `addSnippet(_:)`, `updateSnippet(_:)`, `deleteSnippet(id:)`, `incrementSnippetUsage(id:)`, `recordDictation(_:)`, `deleteDictation(id:)`, `clearHistory()`, `saveNote(_:)`, `deleteNote(id:)`, `saveMeeting(_:)`, `deleteMeeting(id:)`, `setNotetakerRecording(_:)`, `sharedAudioDirectoryURL() -> URL`, `exportBackupJSON() -> Data?`, `importBackupJSON(_:) -> Bool`, `totalWordsDictated: Int`, `estimatedMinutesSaved: Double`.

### Core Engines (`VoxFlow/Shared/Engine/`)
- `struct LocalTextRefiner`:
  - `static func refine(rawText: String, style: WritingStylePreset, dictionary: [DictionaryEntry], snippets: [VoiceSnippet], removeFillers: Bool, smartFormatting: Bool) -> (cleanedText: String, matchedSnippetID: UUID?)`
- `struct OptionalLLMRefiner`:
  - `static func refineIfEnabled(text: String, style: WritingStylePreset, settings: AppSettings) async -> String`
- `@MainActor final class SpeechTranscriptionService: ObservableObject`:
  - `@Published var isRecording: Bool`
  - `@Published var isProcessing: Bool`
  - `@Published var liveTranscript: String`
  - `@Published var audioLevel: Float` (0.0...1.0)
  - `@Published var waveformSamples: [CGFloat]`
  - `@Published var elapsedSeconds: Double`
  - `@Published var errorMessage: String?`
  - `func requestPermissions() async -> Bool`
  - `static func microphonePermissionGranted() -> Bool`
  - `static func speechPermissionGranted() -> Bool`
  - `func startRecording(languageCode: String, whisperBoost: Bool, saveAudioFile: Bool, maxDurationSeconds: Double?, onAutoStop: (() -> Void)?) throws`
  - `func stopRecording() async -> (transcript: String, duration: Double, audioFileName: String?)`
  - `func cancelRecording()`
- `struct MeetingIntelligenceEngine`:
  - `static func analyze(segments: [MeetingSegment]) -> (summary: String, keyDecisions: [String], actionItems: [MeetingActionItem])`
  - `static func answerQuestion(_ query: String, meetings: [MeetingRecord]) -> (answer: String, citations: [(meetingTitle: String, timestamp: Double, excerpt: String)])`

## Strict File Ownership Boundaries
- `@core-engine`: Owns `VoxFlow/Shared/**` ONLY.
- `@keyboard-ext`: Owns `VoxFlow/KeyboardExtension/**` ONLY.
- `@main-app`: Owns `VoxFlow/App/**` ONLY.
- Coordinator: Owns `AGENTS.md`, `README.md`, `project.yml`, `VoxFlow.xcodeproj/**`, `VoxFlowTests/**`, `Assets.xcassets/**`.

## What Must Not Change
- Zero paid APIs, zero paywalls, zero subscriptions, zero placeholder `TODO` stubs in production code.
- Every Swift file must compile cleanly under Swift 5.9+ / iOS 17+ SDK with no missing imports.
