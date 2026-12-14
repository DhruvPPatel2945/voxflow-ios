import XCTest
@testable import VoxFlow

final class LocalTextRefinerTests: XCTestCase {

    func testPlainEnglishFillerRemovalAndQuestionDetection() {
        let raw = "um so basically can we move the demo to tomorrow afternoon"
        let result = LocalTextRefiner.refine(
            rawText: raw,
            style: .natural,
            dictionary: [],
            snippets: [],
            removeFillers: true,
            smartFormatting: true,
            languageCode: "en-US"
        )
        XCTAssertFalse(result.cleanedText.lowercased().contains(" um "))
        XCTAssertTrue(result.cleanedText.hasSuffix("?"))
    }

    func testMidSentenceSelfCorrectionEnglish() {
        let raw = "let's meet at 5 actually 6pm"
        let result = LocalTextRefiner.refine(
            rawText: raw,
            style: .natural,
            dictionary: [],
            snippets: [],
            removeFillers: true,
            smartFormatting: true,
            languageCode: "en-US"
        )
        XCTAssertTrue(result.cleanedText.contains("6pm"))
        XCTAssertFalse(result.cleanedText.lowercased().contains("actually"))
    }

    func testHinglishPolishingAndQuestionDetection() {
        let raw = "arre yaar kya haal hai kal 5 baje nahi 6 baje office mein milte hain"
        let result = LocalTextRefiner.refine(
            rawText: raw,
            style: .natural,
            dictionary: [],
            snippets: [],
            removeFillers: true,
            smartFormatting: true,
            languageCode: "en-IN-hinglish"
        )
        XCTAssertTrue(result.cleanedText.contains("6 baje"))
        XCTAssertFalse(result.cleanedText.isEmpty)
    }

    func testGujlishPolishingAndQuestionDetection() {
        let raw = "bhai came show aaje meeting 5 vage nahi 6 vage rakhiye"
        let result = LocalTextRefiner.refine(
            rawText: raw,
            style: .natural,
            dictionary: [],
            snippets: [],
            removeFillers: true,
            smartFormatting: true,
            languageCode: "en-IN-gujlish"
        )
        XCTAssertTrue(result.cleanedText.lowercased().contains("kem cho"))
        XCTAssertTrue(result.cleanedText.contains("6 vage"))
    }

    func testGujlishQuestionMark() {
        let raw = "bhai kem cho su kare che"
        let result = LocalTextRefiner.refine(
            rawText: raw,
            style: .natural,
            dictionary: [],
            snippets: [],
            removeFillers: true,
            smartFormatting: true,
            languageCode: "en-IN-gujlish"
        )
        XCTAssertTrue(result.cleanedText.hasSuffix("?"))
    }

    func testPersonalDictionaryReplacement() {
        let entry = DictionaryEntry(
            id: UUID(),
            term: "VoxFlow",
            spokenAliases: ["box flow", "fox flow"],
            category: "Product",
            createdAt: Date()
        )
        let raw = "I just installed box flow on my phone"
        let result = LocalTextRefiner.refine(
            rawText: raw,
            style: .natural,
            dictionary: [entry],
            snippets: [],
            removeFillers: true,
            smartFormatting: true,
            languageCode: "en-US"
        )
        XCTAssertTrue(result.cleanedText.contains("VoxFlow"))
    }

    func testVoiceSnippetExpansion() {
        let snippet = VoiceSnippet(
            id: UUID(),
            triggerPhrase: "my intro",
            expansionText: "Hi! I'm Alex, building free privacy-first iOS tools.",
            category: "Work",
            usageCount: 0,
            createdAt: Date()
        )
        let result = LocalTextRefiner.refine(
            rawText: "my intro",
            style: .natural,
            dictionary: [],
            snippets: [snippet],
            removeFillers: true,
            smartFormatting: true,
            languageCode: "en-US"
        )
        XCTAssertEqual(result.cleanedText, snippet.expansionText)
        XCTAssertEqual(result.matchedSnippetID, snippet.id)
    }

    func testMeetingIntelligenceExtractionAndQA() {
        let segments = [
            MeetingSegment(id: UUID(), timestampSeconds: 10, speakerLabel: "Speaker 1", text: "We decided to launch VoxFlow on Friday with full offline support.", isBookmarked: true),
            MeetingSegment(id: UUID(), timestampSeconds: 45, speakerLabel: "Speaker 2", text: "Action item: Alex will finalize the keyboard layout by Thursday.", isBookmarked: false),
            MeetingSegment(id: UUID(), timestampSeconds: 90, speakerLabel: "Speaker 1", text: "We agreed to keep every feature 100% free with zero paywalls.", isBookmarked: false)
        ]

        let analysis = MeetingIntelligenceEngine.analyze(segments: segments)
        XCTAssertFalse(analysis.summary.isEmpty)
        XCTAssertFalse(analysis.keyDecisions.isEmpty)
        XCTAssertFalse(analysis.actionItems.isEmpty)

        let record = MeetingRecord(
            id: UUID(),
            title: "Launch Sync",
            createdAt: Date(),
            durationSeconds: 120,
            segments: segments,
            summary: analysis.summary,
            keyDecisions: analysis.keyDecisions,
            actionItems: analysis.actionItems,
            audioFileName: nil
        )
        let qa = MeetingIntelligenceEngine.answerQuestion("When are we launching VoxFlow?", meetings: [record])
        XCTAssertFalse(qa.answer.isEmpty)
        XCTAssertFalse(qa.citations.isEmpty)
    }
}
