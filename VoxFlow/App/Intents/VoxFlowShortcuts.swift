import AppIntents
import Foundation

extension Notification.Name {
    static let voxflowDeepLinkRecord = Notification.Name("com.voxflow.deeplink.record")
    static let voxflowDeepLinkNote = Notification.Name("com.voxflow.deeplink.note")
    static let voxflowDeepLinkMeeting = Notification.Name("com.voxflow.deeplink.meeting")
}

/// Shared launch action bridge so Siri, Shortcuts, and the Action Button can trigger
/// VoxFlow capture flows even when launching from a cold state.
enum VoxFlowPendingLaunchAction: String {
    case record
    case note
    case meeting

    private static let defaultsKey = "voxflow.pendingLaunchAction"

    static func store(_ action: VoxFlowPendingLaunchAction) {
        let defaults = UserDefaults(suiteName: AppGroupStore.appGroupID) ?? .standard
        defaults.set(action.rawValue, forKey: defaultsKey)
    }

    static func consume() -> VoxFlowPendingLaunchAction? {
        let defaults = UserDefaults(suiteName: AppGroupStore.appGroupID) ?? .standard
        guard let raw = defaults.string(forKey: defaultsKey),
              let action = VoxFlowPendingLaunchAction(rawValue: raw) else {
            return nil
        }
        defaults.removeObject(forKey: defaultsKey)
        return action
    }
}

struct CaptureVoiceNoteIntent: AppIntent {
    static var title: LocalizedStringResource = "Capture Voice Note"
    static var description = IntentDescription(
        "Opens VoxFlow to immediately record and clean up a quick voice note, or saves dictated text directly."
    )
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Note Text", description: "Optional dictated text to clean and save immediately.")
    var noteText: String?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        if let raw = noteText?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            let store = AppGroupStore.shared
            let settings = store.settings
            let refined = LocalTextRefiner.refine(
                rawText: raw,
                style: settings.defaultStyle,
                dictionary: store.dictionary,
                snippets: store.snippets,
                removeFillers: settings.removeFillersEnabled,
                smartFormatting: settings.smartFormattingEnabled,
                languageCode: settings.languageCode
            )
            let cleaned = await OptionalLLMRefiner.refineIfEnabled(
                text: refined.cleanedText,
                style: settings.defaultStyle,
                settings: settings
            )
            let title = Self.generateTitle(from: cleaned)
            let now = Date()
            let note = VoiceNote(
                id: UUID(),
                title: title,
                body: cleaned,
                tags: ["Shortcut"],
                isPinned: false,
                durationSeconds: 0,
                createdAt: now,
                updatedAt: now
            )
            store.saveNote(note)
            if let snippetID = refined.matchedSnippetID {
                store.incrementSnippetUsage(id: snippetID)
            }
            return .result(dialog: "Saved your VoxFlow voice note: \(title)")
        }

        VoxFlowPendingLaunchAction.store(.note)
        NotificationCenter.default.post(name: .voxflowDeepLinkNote, object: nil)
        return .result(dialog: "Opening VoxFlow to capture a voice note.")
    }

    private static func generateTitle(from text: String) -> String {
        let firstSentence = text
            .components(separatedBy: CharacterSet(charactersIn: ".!?\n"))
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if firstSentence.isEmpty {
            return "Voice Note"
        }
        if firstSentence.count <= 48 {
            return firstSentence
        }
        let endIndex = firstSentence.index(firstSentence.startIndex, offsetBy: 45)
        return String(firstSentence[..<endIndex]).trimmingCharacters(in: .whitespaces) + "..."
    }
}

struct StartMeetingNotetakerIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Meeting Notetaker"
    static var description = IntentDescription(
        "Opens VoxFlow and starts recording an in-person meeting with live transcription, bookmarks, and local AI summaries."
    )
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        VoxFlowPendingLaunchAction.store(.meeting)
        NotificationCenter.default.post(name: .voxflowDeepLinkMeeting, object: nil)
        return .result(dialog: "Starting VoxFlow Meeting Notetaker.")
    }
}

struct VoxFlowShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: CaptureVoiceNoteIntent(),
            phrases: [
                "Capture a voice note in \(.applicationName)",
                "Take a quick note with \(.applicationName)",
                "New voice note in \(.applicationName)"
            ],
            shortTitle: "Voice Note",
            systemImageName: "note.text.badge.plus"
        )
        AppShortcut(
            intent: StartMeetingNotetakerIntent(),
            phrases: [
                "Start a meeting in \(.applicationName)",
                "Record a meeting with \(.applicationName)",
                "Start meeting notetaker in \(.applicationName)"
            ],
            shortTitle: "Record Meeting",
            systemImageName: "person.2.wave.2.fill"
        )
    }
}
