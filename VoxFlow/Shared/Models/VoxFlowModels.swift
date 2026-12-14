import Foundation
import Speech

// MARK: - Writing Style Presets

public enum WritingStylePreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case natural
    case casual
    case professional
    case email
    case codePrompt
    case concise

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .natural: return "Natural"
        case .casual: return "Casual"
        case .professional: return "Professional"
        case .email: return "Email"
        case .codePrompt: return "Code Prompt"
        case .concise: return "Concise"
        }
    }

    public var iconName: String {
        switch self {
        case .natural: return "waveform"
        case .casual: return "bubble.left.and.bubble.right"
        case .professional: return "briefcase"
        case .email: return "envelope"
        case .codePrompt: return "chevron.left.forwardslash.chevron.right"
        case .concise: return "scissors"
        }
    }

    public var description: String {
        switch self {
        case .natural:
            return "Clean, balanced punctuation that preserves your natural voice."
        case .casual:
            return "Relaxed phrasing for texts and chats, trimming stiff trailing periods."
        case .professional:
            return "Polished grammar and formal phrasing for work docs and reports."
        case .email:
            return "Automatically structures greetings, body paragraphs, and sign-offs."
        case .codePrompt:
            return "Preserves technical identifiers, CLI syntax, and exact casing."
        case .concise:
            return "Tightens rambling sentences by stripping hedging and filler phrases."
        }
    }
}

// MARK: - Transcription Engine Mode

public enum TranscriptionEngineMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case appleOnDevice
    case localWhisper
    case hybridAuto

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .appleOnDevice: return "Apple On-Device"
        case .localWhisper: return "Local Whisper"
        case .hybridAuto: return "Hybrid Auto"
        }
    }

    public var subtitle: String {
        switch self {
        case .appleOnDevice:
            return "Strict offline Apple Neural Engine dictation (requires downloaded pack)."
        case .localWhisper:
            return "High-accuracy local Whisper model hook with Apple Speech fallback."
        case .hybridAuto:
            return "Fastest Apple Speech streaming with smart English, Hinglish & Gujlish polish."
        }
    }
}

// MARK: - Personal Dictionary

public struct DictionaryEntry: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var term: String
    public var spokenAliases: [String]
    public var category: String
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        term: String,
        spokenAliases: [String] = [],
        category: String = "General",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.term = term
        self.spokenAliases = spokenAliases
        self.category = category
        self.createdAt = createdAt
    }

    public static var starterEntries: [DictionaryEntry] {
        [
            DictionaryEntry(
                term: "VoxFlow",
                spokenAliases: ["vox flow", "box flow", "fox flow"],
                category: "Product"
            ),
            DictionaryEntry(
                term: "SwiftUI",
                spokenAliases: ["swift u i", "swift you i"],
                category: "Tech"
            ),
            DictionaryEntry(
                term: "Kubernetes",
                spokenAliases: ["cooper netties", "kuber netties", "k8s"],
                category: "Tech"
            ),
            DictionaryEntry(
                term: "PostgreSQL",
                spokenAliases: ["post gres", "postgres q l", "post gray"],
                category: "Tech"
            )
        ]
    }
}

// MARK: - Voice Snippets

public struct VoiceSnippet: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var triggerPhrase: String
    public var expansionText: String
    public var category: String
    public var usageCount: Int
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        triggerPhrase: String,
        expansionText: String,
        category: String = "General",
        usageCount: Int = 0,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.triggerPhrase = triggerPhrase
        self.expansionText = expansionText
        self.category = category
        self.usageCount = usageCount
        self.createdAt = createdAt
    }

    public static var starterSnippets: [VoiceSnippet] {
        [
            VoiceSnippet(
                triggerPhrase: "my intro",
                expansionText: "Hi there! Thanks for connecting — looking forward to chatting soon.",
                category: "Personal"
            ),
            VoiceSnippet(
                triggerPhrase: "meeting link",
                expansionText: "Here is my calendar link so you can grab any time that works best for you: https://cal.com/your-handle",
                category: "Scheduling"
            ),
            VoiceSnippet(
                triggerPhrase: "email sign off",
                expansionText: "Best regards,\nSent hands-free with VoxFlow",
                category: "Email"
            )
        ]
    }
}

// MARK: - Dictation History

public enum DictationStatus: String, Codable, Equatable, Sendable {
    case completed
    case failed
}

public struct DictationItem: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var rawText: String
    public var cleanedText: String
    public var style: WritingStylePreset
    public var languageCode: String
    public var durationSeconds: Double
    public var wordCount: Int
    public var createdAt: Date
    public var status: DictationStatus
    public var errorMessage: String?
    public var audioFileName: String?

    public init(
        id: UUID = UUID(),
        rawText: String,
        cleanedText: String,
        style: WritingStylePreset = .natural,
        languageCode: String = "en-US",
        durationSeconds: Double = 0,
        wordCount: Int? = nil,
        createdAt: Date = Date(),
        status: DictationStatus = .completed,
        errorMessage: String? = nil,
        audioFileName: String? = nil
    ) {
        self.id = id
        self.rawText = rawText
        self.cleanedText = cleanedText
        self.style = style
        self.languageCode = languageCode
        self.durationSeconds = durationSeconds
        self.wordCount = wordCount ?? cleanedText
            .split { $0.isWhitespace || $0.isNewline }
            .count
        self.createdAt = createdAt
        self.status = status
        self.errorMessage = errorMessage
        self.audioFileName = audioFileName
    }
}

// MARK: - Quick Voice Notes

public struct VoiceNote: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var body: String
    public var tags: [String]
    public var isPinned: Bool
    public var durationSeconds: Double
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        body: String,
        tags: [String] = [],
        isPinned: Bool = false,
        durationSeconds: Double = 0,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.tags = tags
        self.isPinned = isPinned
        self.durationSeconds = durationSeconds
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

// MARK: - Meeting Notetaker Models

public struct MeetingSegment: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var timestampSeconds: Double
    public var speakerLabel: String
    public var text: String
    public var isBookmarked: Bool

    public init(
        id: UUID = UUID(),
        timestampSeconds: Double,
        speakerLabel: String = "Speaker 1",
        text: String,
        isBookmarked: Bool = false
    ) {
        self.id = id
        self.timestampSeconds = timestampSeconds
        self.speakerLabel = speakerLabel
        self.text = text
        self.isBookmarked = isBookmarked
    }
}

public struct MeetingActionItem: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var text: String
    public var owner: String?
    public var isCompleted: Bool

    public init(
        id: UUID = UUID(),
        text: String,
        owner: String? = nil,
        isCompleted: Bool = false
    ) {
        self.id = id
        self.text = text
        self.owner = owner
        self.isCompleted = isCompleted
    }
}

public struct MeetingRecord: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var createdAt: Date
    public var durationSeconds: Double
    public var segments: [MeetingSegment]
    public var summary: String
    public var keyDecisions: [String]
    public var actionItems: [MeetingActionItem]
    public var audioFileName: String?

    public init(
        id: UUID = UUID(),
        title: String,
        createdAt: Date = Date(),
        durationSeconds: Double = 0,
        segments: [MeetingSegment] = [],
        summary: String = "",
        keyDecisions: [String] = [],
        actionItems: [MeetingActionItem] = [],
        audioFileName: String? = nil
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.durationSeconds = durationSeconds
        self.segments = segments
        self.summary = summary
        self.keyDecisions = keyDecisions
        self.actionItems = actionItems
        self.audioFileName = audioFileName
    }
}

// MARK: - App Settings

public struct AppSettings: Codable, Equatable, Sendable {
    public var defaultStyle: WritingStylePreset
    public var languageCode: String
    public var engineMode: TranscriptionEngineMode
    public var whisperBoostEnabled: Bool
    public var removeFillersEnabled: Bool
    public var smartFormattingEnabled: Bool
    public var zeroDataRetention: Bool
    public var hasCompletedOnboarding: Bool
    public var autoWarmFlowOnLaunch: Bool
    public var optionalLLMEndpoint: String
    public var optionalLLMModel: String
    public var optionalLLMAPIKey: String
    public var optionalLLMEnabled: Bool

    private enum CodingKeys: String, CodingKey {
        case defaultStyle
        case languageCode
        case engineMode
        case whisperBoostEnabled
        case removeFillersEnabled
        case smartFormattingEnabled
        case zeroDataRetention
        case hasCompletedOnboarding
        case autoWarmFlowOnLaunch
        case optionalLLMEndpoint
        case optionalLLMModel
        case optionalLLMAPIKey
        case optionalLLMEnabled
    }

    public init(
        defaultStyle: WritingStylePreset = .natural,
        languageCode: String = "en-US",
        engineMode: TranscriptionEngineMode = .hybridAuto,
        whisperBoostEnabled: Bool = false,
        removeFillersEnabled: Bool = true,
        smartFormattingEnabled: Bool = true,
        zeroDataRetention: Bool = false,
        hasCompletedOnboarding: Bool = false,
        optionalLLMEndpoint: String = "http://localhost:11434/v1/chat/completions",
        optionalLLMModel: String = "llama3.2",
        optionalLLMAPIKey: String = "",
        optionalLLMEnabled: Bool = false,
        autoWarmFlowOnLaunch: Bool = true
    ) {
        self.defaultStyle = defaultStyle
        self.languageCode = languageCode
        self.engineMode = engineMode
        self.whisperBoostEnabled = whisperBoostEnabled
        self.removeFillersEnabled = removeFillersEnabled
        self.smartFormattingEnabled = smartFormattingEnabled
        self.zeroDataRetention = zeroDataRetention
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.autoWarmFlowOnLaunch = autoWarmFlowOnLaunch
        self.optionalLLMEndpoint = optionalLLMEndpoint
        self.optionalLLMModel = optionalLLMModel
        self.optionalLLMAPIKey = optionalLLMAPIKey
        self.optionalLLMEnabled = optionalLLMEnabled
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.defaultStyle = try container.decodeIfPresent(WritingStylePreset.self, forKey: .defaultStyle) ?? .natural
        self.languageCode = try container.decodeIfPresent(String.self, forKey: .languageCode) ?? "en-US"
        self.engineMode = try container.decodeIfPresent(TranscriptionEngineMode.self, forKey: .engineMode) ?? .hybridAuto
        self.whisperBoostEnabled = try container.decodeIfPresent(Bool.self, forKey: .whisperBoostEnabled) ?? false
        self.removeFillersEnabled = try container.decodeIfPresent(Bool.self, forKey: .removeFillersEnabled) ?? true
        self.smartFormattingEnabled = try container.decodeIfPresent(Bool.self, forKey: .smartFormattingEnabled) ?? true
        self.zeroDataRetention = try container.decodeIfPresent(Bool.self, forKey: .zeroDataRetention) ?? false
        self.hasCompletedOnboarding = try container.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? false
        self.autoWarmFlowOnLaunch = try container.decodeIfPresent(Bool.self, forKey: .autoWarmFlowOnLaunch) ?? true
        self.optionalLLMEndpoint = try container.decodeIfPresent(String.self, forKey: .optionalLLMEndpoint) ?? "http://localhost:11434/v1/chat/completions"
        self.optionalLLMModel = try container.decodeIfPresent(String.self, forKey: .optionalLLMModel) ?? "llama3.2"
        self.optionalLLMAPIKey = try container.decodeIfPresent(String.self, forKey: .optionalLLMAPIKey) ?? ""
        self.optionalLLMEnabled = try container.decodeIfPresent(Bool.self, forKey: .optionalLLMEnabled) ?? false
    }

    public static let `default` = AppSettings()
}

// MARK: - Language Options (Hero Modes + 40+ Curated + Dynamic 100+ Locale Fallback)

public struct LanguageOption: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let flag: String

    public init(id: String, name: String, flag: String) {
        self.id = id
        self.name = name
        self.flag = flag
    }

    /// Short compact pill label (e.g. "EN", "Hinglish", "Gujlish", "HI", "GU", or 2-letter code).
    public var shortLabel: String {
        let lower = id.replacingOccurrences(of: "_", with: "-").lowercased()
        switch lower {
        case "en-in-hinglish":
            return "Hinglish"
        case "en-in-gujlish":
            return "Gujlish"
        case "hi-in":
            return "HI"
        case "gu-in":
            return "GU"
        default:
            if let primary = lower.split(separator: "-").first, !primary.isEmpty {
                return primary.uppercased()
            }
            return lower.uppercased()
        }
    }

    /// Underlying `SFSpeechRecognizer` locale identifier.
    /// Maps virtual Romanized modes (`en-IN-hinglish`, `en-IN-gujlish`) to `"en-IN"`.
    public var speechLocaleIdentifier: String {
        let normalized = id.replacingOccurrences(of: "_", with: "-")
        switch normalized.lowercased() {
        case "en-in-hinglish", "en-in-gujlish":
            return "en-IN"
        default:
            return normalized
        }
    }

    /// The 3 hero 1-tap quick dictation modes featured across the main studio and keyboard.
    public static let quickModes: [LanguageOption] = [
        LanguageOption(id: "en-US", name: "English", flag: "🇺🇸"),
        LanguageOption(id: "en-IN-hinglish", name: "Hinglish", flag: "🇮🇳"),
        LanguageOption(id: "en-IN-gujlish", name: "Gujlish", flag: "🇮🇳")
    ]

    public static let curatedLanguages: [LanguageOption] = [
        LanguageOption(id: "en-US", name: "English (US)", flag: "🇺🇸"),
        LanguageOption(id: "en-IN-hinglish", name: "Hinglish", flag: "🇮🇳"),
        LanguageOption(id: "en-IN-gujlish", name: "Gujlish", flag: "🇮🇳"),
        LanguageOption(id: "en-IN", name: "English (India)", flag: "🇮🇳"),
        LanguageOption(id: "hi-IN", name: "Hindi", flag: "🇮🇳"),
        LanguageOption(id: "gu-IN", name: "Gujarati", flag: "🇮🇳"),
        LanguageOption(id: "en-GB", name: "English (UK)", flag: "🇬🇧"),
        LanguageOption(id: "en-AU", name: "English (Australia)", flag: "🇦🇺"),
        LanguageOption(id: "en-CA", name: "English (Canada)", flag: "🇨🇦"),
        LanguageOption(id: "es-ES", name: "Spanish (Spain)", flag: "🇪🇸"),
        LanguageOption(id: "es-MX", name: "Spanish (Mexico)", flag: "🇲🇽"),
        LanguageOption(id: "es-US", name: "Spanish (US)", flag: "🇺🇸"),
        LanguageOption(id: "fr-FR", name: "French (France)", flag: "🇫🇷"),
        LanguageOption(id: "fr-CA", name: "French (Canada)", flag: "🇨🇦"),
        LanguageOption(id: "de-DE", name: "German", flag: "🇩🇪"),
        LanguageOption(id: "it-IT", name: "Italian", flag: "🇮🇹"),
        LanguageOption(id: "pt-BR", name: "Portuguese (Brazil)", flag: "🇧🇷"),
        LanguageOption(id: "pt-PT", name: "Portuguese (Portugal)", flag: "🇵🇹"),
        LanguageOption(id: "nl-NL", name: "Dutch", flag: "🇳🇱"),
        LanguageOption(id: "sv-SE", name: "Swedish", flag: "🇸🇪"),
        LanguageOption(id: "da-DK", name: "Danish", flag: "🇩🇰"),
        LanguageOption(id: "nb-NO", name: "Norwegian", flag: "🇳🇴"),
        LanguageOption(id: "fi-FI", name: "Finnish", flag: "🇫🇮"),
        LanguageOption(id: "pl-PL", name: "Polish", flag: "🇵🇱"),
        LanguageOption(id: "tr-TR", name: "Turkish", flag: "🇹🇷"),
        LanguageOption(id: "ru-RU", name: "Russian", flag: "🇷🇺"),
        LanguageOption(id: "uk-UA", name: "Ukrainian", flag: "🇺🇦"),
        LanguageOption(id: "ar-SA", name: "Arabic (Saudi Arabia)", flag: "🇸🇦"),
        LanguageOption(id: "he-IL", name: "Hebrew", flag: "🇮🇱"),
        LanguageOption(id: "ta-IN", name: "Tamil", flag: "🇮🇳"),
        LanguageOption(id: "ja-JP", name: "Japanese", flag: "🇯🇵"),
        LanguageOption(id: "ko-KR", name: "Korean", flag: "🇰🇷"),
        LanguageOption(id: "zh-CN", name: "Chinese (Simplified)", flag: "🇨🇳"),
        LanguageOption(id: "zh-TW", name: "Chinese (Traditional)", flag: "🇹🇼"),
        LanguageOption(id: "zh-HK", name: "Cantonese (Hong Kong)", flag: "🇭🇰"),
        LanguageOption(id: "th-TH", name: "Thai", flag: "🇹🇭"),
        LanguageOption(id: "vi-VN", name: "Vietnamese", flag: "🇻🇳"),
        LanguageOption(id: "id-ID", name: "Indonesian", flag: "🇮🇩"),
        LanguageOption(id: "ms-MY", name: "Malay", flag: "🇲🇾"),
        LanguageOption(id: "el-GR", name: "Greek", flag: "🇬🇷"),
        LanguageOption(id: "cs-CZ", name: "Czech", flag: "🇨🇿"),
        LanguageOption(id: "ro-RO", name: "Romanian", flag: "🇷🇴"),
        LanguageOption(id: "hu-HU", name: "Hungarian", flag: "🇭🇺")
    ]

    /// Combines the curated languages (including Hinglish & Gujlish) with any additional locales supported by Speech / Foundation.
    public static let supportedLanguages: [LanguageOption] = {
        var seen = Set<String>()
        var result: [LanguageOption] = []

        for option in curatedLanguages {
            let normalized = option.id.replacingOccurrences(of: "_", with: "-")
            if seen.insert(normalized.lowercased()).inserted {
                result.append(option)
            }
        }

        let speechLocales = SFSpeechRecognizer.supportedLocales()
        let dynamicOptions: [LanguageOption] = speechLocales.compactMap { locale in
            let normalizedID = locale.identifier.replacingOccurrences(of: "_", with: "-")
            guard seen.insert(normalizedID.lowercased()).inserted else { return nil }
            let displayName = Locale.current.localizedString(forIdentifier: normalizedID)
                ?? Locale(identifier: "en_US").localizedString(forIdentifier: normalizedID)
                ?? normalizedID
            let regionCode = locale.region?.identifier
                ?? normalizedID.split(separator: "-").last.map(String.init)
            let flag = flagEmoji(forRegionCode: regionCode)
            return LanguageOption(id: normalizedID, name: displayName, flag: flag)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        result.append(contentsOf: dynamicOptions)
        return result
    }()

    /// Resolves any locale code (including Hinglish, Gujlish, and 100+ system locales) into a displayable `LanguageOption`.
    public static func option(for code: String) -> LanguageOption {
        let normalized = code.replacingOccurrences(of: "_", with: "-")
        if let exact = supportedLanguages.first(where: { $0.id.caseInsensitiveCompare(normalized) == .orderedSame }) {
            return exact
        }
        if let quick = quickModes.first(where: { $0.id.caseInsensitiveCompare(normalized) == .orderedSame }) {
            return quick
        }
        let locale = Locale(identifier: normalized)
        let displayName = Locale.current.localizedString(forIdentifier: normalized)
            ?? Locale(identifier: "en_US").localizedString(forIdentifier: normalized)
            ?? normalized
        let regionCode = locale.region?.identifier
            ?? normalized.split(separator: "-").last.map(String.init)
        return LanguageOption(
            id: normalized,
            name: displayName,
            flag: flagEmoji(forRegionCode: regionCode)
        )
    }

    /// Converts an ISO 3166-1 alpha-2 region code (e.g. "US", "JP") into its regional indicator flag emoji.
    public static func flagEmoji(forRegionCode regionCode: String?) -> String {
        guard let code = regionCode?.uppercased(), code.count == 2 else {
            return "🌐"
        }
        let base: UInt32 = 127397
        var scalars = String.UnicodeScalarView()
        for scalar in code.unicodeScalars {
            guard scalar.value >= 65 && scalar.value <= 90,
                  let regional = UnicodeScalar(base + scalar.value) else {
                return "🌐"
            }
            scalars.append(regional)
        }
        return String(scalars)
    }
}
