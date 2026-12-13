import XCTest
@testable import VoxFlow

final class LocalTextRefinerTests: XCTestCase {

    func testFillerWordRemoval() {
        let raw = "um so basically I wanted to uh check if we can meet tomorrow"
        let result = LocalTextRefiner.refine(
            rawText: raw,
            style: .natural,
            dictionary: [],
            snippets: [],
            removeFillers: true,
            smartFormatting: true
        )
        XCTAssertFalse(result.cleanedText.lowercased().contains(" um "))
        XCTAssertFalse(result.cleanedText.lowercased().contains(" uh "))
        XCTAssertTrue(result.cleanedText.contains("check if we can meet tomorrow"))
    }

    func testMidSentenceSelfCorrection() {
        let raw = "let's meet at 5 actually 6pm"
        let result = LocalTextRefiner.refine(
            rawText: raw,
            style: .natural,
            dictionary: [],
            snippets: [],
            removeFillers: true,
            smartFormatting: true
        )
        XCTAssertTrue(result.cleanedText.contains("6pm"))
        XCTAssertFalse(result.cleanedText.contains("actually"))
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
            smartFormatting: true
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
            smartFormatting: true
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
