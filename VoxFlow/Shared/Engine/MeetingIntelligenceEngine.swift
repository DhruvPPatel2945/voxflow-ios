import Foundation

public struct MeetingIntelligenceEngine: Sendable {

    private static let stopWords: Set<String> = [
        "a", "an", "and", "are", "as", "at", "be", "been", "being", "but", "by",
        "can", "could", "did", "do", "does", "for", "from", "had", "has", "have",
        "he", "her", "here", "him", "his", "how", "i", "if", "in", "into", "is",
        "it", "its", "just", "me", "more", "my", "no", "not", "now", "of", "on",
        "or", "our", "out", "over", "she", "should", "so", "some", "than", "that",
        "the", "their", "them", "then", "there", "these", "they", "this", "to",
        "too", "up", "us", "very", "was", "we", "were", "what", "when", "where",
        "which", "who", "will", "with", "would", "you", "your", "yeah", "okay",
        "ok", "um", "uh", "like", "right", "well", "also", "about"
    ]

    // MARK: - Meeting Analysis (Extractive Summary, Decisions, Action Items)

    public static func analyze(
        segments: [MeetingSegment]
    ) -> (summary: String, keyDecisions: [String], actionItems: [MeetingActionItem]) {
        let nonEmptySegments = segments.filter {
            !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }

        guard !nonEmptySegments.isEmpty else {
            return (
                summary: "No transcript segments recorded yet.",
                keyDecisions: [],
                actionItems: []
            )
        }

        struct IndexedSentence {
            let index: Int
            let text: String
            let speaker: String
            let isBookmarked: Bool
            let tokens: [String]
        }

        var sentences: [IndexedSentence] = []
        var runningIndex = 0

        for segment in nonEmptySegments {
            let split = extractSentences(from: segment.text)
            for s in split {
                let tokens = tokenize(s)
                sentences.append(
                    IndexedSentence(
                        index: runningIndex,
                        text: s,
                        speaker: segment.speakerLabel,
                        isBookmarked: segment.isBookmarked,
                        tokens: tokens
                    )
                )
                runningIndex += 1
            }
        }

        guard !sentences.isEmpty else {
            return (
                summary: nonEmptySegments.map(\.text).joined(separator: " "),
                keyDecisions: [],
                actionItems: []
            )
        }

        // Compute document frequency & TF-IDF scores for extractive summarization
        let totalDocs = Double(sentences.count)
        var docFreq: [String: Int] = [:]
        for sentence in sentences {
            for uniqueTerm in Set(sentence.tokens) {
                docFreq[uniqueTerm, default: 0] += 1
            }
        }

        var scoredSentences: [(sentence: IndexedSentence, score: Double)] = []
        for sentence in sentences {
            guard !sentence.tokens.isEmpty else { continue }
            var termCounts: [String: Int] = [:]
            for token in sentence.tokens {
                termCounts[token, default: 0] += 1
            }

            var tfidfSum = 0.0
            for (term, count) in termCounts {
                let tf = Double(count) / Double(sentence.tokens.count)
                let df = Double(docFreq[term] ?? 1)
                let idf = log((totalDocs + 1.0) / (df + 1.0)) + 1.0
                tfidfSum += tf * idf
            }

            // Position boost: opening and closing sentences carry higher meeting framing signal
            let positionFactor: Double
            if sentence.index == 0 || sentence.index == sentences.count - 1 {
                positionFactor = 1.25
            } else if sentence.index < 3 {
                positionFactor = 1.12
            } else {
                positionFactor = 1.0
            }

            // Bookmark boost: user-flagged moments always rise to the top
            let bookmarkFactor = sentence.isBookmarked ? 1.85 : 1.0

            // Mild length normalization so very short interjections don't dominate
            let lengthFactor = sentence.tokens.count < 4 ? 0.65 : 1.0

            let finalScore = tfidfSum * positionFactor * bookmarkFactor * lengthFactor
            scoredSentences.append((sentence, finalScore))
        }

        let targetCount = min(max(3, sentences.count / 4), 5)
        let topSentences = scoredSentences
            .sorted { $0.score > $1.score }
            .prefix(targetCount)
            .sorted { $0.sentence.index < $1.sentence.index }
            .map { $0.sentence.text }

        let summary = topSentences.isEmpty
            ? sentences.prefix(3).map(\.text).joined(separator: " ")
            : topSentences.joined(separator: " ")

        // Decision extraction
        let decisionCues = [
            "decided", "agreed", "approved", "we will", "we'll",
            "let's go with", "lets go with", "settled on", "finalized",
            "moving forward with", "consensus", "greenlit", "confirmed that"
        ]
        var keyDecisions: [String] = []
        var seenDecisions = Set<String>()

        for sentence in sentences {
            let lower = sentence.text.lowercased()
            if decisionCues.contains(where: { lower.contains($0) }) {
                let cleaned = cleanExtractedSentence(sentence.text)
                let key = cleaned.lowercased()
                if !cleaned.isEmpty, seenDecisions.insert(key).inserted {
                    keyDecisions.append(cleaned)
                }
            }
        }

        // Action item extraction with heuristic owner detection
        let actionCues = [
            "action item", "need to", "needs to", "follow up", "follow-up",
            "todo", "to-do", "will send", "will share", "will update",
            "will check", "will prepare", "will schedule", "will create",
            "will review", "will draft", "will fix", "will reach out",
            "by monday", "by tuesday", "by wednesday", "by thursday",
            "by friday", "by tomorrow", "by end of", "assigned to",
            "please send", "please share", "can you "
        ]
        var actionItems: [MeetingActionItem] = []
        var seenActions = Set<String>()

        for sentence in sentences {
            let lower = sentence.text.lowercased()
            let hasActionCue = actionCues.contains(where: { lower.contains($0) })
                || lower.range(of: "\\b[a-z]+\\s+will\\s+[a-z]+", options: .regularExpression) != nil

            if hasActionCue {
                let cleaned = cleanExtractedSentence(sentence.text)
                let key = cleaned.lowercased()
                if !cleaned.isEmpty, seenActions.insert(key).inserted {
                    let owner = detectOwner(in: cleaned, fallbackSpeaker: sentence.speaker)
                    actionItems.append(
                        MeetingActionItem(text: cleaned, owner: owner, isCompleted: false)
                    )
                }
            }
        }

        return (summary: summary, keyDecisions: keyDecisions, actionItems: actionItems)
    }

    // MARK: - Local BM25 + Phrase Q&A Across All Meetings

    public static func answerQuestion(
        _ query: String,
        meetings: [MeetingRecord]
    ) -> (answer: String, citations: [(meetingTitle: String, timestamp: Double, excerpt: String)]) {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else {
            return (
                answer: "Ask a question about any recorded meeting — for example, \"What did we decide about launch dates?\"",
                citations: []
            )
        }

        guard !meetings.isEmpty else {
            return (
                answer: "You don't have any recorded meetings yet. Start the Meeting Notetaker to capture and search transcripts locally.",
                citations: []
            )
        }

        let queryTokens = tokenize(trimmedQuery)
        let queryLower = trimmedQuery.lowercased()

        struct CorpusDocument {
            let meetingTitle: String
            let segment: MeetingSegment
            let tokens: [String]
        }

        var corpus: [CorpusDocument] = []
        for meeting in meetings {
            for segment in meeting.segments {
                let trimmed = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                corpus.append(
                    CorpusDocument(
                        meetingTitle: meeting.title,
                        segment: segment,
                        tokens: tokenize(trimmed)
                    )
                )
            }
        }

        guard !corpus.isEmpty else {
            return (
                answer: "Your saved meetings don't have searchable transcript segments yet.",
                citations: []
            )
        }

        // BM25 parameters
        let k1 = 1.5
        let b = 0.75
        let totalDocs = Double(corpus.count)
        let avgDocLen = max(1.0, Double(corpus.reduce(0) { $0 + $1.tokens.count }) / totalDocs)

        var docFreq: [String: Int] = [:]
        for doc in corpus {
            for term in Set(doc.tokens) {
                docFreq[term, default: 0] += 1
            }
        }

        let searchTerms = queryTokens.isEmpty ? [queryLower] : queryTokens

        var scored: [(doc: CorpusDocument, score: Double)] = []
        for doc in corpus {
            var termCounts: [String: Int] = [:]
            for token in doc.tokens {
                termCounts[token, default: 0] += 1
            }

            let docLen = Double(max(1, doc.tokens.count))
            var bm25 = 0.0

            for term in searchTerms {
                let tf = Double(termCounts[term] ?? 0)
                if tf > 0 {
                    let df = Double(docFreq[term] ?? 0)
                    let idf = log(((totalDocs - df + 0.5) / (df + 0.5)) + 1.0)
                    let numerator = tf * (k1 + 1.0)
                    let denominator = tf + k1 * (1.0 - b + b * (docLen / avgDocLen))
                    bm25 += idf * (numerator / denominator)
                }
            }

            let textLower = doc.segment.text.lowercased()
            // Exact phrase bonus
            if queryLower.count >= 4, textLower.contains(queryLower) {
                bm25 += 3.5
            }
            // Meeting title match bonus
            let titleLower = doc.meetingTitle.lowercased()
            for term in searchTerms where titleLower.contains(term) {
                bm25 += 0.6
            }
            // Bookmark bonus
            if bm25 > 0 && doc.segment.isBookmarked {
                bm25 *= 1.25
            }

            if bm25 > 0 {
                scored.append((doc, bm25))
            }
        }

        guard !scored.isEmpty else {
            return (
                answer: "I couldn't find a matching mention for \"\(trimmedQuery)\" across your \(meetings.count) recorded meeting(s).",
                citations: []
            )
        }

        let topMatches = scored
            .sorted { $0.score > $1.score }
            .prefix(4)

        let citations: [(meetingTitle: String, timestamp: Double, excerpt: String)] = topMatches.map { match in
            (
                meetingTitle: match.doc.meetingTitle,
                timestamp: match.doc.segment.timestampSeconds,
                excerpt: match.doc.segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }

        let bulletLines = citations.map { citation in
            "• [\(citation.meetingTitle) @ \(formatTimestamp(citation.timestamp))]: \(citation.excerpt)"
        }

        let answer = "Found \(citations.count) relevant moment\(citations.count == 1 ? "" : "s") in your local transcripts:\n\n"
            + bulletLines.joined(separator: "\n")

        return (answer: answer, citations: citations)
    }

    // MARK: - Helpers

    private static func extractSentences(from text: String) -> [String] {
        var result: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { substring, _, _, _ in
            if let s = substring?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                result.append(s)
            }
        }
        if result.isEmpty {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                result.append(trimmed)
            }
        }
        return result
    }

    private static func tokenize(_ text: String) -> [String] {
        let lower = text.lowercased()
        let cleaned = lower.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(cleaned)
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .filter { $0.count > 1 && !stopWords.contains($0) }
    }

    private static func cleanExtractedSentence(_ text: String) -> String {
        var cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let regex = try? NSRegularExpression(pattern: "(?i)^action item[:\\s-]+") {
            let range = NSRange(cleaned.startIndex..., in: cleaned)
            cleaned = regex.stringByReplacingMatches(in: cleaned, range: range, withTemplate: "")
        }
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = cleaned.first {
            cleaned = first.uppercased() + cleaned.dropFirst()
        }
        return cleaned
    }

    private static func detectOwner(in sentence: String, fallbackSpeaker: String) -> String? {
        // Check "@Name" mention
        if let regex = try? NSRegularExpression(pattern: "@([A-Z][a-zA-Z]+)"),
           let match = regex.firstMatch(in: sentence, range: NSRange(sentence.startIndex..., in: sentence)),
           let nameRange = Range(match.range(at: 1), in: sentence) {
            return String(sentence[nameRange])
        }

        // Check "Assigned to Name"
        if let regex = try? NSRegularExpression(pattern: "(?i)assigned to\\s+([A-Z][a-zA-Z]+)"),
           let match = regex.firstMatch(in: sentence, range: NSRange(sentence.startIndex..., in: sentence)),
           let nameRange = Range(match.range(at: 1), in: sentence) {
            return String(sentence[nameRange])
        }

        // Check "<Name> will ..." or "<Name> needs to ..."
        let nonOwnerWords: Set<String> = [
            "We", "They", "This", "That", "It", "There", "Everyone", "Someone", "Team", "Please", "Action"
        ]
        if let regex = try? NSRegularExpression(pattern: "\\b([A-Z][a-z]+)\\s+(?:will|needs to|need to|should|to follow up)\\b"),
           let match = regex.firstMatch(in: sentence, range: NSRange(sentence.startIndex..., in: sentence)),
           let nameRange = Range(match.range(at: 1), in: sentence) {
            let candidate = String(sentence[nameRange])
            if !nonOwnerWords.contains(candidate) {
                return candidate
            }
        }

        // First-person commitment ("I will ...", "I'll ...", "I need to ...") -> attribute to speakerLabel
        let lower = sentence.lowercased()
        if lower.hasPrefix("i will ") || lower.hasPrefix("i'll ") || lower.hasPrefix("i need to ") {
            let trimmedSpeaker = fallbackSpeaker.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmedSpeaker.isEmpty ? nil : trimmedSpeaker
        }

        return nil
    }

    private static func formatTimestamp(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}
