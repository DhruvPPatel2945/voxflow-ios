import Foundation

public struct LocalTextRefiner: Sendable {

    // MARK: - Public Entry Point

    public static func refine(
        rawText: String,
        style: WritingStylePreset,
        dictionary: [DictionaryEntry],
        snippets: [VoiceSnippet],
        removeFillers: Bool,
        smartFormatting: Bool
    ) -> (cleanedText: String, matchedSnippetID: UUID?) {
        refine(
            rawText: rawText,
            style: style,
            dictionary: dictionary,
            snippets: snippets,
            removeFillers: removeFillers,
            smartFormatting: smartFormatting,
            languageCode: "en-US"
        )
    }

    public static func refine(
        rawText: String,
        style: WritingStylePreset,
        dictionary: [DictionaryEntry],
        snippets: [VoiceSnippet],
        removeFillers: Bool,
        smartFormatting: Bool,
        languageCode: String
    ) -> (cleanedText: String, matchedSnippetID: UUID?) {
        var workingText = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !workingText.isEmpty else {
            return ("", nil)
        }

        if LanguageOption.isRomanizedIndic(languageCode) {
            workingText = IndicRomanizer.romanize(workingText, languageCode: languageCode)
        }

        // 1. Voice Snippet trigger matching (exact or phrase-contained)
        if let snippetMatch = matchSnippet(in: workingText, snippets: snippets) {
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
            workingText,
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

        // Step A: Mid-sentence self-corrections ("at 5 actually 6pm", "to John no wait Sarah", "scratch that")
        text = resolveSelfCorrections(text)

        // Step B: Filler word removal
        if removeFillers {
            text = stripFillerWords(text)
        }

        // Step C: Smart formatting (lists, paragraphs, capitalization, punctuation)
        if smartFormatting {
            text = applySpokenFormattingCommands(text)
            text = formatSpokenLists(text)
            text = cleanPunctuationAndSpacing(text)
            text = fixSentenceCapitalizationAndPronouns(text)
            text = insertAutoParagraphBreaks(text)
        } else {
            text = cleanPunctuationAndSpacing(text)
        }

        // Step D: Personal dictionary & custom keywords (case-sensitive target over aliases)
        if !dictionary.isEmpty {
            text = applyPersonalDictionary(text, entries: dictionary, languageCode: languageCode)
        }

        // Step E: WritingStylePreset tone adaptation
        text = applyStylePreset(text, style: style)

        return text.trimmingCharacters(in: .whitespacesAndNewlines)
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

    // MARK: - 2. Mid-Sentence Self-Correction Resolution

    private static func resolveSelfCorrections(_ input: String) -> String {
        var text = input

        // Cancel phrases: "scratch that", "never mind", "nevermind", "forget that"
        // Drops the immediately preceding clause back to the previous sentence delimiter.
        let cancelPattern = "(?i)(?:^|(?<=[.!?]\\s))[^.!?]*?\\b(?:scratch that|never\\s?mind|forget that|disregard that)\\b[,.!?\\s]*"
        text = replaceRegex(cancelPattern, in: text, with: "")

        // Correction pivot patterns:
        // Case 1: Time / number correction: "at 5 actually 6pm", "buy 3 no wait 5", "5 baje nahi 6 baje"
        let numericPivotPattern = "(?i)\\b\\d{1,4}(?::\\d{2})?(?:\\s?(?:am|pm|a\\.m\\.|p\\.m\\.|%|dollars|bucks|minutes|hours|days|baje|vagye))?\\b\\s*,?\\s*\\b(?:actually|no wait|wait no|make that|sorry|i mean|rather|correction|nahi wait|nahi matlab|na wait)\\b\\s*,?\\s*(?=\\d)"
        text = replaceRegex(numericPivotPattern, in: text, with: "")

        // Case 2: Day / Month correction: "on Tuesday no wait Wednesday"
        let daysAndMonths = "monday|tuesday|wednesday|thursday|friday|saturday|sunday|tomorrow|today|tonight|aaje|kale|aaj|kal|january|february|march|april|may|june|july|august|september|october|november|december"
        let calendarPivotPattern = "(?i)\\b(?:\(daysAndMonths))\\b\\s*,?\\s*\\b(?:actually|no wait|wait no|make that|sorry|i mean|rather|correction|nahi wait|na wait)\\b\\s*,?\\s*(?=\\b(?:\(daysAndMonths))\\b)"
        text = replaceRegex(calendarPivotPattern, in: text, with: "")

        // Case 3: Name / Proper noun / Single-word correction: "send it to John no wait Sarah", "meet Alex actually Jordan"
        let wordPivotPattern = "(?i)\\b[A-Za-z][A-Za-z0-9'-]*\\b\\s*,?\\s*\\b(?:no wait|wait no|actually no|make that|sorry no|correction|nahi wait|na wait)\\b\\s*,?\\s*(?=[A-Za-z0-9])"
        text = replaceRegex(wordPivotPattern, in: text, with: "")

        // Case 4: "X actually Y" where X is a single token before "actually" and followed by a single replacement token or short phrase
        let actuallyPivotPattern = "(?i)(?<=\\b(?:to|at|for|with|on|in|from|call|email|text|message|meet|buy|order|pick|choose|use)\\s)[A-Za-z0-9:.'-]+\\s*,?\\s*\\bactually\\b\\s*,?\\s*(?=[A-Za-z0-9])"
        text = replaceRegex(actuallyPivotPattern, in: text, with: "")

        // Case 5: "I mean" replacement for immediate preceding word ("send it to Bob, I mean Rob")
        let iMeanPivotPattern = "(?i)(?<=\\b(?:to|at|for|with|on|in|from|about|call|email|text|meet)\\s)[A-Za-z0-9:.'-]+\\s*,?\\s*\\bi mean\\b\\s*,?\\s*(?=[A-Za-z0-9])"
        text = replaceRegex(iMeanPivotPattern, in: text, with: "")

        return normalizeWhitespace(text)
    }

    // MARK: - 3. Filler Word Removal

    private static func stripFillerWords(_ input: String) -> String {
        var text = input

        // Pure vocal fillers (always safe to remove as standalone words)
        text = replaceRegex("(?i)\\b(?:um+|uh+|erm+|hmm+|hm+|ah+|er|aa+m+)\\b[,.]?", in: text, with: "")

        // Multi-word conversational fillers (English + Hinglish/Gujlish hesitation cues)
        let phraseFillers = [
            "(?i)(?:^|,\\s*)\\byou know\\b,?\\s*",
            "(?i)\\byou know what i mean\\b,?",
            "(?i)(?:^|,\\s*)\\bi mean\\b,?\\s*",
            "(?i)(?:^|,\\s*)\\bmatlab ki\\b,?\\s*",
            "(?i)(?:^|,\\s*)\\btoh matlab\\b,?\\s*",
            "(?i)\\bsort of\\b",
            "(?i)\\bkind of\\b(?!\\s+(?:music|food|thing|person|movie|book|work|problem|question))",
            "(?i)(?:^|,\\s*)\\bbasically\\b,?\\s*",
            "(?i)\\bbasically\\b(?=,)",
            "(?i)(?:^|\\s)\\blike\\s+like\\b",
            "(?i)^\\blike,\\s+",
            "(?i),\\s*\\blike,\\s*"
        ]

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

    // MARK: - 4. Smart Formatting (Commands, Lists, Paragraphs, Punctuation)

    private static func applySpokenFormattingCommands(_ input: String) -> String {
        var text = input
        // Paragraph & line break voice keywords (English + Hinglish + Gujlish)
        text = replaceRegex("(?i)\\s*\\b(?:new paragraph|next paragraph|naya paragraph|navo paragraph)\\b\\s*", in: text, with: "\n\n")
        text = replaceRegex("(?i)\\s*\\b(?:new line|next line|nayi line|navi line|agli line)\\b\\s*", in: text, with: "\n")

        // Spoken punctuation & symbol keywords
        text = replaceRegex("(?i)\\s*\\bfull stop\\b", in: text, with: ".")
        text = replaceRegex("(?i)\\s*\\bquestion mark\\b", in: text, with: "?")
        text = replaceRegex("(?i)\\s*\\b(?:exclamation mark|exclamation point)\\b", in: text, with: "!")
        text = replaceRegex("(?i)\\s*\\bsemicolon\\b", in: text, with: ";")
        text = replaceRegex("(?i)\\bat the rate\\b", in: text, with: "@")
        text = replaceRegex("(?i)\\bhashtag\\s+([A-Za-z0-9_]+)", in: text, with: "#$1")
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

    private static func fixSentenceCapitalizationAndPronouns(_ input: String) -> String {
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

        // Add terminal period on prose lines that lack ending punctuation (excluding list items or headings)
        let lines = result.components(separatedBy: "\n")
        let finalizedLines = lines.map { line -> String in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return "" }
            let isListLine = trimmed.hasPrefix("• ") || trimmed.range(of: "^\\d+\\.\\s", options: .regularExpression) != nil
            if isListLine {
                return trimmed
            }
            if let last = trimmed.last, !".!?:;".contains(last) {
                return trimmed + "."
            }
            return trimmed
        }

        return finalizedLines.joined(separator: "\n")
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

    private static func applyPersonalDictionary(
        _ input: String,
        entries: [DictionaryEntry],
        languageCode: String
    ) -> String {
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
                    if IndicRomanizer.containsIndicScript(cleanAlias) {
                        let romanizedAlias = IndicRomanizer.romanize(cleanAlias, languageCode: languageCode)
                        if !romanizedAlias.isEmpty && romanizedAlias != cleanAlias {
                            replacements.append((romanizedAlias, target))
                        }
                    }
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

    private static func applyStylePreset(_ input: String, style: WritingStylePreset) -> String {
        var text = input

        switch style {
        case .natural:
            return text

        case .casual:
            // Trim trailing period on a single short sentence for natural chat feel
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
            text = fixSentenceCapitalizationAndPronouns(text)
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
            text = fixSentenceCapitalizationAndPronouns(text)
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
