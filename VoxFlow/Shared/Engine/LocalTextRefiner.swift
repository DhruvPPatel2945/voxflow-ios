import Foundation

public struct LocalTextRefiner: Sendable {

    // MARK: - Public Entry Point

    public static func refine(
        rawText: String,
        style: WritingStylePreset,
        dictionary: [DictionaryEntry],
        snippets: [VoiceSnippet],
        removeFillers: Bool,
        smartFormatting: Bool,
        languageCode: String = "en-US"
    ) -> (cleanedText: String, matchedSnippetID: UUID?) {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return ("", nil)
        }

        // 1. Voice Snippet trigger matching (exact or phrase-contained)
        if let snippetMatch = matchSnippet(in: trimmed, snippets: snippets) {
            if snippetMatch.wasFullReplacement {
                return (snippetMatch.text, snippetMatch.snippetID)
            }
            let refined = applyCorePipeline(
                snippetMatch.text,
                style: style,
                dictionary: dictionary,
                removeFillers: removeFillers,
                smartFormatting: smartFormatting,
                languageCode: languageCode
            )
            return (refined, snippetMatch.snippetID)
        }

        // 2. Full local refinement pipeline
        let cleaned = applyCorePipeline(
            trimmed,
            style: style,
            dictionary: dictionary,
            removeFillers: removeFillers,
            smartFormatting: smartFormatting,
            languageCode: languageCode
        )
        return (cleaned, nil)
    }

    // MARK: - Core Pipeline

    private static func applyCorePipeline(
        _ input: String,
        style: WritingStylePreset,
        dictionary: [DictionaryEntry],
        removeFillers: Bool,
        smartFormatting: Bool,
        languageCode: String
    ) -> String {
        var text = normalizeWhitespace(input)

        // Step 0: Transliterate stray Devanagari/Gujarati script to Romanized Latin for Hinglish/Gujlish
        if isRomanizedIndicMode(languageCode) {
            text = transliterateIndicScriptsToLatin(text)
            text = polishIndicASRSpelling(text)
        } else if isIndianEnglishMode(languageCode) {
            text = polishIndicASRSpelling(text)
        }

        // Step A: Multilingual mid-sentence self-corrections (English + Hinglish + Gujlish)
        text = resolveSelfCorrections(text)

        // Step B: Multilingual filler word removal (English + Hinglish + Gujlish)
        if removeFillers {
            text = stripFillerWords(text, languageCode: languageCode)
        }

        // Step C: Smart formatting (commands, lists, sentence boundaries, question detection, capitalization, paragraphs)
        if smartFormatting {
            text = applySpokenFormattingCommands(text)
            text = formatSpokenLists(text)
            text = insertSmartSentenceBoundaries(text)
            text = cleanPunctuationAndSpacing(text)
            text = fixSentenceCapitalizationAndPronouns(text, languageCode: languageCode)
            text = insertAutoParagraphBreaks(text)
        } else {
            text = cleanPunctuationAndSpacing(text)
        }

        // Step D: Personal dictionary replacements (case-sensitive target over aliases)
        if !dictionary.isEmpty {
            text = applyPersonalDictionary(text, entries: dictionary)
        }

        // Step E: WritingStylePreset tone adaptation
        text = applyStylePreset(text, style: style, languageCode: languageCode)

        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Language Mode Helpers

    private static func isRomanizedIndicMode(_ languageCode: String) -> Bool {
        let lower = languageCode.replacingOccurrences(of: "_", with: "-").lowercased()
        return lower == "en-in-hinglish"
            || lower == "en-in-gujlish"
            || lower.contains("hinglish")
            || lower.contains("gujlish")
    }

    private static func isIndianEnglishMode(_ languageCode: String) -> Bool {
        let lower = languageCode.replacingOccurrences(of: "_", with: "-").lowercased()
        return lower == "en-in" || lower == "hi-in" || lower == "gu-in"
    }

    // MARK: - 0. Script Normalization & Hinglish/Gujlish ASR Spelling Polish

    private static func transliterateIndicScriptsToLatin(_ input: String) -> String {
        let hasIndicScalar = input.unicodeScalars.contains { scalar in
            (scalar.value >= 0x0900 && scalar.value <= 0x097F) // Devanagari
                || (scalar.value >= 0x0A80 && scalar.value <= 0x0AFF) // Gujarati
        }
        guard hasIndicScalar else { return input }

        let mutable = NSMutableString(string: input) as CFMutableString
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripDiacritics, false)
        return normalizeWhitespace(mutable as String)
    }

    private static func polishIndicASRSpelling(_ input: String) -> String {
        var text = input

        // Ordered longest/most-specific first to avoid partial collisions
        let replacements: [(pattern: String, replacement: String)] = [
            // Gujlish ASR phonetic garbles
            ("(?i)\\bsue\\s+curry\\s+chair\\b", "su kare che"),
            ("(?i)\\bsu\\s+karay\\s+che\\b", "su kare che"),
            ("(?i)\\bsu\\s+kare\\s+chhe\\b", "su kare che"),
            ("(?i)\\bshu\\s+kare\\s+chhe\\b", "shu kare che"),
            ("(?i)\\bcame\\s+show\\b", "kem cho"),
            ("(?i)\\bcam\\s+cho\\b", "kem cho"),
            ("(?i)\\bchem\\s+cho\\b", "kem cho"),
            ("(?i)\\bkem\\s+choo\\b", "kem cho"),
            ("(?i)\\bmaja\\s+ma\\b", "majama"),
            ("(?i)\\bmazaa?\\s+ma\\b", "majama"),
            ("(?i)\\baavi\\s+ja\\s+je\\b", "aavi jaje"),
            ("(?i)\\bavi\\s+jaje\\b", "aavi jaje"),
            ("(?i)\\baavi\\s+jaaje\\b", "aavi jaje"),
            ("(?i)\\bmukli\\s+de\\s+je\\b", "mukli deje"),
            ("(?i)\\bmokli\\s+de\\s+je\\b", "mukli deje"),
            ("(?i)\\bmukli\\s+day\\b", "mukli de"),
            ("(?i)\\bbara\\s+bar\\b", "barabar"),
            ("(?i)\\bbaro\\s+bar\\b", "barabar"),
            ("(?i)\\bkevi\\s+reete\\b", "kevi rite"),
            ("(?i)\\bsaaru\\s+chhe\\b", "saru che"),
            ("(?i)\\bsaru\\s+chhe\\b", "saru che"),
            ("(?i)\\bkhabar\\s+nthi\\b", "khabar nathi"),
            ("(?i)\\bkoi\\s+vandho\\s+nai\\b", "koi vandho nahi"),
            ("(?i)\\baa\\s+je\\b", "aaje"),
            ("(?i)\\bkaa\\s+le\\b", "kaale"),
            // Hinglish ASR phonetic garbles
            ("(?i)\\bthick\\s+hai\\b", "theek hai"),
            ("(?i)\\bteek\\s+hai\\b", "theek hai"),
            ("(?i)\\bthik\\s+hai\\b", "theek hai"),
            ("(?i)\\btheek\\s+he\\b", "theek hai"),
            ("(?i)\\bkya\\s+hal\\s+hai\\b", "kya haal hai"),
            ("(?i)\\bkya\\s+haal\\s+he\\b", "kya haal hai"),
            ("(?i)\\bkia\\s+haal\\s+hai\\b", "kya haal hai"),
            ("(?i)\\bbahut\\s+acha\\b", "bahut accha"),
            ("(?i)\\bbohot\\s+acha\\b", "bahut accha"),
            ("(?i)\\bbohot\\s+accha\\b", "bahut accha"),
            ("(?i)\\bchallo\\b", "chalo"),
            ("(?i)\\bbhej\\s+de\\s+na\\b", "bhej dena"),
            ("(?i)\\bbhej\\s+day\\s+na\\b", "bhej dena"),
            ("(?i)\\bkar\\s+de\\s+na\\b", "kar dena"),
            ("(?i)\\bkar\\s+day\\s+na\\b", "kar dena"),
            ("(?i)\\bsamajh\\s+gya\\b", "samajh gaya"),
            ("(?i)\\bsamaj\\s+gaya\\b", "samajh gaya"),
            ("(?i)\\bkal\\s+milte\\s+hai\\b", "kal milte hain"),
            ("(?i)\\bkal\\s+milte\\s+he\\b", "kal milte hain"),
            ("(?i)\\bkya\\s+kar\\s+rhe\\s+ho\\b", "kya kar rahe ho"),
            ("(?i)\\bkoi\\s+bat\\s+nahi\\b", "koi baat nahi"),
            ("(?i)\\bho\\s+gya\\b", "ho gaya"),
            ("(?i)\\babhi\\s+ata\\s+hu\\b", "abhi aata hoon")
        ]

        for item in replacements {
            text = replaceRegex(item.pattern, in: text, with: item.replacement)
        }

        return text
    }

    // MARK: - 1. Voice Snippet Matching

    private struct SnippetMatchResult {
        let text: String
        let snippetID: UUID
        let wasFullReplacement: Bool
    }

    private static func matchSnippet(in rawText: String, snippets: [VoiceSnippet]) -> SnippetMatchResult? {
        let validSnippets = snippets
            .filter { !$0.triggerPhrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { $0.triggerPhrase.count > $1.triggerPhrase.count }

        let normalizedInput = normalizeForTriggerMatch(rawText)

        // Exact match or command-prefixed match ("insert <trigger>", "paste <trigger>", "use <trigger>")
        let commandPrefixes = ["insert ", "paste ", "use ", "expand ", "snippet "]
        for snippet in validSnippets {
            let trigger = normalizeForTriggerMatch(snippet.triggerPhrase)
            guard !trigger.isEmpty else { continue }

            if normalizedInput == trigger {
                return SnippetMatchResult(text: snippet.expansionText, snippetID: snippet.id, wasFullReplacement: true)
            }

            for prefix in commandPrefixes where normalizedInput == prefix + trigger {
                return SnippetMatchResult(text: snippet.expansionText, snippetID: snippet.id, wasFullReplacement: true)
            }
        }

        // Phrase-contained match at word boundaries
        for snippet in validSnippets {
            let escapedTrigger = NSRegularExpression.escapedPattern(for: snippet.triggerPhrase.trimmingCharacters(in: .whitespacesAndNewlines))
            let pattern = "(?i)(?:\\b(?:insert|paste|use)\\s+)?\\b\(escapedTrigger)\\b"
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: rawText, range: NSRange(rawText.startIndex..., in: rawText)),
               let range = Range(match.range, in: rawText) {
                var replaced = rawText
                replaced.replaceSubrange(range, with: snippet.expansionText)
                return SnippetMatchResult(text: replaced, snippetID: snippet.id, wasFullReplacement: false)
            }
        }

        return nil
    }

    private static func normalizeForTriggerMatch(_ text: String) -> String {
        let lower = text.lowercased()
        let allowed = lower.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || CharacterSet.whitespaces.contains($0) }
        return String(String.UnicodeScalarView(allowed))
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    // MARK: - 2. Multilingual Mid-Sentence Self-Correction Resolution

    private static func resolveSelfCorrections(_ input: String) -> String {
        var text = input

        // Cancel phrases: "scratch that", "never mind", "nevermind", "forget that"
        let cancelPattern = "(?i)(?:^|(?<=[.!?]\\s))[^.!?]*?\\b(?:scratch that|never\\s?mind|forget that|disregard that)\\b[,.!?\\s]*"
        text = replaceRegex(cancelPattern, in: text, with: "")

        let pivots = "actually|no wait|wait no|make that|sorry|i mean|rather|correction|nahi wait|nahi actually|nahi nahi|sorry nahi|etle nahi|na na"

        // Case 1: Time / number correction: "at 5 actually 6pm", "5 baje nahi 6 baje", "buy 3 no wait 5"
        let numericPivotPattern = "(?i)\\b\\d{1,4}(?::\\d{2})?(?:\\s?(?:am|pm|a\\.m\\.|p\\.m\\.|%|dollars|bucks|rupees|rs|minutes|hours|days|baje|vage))?\\b\\s*,?\\s*\\b(?:\(pivots)|nahi)\\b\\s*,?\\s*(?=\\d)"
        text = replaceRegex(numericPivotPattern, in: text, with: "")

        // Case 2: Day / Month / Indic temporal correction: "on Tuesday no wait Wednesday", "aaje nahi kaale"
        let daysAndMonths = "monday|tuesday|wednesday|thursday|friday|saturday|sunday|tomorrow|today|tonight|january|february|march|april|may|june|july|august|september|october|november|december|aaj|kal|parso|aaje|kaale"
        let calendarPivotPattern = "(?i)\\b(?:\(daysAndMonths))\\b\\s*,?\\s*\\b(?:\(pivots)|nahi)\\b\\s*,?\\s*(?=\\b(?:\(daysAndMonths))\\b)"
        text = replaceRegex(calendarPivotPattern, in: text, with: "")

        // Case 3: Name / Proper noun / Single-word correction: "send it to John no wait Sarah", "Rahul nahi nahi Rohit"
        let strongWordPivots = "no wait|wait no|actually no|make that|sorry no|correction|nahi wait|nahi actually|nahi nahi|sorry nahi|etle nahi|na na"
        let wordPivotPattern = "(?i)\\b[A-Za-z][A-Za-z0-9'-]*\\b\\s*,?\\s*\\b(?:\(strongWordPivots))\\b\\s*,?\\s*(?=[A-Za-z0-9])"
        text = replaceRegex(wordPivotPattern, in: text, with: "")

        // Case 4: "X actually Y" after common prepositions/verbs
        let actuallyPivotPattern = "(?i)(?<=\\b(?:to|at|for|with|on|in|from|call|email|text|message|meet|buy|order|pick|choose|use)\\s)[A-Za-z0-9:.'-]+\\s*,?\\s*\\bactually\\b\\s*,?\\s*(?=[A-Za-z0-9])"
        text = replaceRegex(actuallyPivotPattern, in: text, with: "")

        // Case 5: "I mean" replacement for immediate preceding word ("send it to Bob, I mean Rob")
        let iMeanPivotPattern = "(?i)(?<=\\b(?:to|at|for|with|on|in|from|about|call|email|text|meet)\\s)[A-Za-z0-9:.'-]+\\s*,?\\s*\\bi mean\\b\\s*,?\\s*(?=[A-Za-z0-9])"
        text = replaceRegex(iMeanPivotPattern, in: text, with: "")

        return normalizeWhitespace(text)
    }

    // MARK: - 3. Multilingual Filler Word Removal

    private static func stripFillerWords(_ input: String, languageCode: String) -> String {
        var text = input

        // Pure vocal fillers (always safe to remove as standalone words)
        text = replaceRegex("(?i)\\b(?:um+|uh+|erm+|hmm+|hm+|ah+|er)\\b[,.]?", in: text, with: "")

        // Multi-word English conversational fillers
        var phraseFillers = [
            "(?i)^\\bso\\b,?\\s+(?=(?:basically|actually|you know|i mean|um+|uh+|like,|can|could|would|should|will|did|do|does|is|are|was|were|who|what|when|where|why|how)\\b)",
            "(?i)(?:^|,\\s*)\\byou know\\b,?\\s*",
            "(?i)\\byou know what i mean\\b,?",
            "(?i)(?:^|,\\s*)\\bi mean\\b,?\\s*",
            "(?i)\\bsort of\\b",
            "(?i)\\bkind of\\b(?!\\s+(?:music|food|thing|person|movie|book|work|problem|question))",
            "(?i)(?:^|,\\s*|\\bso\\s+)\\bbasically\\b,?\\s*",
            "(?i)\\bbasically\\b(?=,)",
            "(?i)(?:^|\\s)\\blike\\s+like\\b",
            "(?i)^\\blike,\\s+",
            "(?i),\\s*\\blike,\\s*"
        ]

        // Hinglish & Gujlish verbal tics when used as fillers at clause starts / pauses
        let indicFillers = [
            "(?i)(?:^|(?<=[.!?]\\s)|,\\s*)\\barre\\b[,\\s]+",
            "(?i)(?:^|(?<=[.!?]\\s)|,\\s*)\\bhaan\\s+toh\\b[,\\s]*",
            "(?i)(?:^|(?<=[.!?]\\s)|,\\s*)\\bhan\\s+toh\\b[,\\s]*",
            "(?i)(?:^|(?<=[.!?]\\s)|,\\s*)\\btoh\\s+na\\b[,\\s]*",
            "(?i),\\s*\\btoh\\s+na\\b,?\\s*",
            "(?i)(?:^|(?<=[.!?]\\s)|,\\s*)\\bmatlab\\b,\\s*",
            "(?i)(?:^|(?<=[.!?]\\s))\\bmatlab\\b\\s+(?=[A-Za-z])",
            "(?i),\\s*\\bmatlab\\b,\\s*",
            "(?i)(?:^|(?<=[.!?]\\s)|,\\s*)\\bsu\\s+kevai\\b[,\\s]*",
            "(?i)(?:^|(?<=[.!?]\\s)|,\\s*)\\bshu\\s+kevai\\b[,\\s]*",
            "(?i)(?:^|(?<=[.!?]\\s)|,\\s*)\\baam\\s+toh\\b[,\\s]*",
            "(?i)(?:^|(?<=[.!?]\\s)|,\\s*)\\bbas\\s+yaar\\b[,\\s]*"
        ]

        if isRomanizedIndicMode(languageCode) || isIndianEnglishMode(languageCode) {
            phraseFillers.append(contentsOf: indicFillers)
        } else {
            // Still strip unmistakable Hinglish/Gujlish pause fillers even if user speaks Hinglish in en-US
            phraseFillers.append(contentsOf: [
                "(?i)(?:^|(?<=[.!?]\\s)|,\\s*)\\bhaan\\s+toh\\b[,\\s]*",
                "(?i)(?:^|(?<=[.!?]\\s)|,\\s*)\\bsu\\s+kevai\\b[,\\s]*",
                "(?i)(?:^|(?<=[.!?]\\s)|,\\s*)\\baam\\s+toh\\b[,\\s]*"
            ])
        }

        for pattern in phraseFillers {
            text = replaceRegex(pattern, in: text, with: " ")
        }

        // Collapse repeated adjacent words ("the the", "we we", "I I")
        text = replaceRegex("(?i)\\b([A-Za-z']+)\\s+\\1\\b", in: text, with: "$1")

        // Remove orphaned commas left behind by filler stripping
        text = replaceRegex("\\s*,\\s*,+", in: text, with: ",")
        text = replaceRegex("^\\s*[,;:]\\s*", in: text, with: "")
        text = replaceRegex("([.!?])\\s*,", in: text, with: "$1")

        return normalizeWhitespace(text)
    }

    // MARK: - 4. Smart Formatting (Commands, Lists, Boundaries, Questions, Paragraphs)

    private static func applySpokenFormattingCommands(_ input: String) -> String {
        var text = input
        text = replaceRegex("(?i)\\s*\\bnew paragraph\\b\\s*", in: text, with: "\n\n")
        text = replaceRegex("(?i)\\s*\\bnew line\\b\\s*", in: text, with: "\n")
        return text
    }

    private static func formatSpokenLists(_ input: String) -> String {
        var text = input

        // Detect spoken bulleted list: "bullet ... bullet ..."
        let bulletRegex = try? NSRegularExpression(pattern: "(?i)\\b(?:bullet point|bullet)\\b[:,-]?\\s*")
        let bulletMatches = bulletRegex?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []
        if bulletMatches.count >= 2 {
            var pieces: [String] = []
            var cursor = text.startIndex
            for (idx, match) in bulletMatches.enumerated() {
                guard let range = Range(match.range, in: text) else { continue }
                let before = text[cursor..<range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                if idx == 0, !before.isEmpty {
                    pieces.append(before)
                } else if idx > 0, !before.isEmpty {
                    pieces.append("• " + capitalizeFirstLetter(trimTrailingConnector(before)))
                }
                cursor = range.upperBound
            }
            let tail = text[cursor...].trimmingCharacters(in: .whitespacesAndNewlines)
            if !tail.isEmpty {
                pieces.append("• " + capitalizeFirstLetter(tail))
            }
            return pieces.joined(separator: "\n")
        }

        // Detect numbered lists via "number one ... number two ..." or "first ... second ... third ..."
        let numberWords: [(String, Int)] = [
            ("number one|step one|firstly|first", 1),
            ("number two|step two|secondly|second", 2),
            ("number three|step three|thirdly|third", 3),
            ("number four|step four|fourthly|fourth", 4),
            ("number five|step five|fifthly|fifth", 5),
            ("number six|step six|sixth", 6)
        ]

        var markerPositions: [(range: Range<String.Index>, number: Int)] = []
        var searchStart = text.startIndex

        for (wordPattern, num) in numberWords {
            let pattern = "(?i)(?:^|[.!?,;\\s])(?:and\\s+)?\\b(?:\(wordPattern))\\b[:,]?\\s+"
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: text, range: NSRange(searchStart..., in: text)),
               let range = Range(match.range, in: text) {
                markerPositions.append((range, num))
                searchStart = range.upperBound
            } else {
                break
            }
        }

        if markerPositions.count >= 2 {
            var lines: [String] = []
            let preamble = text[..<markerPositions[0].range.lowerBound]
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !preamble.isEmpty {
                lines.append(preamble)
            }

            for index in 0..<markerPositions.count {
                let start = markerPositions[index].range.upperBound
                let end = (index + 1 < markerPositions.count)
                    ? markerPositions[index + 1].range.lowerBound
                    : text.endIndex
                let itemBody = text[start..<end]
                    .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;")))
                if !itemBody.isEmpty {
                    let cleanedItem = capitalizeFirstLetter(trimTrailingConnector(itemBody))
                    lines.append("\(markerPositions[index].number). \(cleanedItem)")
                }
            }
            text = lines.joined(separator: "\n")
        }

        return text
    }

    private static func trimTrailingConnector(_ text: String) -> String {
        let trimmed = replaceRegex("(?i)[,;\\s]+\\b(?:and|then)\\b\\s*$", in: text, with: "")
        return trimmed.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;")))
    }

    /// Breaks long unpunctuated run-on speech at natural transition cues across English, Hinglish, and Gujlish.
    private static func insertSmartSentenceBoundaries(_ input: String) -> String {
        let lines = input.components(separatedBy: "\n")
        let processed = lines.map { line -> String in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return "" }

            // Skip list lines
            if trimmed.hasPrefix("• ") || trimmed.range(of: "^\\d+\\.\\s", options: .regularExpression) != nil {
                return trimmed
            }

            // Only segment long clauses lacking sentence-ending punctuation
            let words = trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard words.count >= 14 else { return trimmed }

            let twoWordCues: Set<String> = ["and then", "aur phir", "ane pachi"]
            let singleWordCues: Set<String> = ["also", "lekin", "however", "anyway", "pan", "because", "but", "so"]

            var output: [String] = []
            var wordsSinceBreak = 0
            var i = 0

            while i < words.count {
                let current = words[i]
                let lower = current.lowercased().trimmingCharacters(in: .punctuationCharacters)

                if i + 1 < words.count {
                    let nextLower = words[i + 1].lowercased().trimmingCharacters(in: .punctuationCharacters)
                    let pair = "\(lower) \(nextLower)"
                    let remaining = words.count - (i + 2)
                    if twoWordCues.contains(pair),
                       wordsSinceBreak >= 6,
                       remaining >= 3,
                       let lastWord = output.last,
                       !hasSentenceEndingPunctuation(lastWord) {
                        output[output.count - 1] = lastWord.trimmingCharacters(in: CharacterSet(charactersIn: ",;")) + "."
                        output.append(words[i])
                        output.append(words[i + 1])
                        wordsSinceBreak = 2
                        i += 2
                        continue
                    }
                }

                let remainingAfter = words.count - (i + 1)
                let minBeforeBreak = (lower == "but" || lower == "so" || lower == "because" || lower == "pan") ? 9 : 7
                if singleWordCues.contains(lower),
                   wordsSinceBreak >= minBeforeBreak,
                   remainingAfter >= 4,
                   let lastWord = output.last,
                   !hasSentenceEndingPunctuation(lastWord) {
                    output[output.count - 1] = lastWord.trimmingCharacters(in: CharacterSet(charactersIn: ",;")) + "."
                    output.append(current)
                    wordsSinceBreak = 1
                    i += 1
                    continue
                }

                output.append(current)
                if hasSentenceEndingPunctuation(current) {
                    wordsSinceBreak = 0
                } else {
                    wordsSinceBreak += 1
                }
                i += 1
            }

            return output.joined(separator: " ")
        }

        return processed.joined(separator: "\n")
    }

    private static func hasSentenceEndingPunctuation(_ word: String) -> Bool {
        guard let last = word.last else { return false }
        return last == "." || last == "?" || last == "!"
    }

    private static func cleanPunctuationAndSpacing(_ input: String) -> String {
        let lines = input.components(separatedBy: "\n")
        let cleanedLines = lines.map { line -> String in
            var s = line.trimmingCharacters(in: .whitespaces)
            guard !s.isEmpty else { return "" }
            // Collapse multiple spaces
            s = replaceRegex("[ \\t]{2,}", in: s, with: " ")
            // Remove space before punctuation
            s = replaceRegex("\\s+([,.!?;:])", in: s, with: "$1")
            // Ensure single space after punctuation when followed by a word (avoid breaking URLs/decimals/times)
            s = replaceRegex("([,!?;:])([A-Za-z])", in: s, with: "$1 $2")
            s = replaceRegex("([.!?])([A-Z])", in: s, with: "$1 $2")
            // Collapse duplicate periods (except ellipsis ...)
            s = replaceRegex("\\.\\.(?!\\.)", in: s, with: ".")
            return s
        }
        return cleanedLines.joined(separator: "\n")
    }

    private static func fixSentenceCapitalizationAndPronouns(_ input: String, languageCode: String) -> String {
        var text = input

        // Fix standalone lowercase "i" and common contractions
        text = replaceRegex("(?<=^|[\\s(\"'\\-])i(?=$|[\\s,.!?;:)'\"\\-])", in: text, with: "I")
        text = replaceRegex("\\bi'(m|ve|ll|d)\\b", in: text, with: "I'$1")

        // Capitalize first letter of each line and after sentence-ending punctuation
        var result = ""
        var shouldCapitalize = true

        for ch in text {
            if shouldCapitalize && ch.isLetter {
                result.append(contentsOf: ch.uppercased())
                shouldCapitalize = false
            } else {
                result.append(ch)
                if ch == "." || ch == "!" || ch == "?" || ch == "\n" {
                    shouldCapitalize = true
                } else if !ch.isWhitespace && ch != "•" && !ch.isNumber && ch != "\"" && ch != "'" {
                    shouldCapitalize = false
                }
            }
        }

        // Apply smart question mark detection & terminal punctuation per line / sentence
        let lines = result.components(separatedBy: "\n")
        let finalizedLines = lines.map { line -> String in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return "" }
            let isListLine = trimmed.hasPrefix("• ") || trimmed.range(of: "^\\d+\\.\\s", options: .regularExpression) != nil
            if isListLine {
                return trimmed
            }
            return applyQuestionAndTerminalPunctuation(to: trimmed, languageCode: languageCode)
        }

        return finalizedLines.joined(separator: "\n")
    }

    private static func applyQuestionAndTerminalPunctuation(to line: String, languageCode: String) -> String {
        let sentences = splitSentences(line)
        if sentences.count > 1 {
            return sentences.map { sentence -> String in
                var s = sentence.trimmingCharacters(in: .whitespaces)
                guard !s.isEmpty else { return "" }
                if isQuestionSentence(s, languageCode: languageCode) {
                    if s.hasSuffix(".") {
                        s.removeLast()
                        return s + "?"
                    } else if let last = s.last, !".!?:;".contains(last) {
                        return s + "?"
                    }
                } else if let last = s.last, !".!?:;".contains(last) {
                    return s + "."
                }
                return s
            }.joined(separator: " ")
        }

        var single = line
        if isQuestionSentence(single, languageCode: languageCode) {
            if single.hasSuffix(".") && !single.hasSuffix("...") {
                single.removeLast()
                return single + "?"
            }
            if let last = single.last, !".!?:;".contains(last) {
                return single + "?"
            }
            return single
        }

        if let last = single.last, !".!?:;".contains(last) {
            return single + "."
        }
        return single
    }

    /// Detects questions in English, Hinglish, and Gujlish.
    private static func isQuestionSentence(_ sentence: String, languageCode: String) -> Bool {
        let trimmed = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasSuffix("!") else { return false }
        if trimmed.hasSuffix("?") { return true }

        let cleaned = trimmed
            .lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: ".,;:\"'"))
        let words = cleaned.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard let first = words.first else { return false }

        // English interrogative starts (also allow a single discourse opener like "so" / "hey" / "well")
        let englishQuestionStarters: Set<String> = [
            "who", "what", "when", "where", "why", "how",
            "can", "could", "would", "should", "did", "do", "does",
            "is", "are", "was", "were", "will", "shall",
            "haven't", "hasn't", "isn't", "aren't", "don't", "doesn't", "didn't", "won't", "wouldn't", "couldn't"
        ]
        let discourseOpeners: Set<String> = ["so", "hey", "hi", "well", "ok", "okay", "bhai", "yaar"]
        let questionStartWord = (discourseOpeners.contains(first) && words.count >= 3) ? words[1] : first
        if englishQuestionStarters.contains(questionStartWord) && words.count >= 2 {
            // Avoid false positives on exclamations like "what a great day"
            if questionStartWord == "what" {
                let nextIdx = (questionStartWord == first) ? 1 : 2
                if words.count > nextIdx && words[nextIdx] == "a" {
                    return false
                }
            }
            return true
        }

        // Hinglish interrogative words & tag endings
        let hinglishQuestionWords: Set<String> = [
            "kya", "kab", "kahan", "kaha", "kaise", "kyun", "kyu", "kitna", "kitne", "kaun"
        ]
        if hinglishQuestionWords.contains(first)
            || cleaned.contains("kya haal")
            || cleaned.hasSuffix("hai na")
            || cleaned.hasSuffix("theek hai na")
            || cleaned.hasSuffix("kya") {
            return true
        }

        // Gujlish interrogative words & tag endings
        let gujlishQuestionWords: Set<String> = [
            "kem", "su", "shu", "kyare", "ketla", "ketlu", "kon"
        ]
        if gujlishQuestionWords.contains(first)
            || cleaned.contains("kem cho")
            || cleaned.contains("su kare che")
            || cleaned.contains("shu kare che")
            || cleaned.contains("kevi rite")
            || cleaned.hasSuffix("che ne")
            || cleaned.hasSuffix("chhe ne")
            || cleaned.hasSuffix("barabar ne") {
            return true
        }

        // Mid-sentence Hinglish/Gujlish question cues in Indic modes
        if isRomanizedIndicMode(languageCode) || isIndianEnglishMode(languageCode) {
            let indicMidCues: Set<String> = ["kya", "kab", "kahan", "kaise", "kyun", "kitna", "kem", "kyare", "ketla", "ketlu", "shu"]
            if words.contains(where: { indicMidCues.contains($0) }) {
                return true
            }
        }

        return false
    }

    private static func insertAutoParagraphBreaks(_ input: String) -> String {
        // Respect existing explicit newlines/lists
        guard !input.contains("\n") else { return input }

        let wordCount = input.split(whereSeparator: { $0.isWhitespace }).count
        guard wordCount >= 65 else { return input }

        let sentences = splitSentences(input)
        guard sentences.count >= 4 else { return input }

        var paragraphs: [String] = []
        var bucket: [String] = []

        for sentence in sentences {
            bucket.append(sentence)
            if bucket.count == 3 {
                paragraphs.append(bucket.joined(separator: " "))
                bucket.removeAll()
            }
        }
        if !bucket.isEmpty {
            paragraphs.append(bucket.joined(separator: " "))
        }

        return paragraphs.joined(separator: "\n\n")
    }

    // MARK: - 5. Personal Dictionary Replacement

    private static func applyPersonalDictionary(_ input: String, entries: [DictionaryEntry]) -> String {
        var text = input

        // Build (searchPhrase, replacementTerm) pairs sorted longest-first
        var replacements: [(phrase: String, target: String)] = []
        for entry in entries {
            let target = entry.term.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !target.isEmpty else { continue }
            replacements.append((target, target))
            for alias in entry.spokenAliases {
                let cleanAlias = alias.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleanAlias.isEmpty {
                    replacements.append((cleanAlias, target))
                }
            }
        }

        replacements.sort { $0.phrase.count > $1.phrase.count }

        for pair in replacements {
            let escaped = NSRegularExpression.escapedPattern(for: pair.phrase)
            let pattern = "(?i)(?<![A-Za-z0-9_])\(escaped)(?![A-Za-z0-9_])"
            let escapedReplacement = NSRegularExpression.escapedTemplate(for: pair.target)
            text = replaceRegex(pattern, in: text, with: escapedReplacement)
        }

        return text
    }

    // MARK: - 6. Writing Style Preset Adaptation

    private static func applyStylePreset(
        _ input: String,
        style: WritingStylePreset,
        languageCode: String
    ) -> String {
        var text = input

        switch style {
        case .natural:
            return text

        case .casual:
            // Trim trailing period on a single short sentence for natural chat feel (keep ? and !)
            let words = text.split(whereSeparator: { $0.isWhitespace })
            if !text.contains("\n"), words.count <= 14, text.hasSuffix("."), !text.hasSuffix("...") {
                let sentenceCount = splitSentences(text).count
                if sentenceCount <= 1 {
                    text.removeLast()
                }
            }
            return text

        case .professional:
            let formalReplacements: [(String, String)] = [
                ("(?i)\\bgonna\\b", "going to"),
                ("(?i)\\bwanna\\b", "want to"),
                ("(?i)\\bgotta\\b", "have to"),
                ("(?i)\\bkinda\\b", "somewhat"),
                ("(?i)\\bsorta\\b", "somewhat"),
                ("(?i)\\bdunno\\b", "do not know"),
                ("(?i)\\byeah\\b", "yes"),
                ("(?i)\\byep\\b", "yes"),
                ("(?i)\\bnope\\b", "no")
            ]
            for (pattern, replacement) in formalReplacements {
                text = replaceRegex(pattern, in: text, with: replacement)
            }
            text = fixSentenceCapitalizationAndPronouns(text, languageCode: languageCode)
            return text

        case .email:
            return formatAsEmail(text)

        case .codePrompt:
            // Preserve inline code cues like "backtick foo" or explicit technical formatting
            text = replaceRegex("(?i)\\bopen backtick\\s+", in: text, with: "`")
            text = replaceRegex("(?i)\\s+close backtick\\b", in: text, with: "`")
            return text

        case .concise:
            let conciseReplacements: [(String, String)] = [
                ("(?i)\\bi just wanted to (?:reach out and )?(?:say|let you know) that\\s+", ""),
                ("(?i)\\bjust wanted to\\s+", ""),
                ("(?i)\\bi think that maybe\\s+", ""),
                ("(?i)\\bin order to\\b", "to"),
                ("(?i)\\bat this point in time\\b", "now"),
                ("(?i)\\bdue to the fact that\\b", "because"),
                ("(?i)\\bfor the purpose of\\b", "for"),
                ("(?i)\\bin the event that\\b", "if"),
                ("(?i)\\bmake sure that you\\b", "please")
            ]
            for (pattern, replacement) in conciseReplacements {
                text = replaceRegex(pattern, in: text, with: replacement)
            }
            text = cleanPunctuationAndSpacing(text)
            text = fixSentenceCapitalizationAndPronouns(text, languageCode: languageCode)
            return text
        }
    }

    private static func formatAsEmail(_ input: String) -> String {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)

        // Separate greeting ("Hi Sarah," / "Hello team," / "Dear Alex,") into its own opening paragraph
        let greetingPattern = "^((?:Hi|Hello|Hey|Dear)\\s+[A-Za-z][A-Za-z .'-]{0,30})([,.!])?\\s+(.+)$"
        if let regex = try? NSRegularExpression(pattern: greetingPattern, options: [.caseInsensitive, .dotMatchesLineSeparators]),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let greetingRange = Range(match.range(at: 1), in: text),
           let bodyRange = Range(match.range(at: 3), in: text) {
            let greeting = String(text[greetingRange]).trimmingCharacters(in: .whitespaces)
            let body = capitalizeFirstLetter(String(text[bodyRange]).trimmingCharacters(in: .whitespacesAndNewlines))
            text = "\(greeting),\n\n\(body)"
        }

        // Separate closing ("Thanks," / "Best," / "Best regards," / "Sincerely," / "Cheers,") into closing block
        let closingPattern = "(?i)\\s+((?:Best regards|Warm regards|Kind regards|Thanks so much|Thank you|Thanks|Best|Regards|Sincerely|Cheers)[,.!]?(?:\\s+[A-Z][a-z]+)?\\.?)$"
        if let regex = try? NSRegularExpression(pattern: closingPattern),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let fullRange = Range(match.range, in: text),
           let closingRange = Range(match.range(at: 1), in: text) {
            let bodyPart = String(text[..<fullRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            var closingPart = String(text[closingRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            if closingPart.hasSuffix(".") {
                closingPart.removeLast()
            }
            if !closingPart.contains(",") {
                closingPart += ","
            }
            if !bodyPart.isEmpty {
                text = "\(bodyPart)\n\n\(closingPart)"
            }
        }

        return text
    }

    // MARK: - Utilities

    private static func normalizeWhitespace(_ text: String) -> String {
        let lines = text.components(separatedBy: .newlines)
        return lines
            .map { replaceRegex("[ \\t]+", in: $0, with: " ").trimmingCharacters(in: .whitespaces) }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func capitalizeFirstLetter(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }

    private static func splitSentences(_ text: String) -> [String] {
        var sentences: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { substring, _, _, _ in
            if let s = substring?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                sentences.append(s)
            }
        }
        return sentences
    }

    private static func replaceRegex(_ pattern: String, in text: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
    }
}
