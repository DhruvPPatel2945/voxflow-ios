import Combine
import Foundation

// MARK: - Backup Container

private struct VoxFlowBackupPayload: Codable {
    let version: Int
    let exportedAt: Date
    let settings: AppSettings
    let dictionary: [DictionaryEntry]
    let snippets: [VoiceSnippet]
    let history: [DictationItem]
    let notes: [VoiceNote]
    let meetings: [MeetingRecord]
}

// MARK: - AppGroupStore

@MainActor
public final class AppGroupStore: ObservableObject {
    public static let appGroupID = "group.com.voxflow.shared"
    public static let shared = AppGroupStore()

    // MARK: Published State

    @Published public var settings: AppSettings
    @Published public var dictionary: [DictionaryEntry]
    @Published public var snippets: [VoiceSnippet]
    @Published public var history: [DictationItem]
    @Published public var notes: [VoiceNote]
    @Published public var meetings: [MeetingRecord]
    @Published public var isNotetakerRecording: Bool

    // MARK: Persistence Constants

    private enum DefaultsKey {
        static let hasSeededStarterData = "voxflow.hasSeededStarterData.v1"
        static let isNotetakerRecording = "voxflow.isNotetakerRecording"
        static let settingsFallback = "voxflow.settings.json"
    }

    private enum FileName {
        static let settings = "settings.json"
        static let dictionary = "dictionary.json"
        static let snippets = "snippets.json"
        static let history = "history.json"
        static let notes = "notes.json"
        static let meetings = "meetings.json"
    }

    private static let dataChangedNotification = "com.voxflow.shared.dataDidChange" as CFString
    private static let notetakerChangedNotification = "com.voxflow.shared.notetakerDidChange" as CFString

    private let defaults: UserDefaults
    private let fileManager: FileManager
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private var darwinObserverRegistered = false

    // MARK: Init

    public init(defaults: UserDefaults? = nil, fileManager: FileManager = .default) {
        self.defaults = defaults ?? UserDefaults(suiteName: Self.appGroupID) ?? .standard
        self.fileManager = fileManager

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder

        self.settings = .default
        self.dictionary = []
        self.snippets = []
        self.history = []
        self.notes = []
        self.meetings = []
        self.isNotetakerRecording = false

        ensureDirectoriesExist()
        reloadAll()
        seedStarterDataIfNeeded()
        registerDarwinObservers()
    }

    deinit {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterRemoveEveryObserver(center, Unmanaged.passUnretained(self).toOpaque())
    }

    // MARK: Derived Metrics

    public var totalWordsDictated: Int {
        history.reduce(0) { $0 + max(0, $1.wordCount) }
    }

    /// Estimated minutes saved assuming 150 WPM voice dictation vs 40 WPM mobile typing.
    public var estimatedMinutesSaved: Double {
        let words = Double(totalWordsDictated)
        let typingMinutes = words / 40.0
        let speakingMinutes = words / 150.0
        return max(0.0, typingMinutes - speakingMinutes)
    }

    // MARK: Container Diagnostics

    public var isAppGroupContainerAvailable: Bool {
        fileManager.containerURL(forSecurityApplicationGroupIdentifier: Self.appGroupID) != nil
    }

    public var resolvedContainerPathDescription: String {
        if isAppGroupContainerAvailable {
            return "Shared App Group (\(Self.appGroupID))"
        }
        return "Local Sandbox Fallback (App Group not linked)"
    }

    // MARK: Directory Helpers

    public func sharedAudioDirectoryURL() -> URL {
        let audioDir = baseContainerURL().appendingPathComponent("VoxFlowAudio", isDirectory: true)
        if !fileManager.fileExists(atPath: audioDir.path) {
            try? fileManager.createDirectory(at: audioDir, withIntermediateDirectories: true)
        }
        return audioDir
    }

    private func dataDirectoryURL() -> URL {
        let dataDir = baseContainerURL().appendingPathComponent("VoxFlowData", isDirectory: true)
        if !fileManager.fileExists(atPath: dataDir.path) {
            try? fileManager.createDirectory(at: dataDir, withIntermediateDirectories: true)
        }
        return dataDir
    }

    private func baseContainerURL() -> URL {
        if let groupURL = fileManager.containerURL(forSecurityApplicationGroupIdentifier: Self.appGroupID) {
            return groupURL
        }
        if let docsURL = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first {
            return docsURL
        }
        return fileManager.temporaryDirectory
    }

    private func ensureDirectoriesExist() {
        _ = dataDirectoryURL()
        _ = sharedAudioDirectoryURL()
    }

    // MARK: Reload

    public func reloadAll() {
        if let loadedSettings: AppSettings = loadJSON(fileName: FileName.settings) {
            self.settings = loadedSettings
        } else if let data = defaults.data(forKey: DefaultsKey.settingsFallback),
                  let decoded = try? decoder.decode(AppSettings.self, from: data) {
            self.settings = decoded
        } else {
            self.settings = .default
        }

        self.dictionary = loadJSON(fileName: FileName.dictionary) ?? []
        self.snippets = loadJSON(fileName: FileName.snippets) ?? []
        self.history = (loadJSON(fileName: FileName.history) ?? [])
            .sorted { $0.createdAt > $1.createdAt }
        self.notes = sortNotes(loadJSON(fileName: FileName.notes) ?? [])
        self.meetings = (loadJSON(fileName: FileName.meetings) ?? [])
            .sorted { $0.createdAt > $1.createdAt }
        self.isNotetakerRecording = defaults.bool(forKey: DefaultsKey.isNotetakerRecording)
    }

    private func seedStarterDataIfNeeded() {
        guard !defaults.bool(forKey: DefaultsKey.hasSeededStarterData) else { return }
        defaults.set(true, forKey: DefaultsKey.hasSeededStarterData)

        if dictionary.isEmpty {
            dictionary = DictionaryEntry.starterEntries
            saveJSON(dictionary, fileName: FileName.dictionary)
        }
        if snippets.isEmpty {
            snippets = VoiceSnippet.starterSnippets
            saveJSON(snippets, fileName: FileName.snippets)
        }
    }

    // MARK: Settings

    public func saveSettings(_ newSettings: AppSettings) {
        self.settings = newSettings
        saveJSON(newSettings, fileName: FileName.settings)
        if let data = try? encoder.encode(newSettings) {
            defaults.set(data, forKey: DefaultsKey.settingsFallback)
        }
        postDarwinNotification(Self.dataChangedNotification)
    }

    // MARK: Dictionary CRUD

    public func addDictionaryEntry(_ entry: DictionaryEntry) {
        let trimmedTerm = entry.term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTerm.isEmpty else { return }

        var sanitized = entry
        sanitized.term = trimmedTerm
        sanitized.spokenAliases = entry.spokenAliases
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if let index = dictionary.firstIndex(where: {
            $0.id == sanitized.id || $0.term.caseInsensitiveCompare(sanitized.term) == .orderedSame
        }) {
            dictionary[index] = sanitized
        } else {
            dictionary.insert(sanitized, at: 0)
        }
        saveJSON(dictionary, fileName: FileName.dictionary)
        postDarwinNotification(Self.dataChangedNotification)
    }

    public func deleteDictionaryEntry(id: UUID) {
        dictionary.removeAll { $0.id == id }
        saveJSON(dictionary, fileName: FileName.dictionary)
        postDarwinNotification(Self.dataChangedNotification)
    }

    // MARK: Snippets CRUD

    public func addSnippet(_ snippet: VoiceSnippet) {
        let trigger = snippet.triggerPhrase.trimmingCharacters(in: .whitespacesAndNewlines)
        let expansion = snippet.expansionText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trigger.isEmpty, !expansion.isEmpty else { return }

        var sanitized = snippet
        sanitized.triggerPhrase = trigger
        sanitized.expansionText = expansion

        if let index = snippets.firstIndex(where: { $0.id == sanitized.id }) {
            snippets[index] = sanitized
        } else {
            snippets.insert(sanitized, at: 0)
        }
        saveJSON(snippets, fileName: FileName.snippets)
        postDarwinNotification(Self.dataChangedNotification)
    }

    public func updateSnippet(_ snippet: VoiceSnippet) {
        if let index = snippets.firstIndex(where: { $0.id == snippet.id }) {
            snippets[index] = snippet
        } else {
            snippets.insert(snippet, at: 0)
        }
        saveJSON(snippets, fileName: FileName.snippets)
        postDarwinNotification(Self.dataChangedNotification)
    }

    public func deleteSnippet(id: UUID) {
        snippets.removeAll { $0.id == id }
        saveJSON(snippets, fileName: FileName.snippets)
        postDarwinNotification(Self.dataChangedNotification)
    }

    public func incrementSnippetUsage(id: UUID) {
        guard let index = snippets.firstIndex(where: { $0.id == id }) else { return }
        snippets[index].usageCount += 1
        saveJSON(snippets, fileName: FileName.snippets)
        postDarwinNotification(Self.dataChangedNotification)
    }

    // MARK: Dictation History CRUD

    public func recordDictation(_ item: DictationItem) {
        if settings.zeroDataRetention {
            if let audioFileName = item.audioFileName {
                removeAudioFileIfPresent(named: audioFileName)
            }
            return
        }

        if let index = history.firstIndex(where: { $0.id == item.id }) {
            history[index] = item
        } else {
            history.insert(item, at: 0)
        }
        history.sort { $0.createdAt > $1.createdAt }
        saveJSON(history, fileName: FileName.history)
        postDarwinNotification(Self.dataChangedNotification)
    }

    public func deleteDictation(id: UUID) {
        if let existing = history.first(where: { $0.id == id }),
           let audioFileName = existing.audioFileName {
            removeAudioFileIfPresent(named: audioFileName)
        }
        history.removeAll { $0.id == id }
        saveJSON(history, fileName: FileName.history)
        postDarwinNotification(Self.dataChangedNotification)
    }

    public func clearHistory() {
        for item in history {
            if let audioFileName = item.audioFileName {
                removeAudioFileIfPresent(named: audioFileName)
            }
        }
        history.removeAll()
        saveJSON(history, fileName: FileName.history)
        postDarwinNotification(Self.dataChangedNotification)
    }

    // MARK: Notes CRUD

    public func saveNote(_ note: VoiceNote) {
        var updated = note
        updated.updatedAt = Date()

        if let index = notes.firstIndex(where: { $0.id == updated.id }) {
            notes[index] = updated
        } else {
            notes.insert(updated, at: 0)
        }
        notes = sortNotes(notes)
        saveJSON(notes, fileName: FileName.notes)
        postDarwinNotification(Self.dataChangedNotification)
    }

    public func deleteNote(id: UUID) {
        notes.removeAll { $0.id == id }
        saveJSON(notes, fileName: FileName.notes)
        postDarwinNotification(Self.dataChangedNotification)
    }

    private func sortNotes(_ list: [VoiceNote]) -> [VoiceNote] {
        list.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned {
                return lhs.isPinned && !rhs.isPinned
            }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    // MARK: Meetings CRUD

    public func saveMeeting(_ meeting: MeetingRecord) {
        if let index = meetings.firstIndex(where: { $0.id == meeting.id }) {
            meetings[index] = meeting
        } else {
            meetings.insert(meeting, at: 0)
        }
        meetings.sort { $0.createdAt > $1.createdAt }
        saveJSON(meetings, fileName: FileName.meetings)
        postDarwinNotification(Self.dataChangedNotification)
    }

    public func deleteMeeting(id: UUID) {
        if let existing = meetings.first(where: { $0.id == id }),
           let audioFileName = existing.audioFileName {
            removeAudioFileIfPresent(named: audioFileName)
        }
        meetings.removeAll { $0.id == id }
        saveJSON(meetings, fileName: FileName.meetings)
        postDarwinNotification(Self.dataChangedNotification)
    }

    // MARK: Cross-Process Meeting Notetaker Flag

    public func setNotetakerRecording(_ active: Bool) {
        self.isNotetakerRecording = active
        defaults.set(active, forKey: DefaultsKey.isNotetakerRecording)
        defaults.synchronize()
        postDarwinNotification(Self.notetakerChangedNotification)
    }

    // MARK: JSON Backup Export / Import

    public func exportBackupJSON() -> Data? {
        let payload = VoxFlowBackupPayload(
            version: 1,
            exportedAt: Date(),
            settings: settings,
            dictionary: dictionary,
            snippets: snippets,
            history: history,
            notes: notes,
            meetings: meetings
        )
        return try? encoder.encode(payload)
    }

    @discardableResult
    public func importBackupJSON(_ data: Data) -> Bool {
        guard let payload = try? decoder.decode(VoxFlowBackupPayload.self, from: data) else {
            return false
        }

        self.settings = payload.settings
        self.dictionary = payload.dictionary
        self.snippets = payload.snippets
        self.history = payload.history.sorted { $0.createdAt > $1.createdAt }
        self.notes = sortNotes(payload.notes)
        self.meetings = payload.meetings.sorted { $0.createdAt > $1.createdAt }

        saveJSON(settings, fileName: FileName.settings)
        if let encodedSettings = try? encoder.encode(settings) {
            defaults.set(encodedSettings, forKey: DefaultsKey.settingsFallback)
        }
        saveJSON(dictionary, fileName: FileName.dictionary)
        saveJSON(snippets, fileName: FileName.snippets)
        saveJSON(history, fileName: FileName.history)
        saveJSON(notes, fileName: FileName.notes)
        saveJSON(meetings, fileName: FileName.meetings)
        defaults.set(true, forKey: DefaultsKey.hasSeededStarterData)
        postDarwinNotification(Self.dataChangedNotification)
        return true
    }

    // MARK: File Persistence Helpers

    private func loadJSON<T: Decodable>(fileName: String) -> T? {
        let url = dataDirectoryURL().appendingPathComponent(fileName)
        guard fileManager.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? decoder.decode(T.self, from: data)
    }

    private func saveJSON<T: Encodable>(_ value: T, fileName: String) {
        let url = dataDirectoryURL().appendingPathComponent(fileName)
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: url, options: [.atomic])
    }

    private func removeAudioFileIfPresent(named fileName: String) {
        let url = sharedAudioDirectoryURL().appendingPathComponent(fileName)
        if fileManager.fileExists(atPath: url.path) {
            try? fileManager.removeItem(at: url)
        }
    }

    // MARK: Cross-Process Darwin Notifications

    private func registerDarwinObservers() {
        guard !darwinObserverRegistered else { return }
        darwinObserverRegistered = true

        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = Unmanaged.passUnretained(self).toOpaque()

        let callback: CFNotificationCallback = { _, observer, name, _, _ in
            guard let observer else { return }
            let store = Unmanaged<AppGroupStore>.fromOpaque(observer).takeUnretainedValue()
            let notificationName = name?.rawValue as String?
            Task { @MainActor in
                if notificationName == (AppGroupStore.notetakerChangedNotification as String) {
                    store.isNotetakerRecording = store.defaults.bool(forKey: DefaultsKey.isNotetakerRecording)
                } else {
                    store.reloadAll()
                }
            }
        }

        CFNotificationCenterAddObserver(
            center,
            observer,
            callback,
            Self.dataChangedNotification,
            nil,
            .deliverImmediately
        )
        CFNotificationCenterAddObserver(
            center,
            observer,
            callback,
            Self.notetakerChangedNotification,
            nil,
            .deliverImmediately
        )
    }

    private func postDarwinNotification(_ name: CFString) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(center, CFNotificationName(name), nil, nil, true)
    }
}
