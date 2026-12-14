import SwiftUI
import UIKit

struct MeetingsView: View {
    @EnvironmentObject private var store: AppGroupStore
    @EnvironmentObject private var navState: AppNavigationState

    @State private var searchText: String = ""
    @State private var showAskMeetingsSheet: Bool = false
    @State private var selectedMeetingID: UUID?

    private var filteredMeetings: [MeetingRecord] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return store.meetings }
        return store.meetings.filter { meeting in
            meeting.title.lowercased().contains(query)
                || meeting.summary.lowercased().contains(query)
                || meeting.segments.contains(where: { $0.text.lowercased().contains(query) })
                || meeting.actionItems.contains(where: { $0.text.lowercased().contains(query) })
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.canvasBackground
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    actionHeader

                    if filteredMeetings.isEmpty {
                        emptyMeetingsState
                    } else {
                        List {
                            ForEach(filteredMeetings) { meeting in
                                NavigationLink(value: meeting.id) {
                                    meetingRow(meeting)
                                }
                                .listRowBackground(Color.surfaceCard)
                            }
                            .onDelete { offsets in
                                for index in offsets {
                                    store.deleteMeeting(id: filteredMeetings[index].id)
                                }
                            }
                        }
                        .scrollContentBackground(.hidden)
                    }
                }
            }
            .navigationTitle("Meetings")
            .searchable(text: $searchText, prompt: "Search meetings, summaries, transcripts")
            .navigationDestination(for: UUID.self) { meetingID in
                if let meeting = store.meetings.first(where: { $0.id == meetingID }) {
                    MeetingDetailView(meeting: meeting)
                }
            }
            .sheet(isPresented: $navState.showMeetingRecorderSheet) {
                ActiveMeetingRecorderSheet { savedMeeting in
                    store.saveMeeting(savedMeeting)
                }
            }
            .sheet(isPresented: $showAskMeetingsSheet) {
                AskMeetingsSheet(meetings: store.meetings) { meetingID in
                    showAskMeetingsSheet = false
                    selectedMeetingID = meetingID
                }
            }
            .sheet(
                isPresented: Binding(
                    get: { selectedMeetingID != nil },
                    set: { if !$0 { selectedMeetingID = nil } }
                )
            ) {
                if let id = selectedMeetingID,
                   let meeting = store.meetings.first(where: { $0.id == id }) {
                    NavigationStack {
                        MeetingDetailView(meeting: meeting, initialTab: .transcript)
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) {
                                    Button("Done") { selectedMeetingID = nil }
                                }
                            }
                    }
                }
            }
        }
    }

    // MARK: - Top Action Header

    private var actionHeader: some View {
        HStack(spacing: 12) {
            Button {
                VoxFlowHaptics.medium()
                navState.showMeetingRecorderSheet = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "record.circle.fill")
                        .font(.title3)
                    Text("Record Meeting")
                        .font(.subheadline.weight(.bold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.recordingCoral)
                )
                .foregroundStyle(.white)
            }

            Button {
                VoxFlowHaptics.light()
                showAskMeetingsSheet = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles.rectangle.stack")
                        .font(.title3)
                    Text("Ask Meetings")
                        .font(.subheadline.weight(.bold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.surfaceCard)
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(Color.accentAmber.opacity(0.45), lineWidth: 1.5)
                        )
                )
                .foregroundStyle(Color.inkPrimary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: - Past Meeting Row

    private func meetingRow(_ meeting: MeetingRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(meeting.title)
                    .font(.headline)
                    .foregroundStyle(Color.inkPrimary)
                    .lineLimit(1)
                Spacer()
                Text(formatDuration(meeting.durationSeconds))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.inkSecondary)
            }

            if !meeting.summary.isEmpty {
                Text(meeting.summary)
                    .font(.caption)
                    .foregroundStyle(Color.inkSecondary)
                    .lineLimit(2)
            }

            HStack(spacing: 12) {
                Label(meeting.createdAt.formatted(date: .abbreviated, time: .shortened), systemImage: "calendar")
                    .font(.caption2)
                    .foregroundStyle(Color.inkSecondary)

                let completedCount = meeting.actionItems.filter(\.isCompleted).count
                Label("\(completedCount)/\(meeting.actionItems.count) actions", systemImage: "checklist")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(meeting.actionItems.isEmpty ? Color.inkSecondary : Color.accentAmber)

                let bookmarks = meeting.segments.filter(\.isBookmarked).count
                if bookmarks > 0 {
                    Label("\(bookmarks)", systemImage: "star.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.accentAmber)
                }
            }
        }
        .padding(.vertical, 6)
    }

    // MARK: - Empty State

    private var emptyMeetingsState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "person.2.wave.2.fill")
                .font(.system(size: 42))
                .foregroundStyle(Color.accentAmber)

            Text("In-Person Meeting Notetaker")
                .font(.title3.weight(.bold))
                .foregroundStyle(Color.inkPrimary)

            Text("Record meetings locally on your iPhone with live transcripts, one-tap bookmarks, automatic summaries, action items, and private AI Q&A.")
                .font(.subheadline)
                .foregroundStyle(Color.inkSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private func formatDuration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let hours = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }
}

// MARK: - Active Meeting Recorder Sheet

private struct ActiveMeetingRecorderSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppGroupStore

    let onFinish: (MeetingRecord) -> Void

    @StateObject private var speechService = SpeechTranscriptionService()
    @State private var meetingTitle: String = ""
    @State private var segments: [MeetingSegment] = []
    @State private var consumedTranscriptLength: Int = 0
    @State private var currentSpeaker: String = "Speaker 1"
    @State private var isSummarizing: Bool = false
    @State private var permissionDenied: Bool = false

    private let speakerOptions = ["Speaker 1", "Speaker 2", "Me", "Guest"]

    private var contextualWords: [String] {
        store.dictionary.map(\.term) + store.dictionary.flatMap(\.spokenAliases)
    }

    private var liveUncommittedText: String {
        let full = speechService.liveTranscript
        guard full.count > consumedTranscriptLength else { return "" }
        let start = full.index(full.startIndex, offsetBy: consumedTranscriptLength)
        return String(full[start...]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                // Header & Timer
                VStack(spacing: 10) {
                    TextField("Meeting Title (e.g. Product Sync)", text: $meetingTitle)
                        .font(.headline)
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.surfaceCard)
                        )
                        .foregroundStyle(Color.inkPrimary)

                    HStack {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(speechService.isRecording ? Color.recordingCoral : Color.inkSecondary)
                                .frame(width: 10, height: 10)
                            Text(speechService.isRecording ? "RECORDING LIVE" : "READY")
                                .font(.caption.weight(.bold))
                                .tracking(0.8)
                                .foregroundStyle(speechService.isRecording ? Color.recordingCoral : Color.inkSecondary)
                        }

                        Spacer()

                        let currentLang = LanguageOption.option(for: store.settings.languageCode)
                        Text("\(currentLang.flag) \(currentLang.shortLabel)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.inkPrimary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.surfaceElevated))

                        Text(formatTimer(speechService.elapsedSeconds))
                            .font(.title2.weight(.bold).monospacedDigit())
                            .foregroundStyle(Color.inkPrimary)
                    }

                    LiveWaveformView(samples: speechService.waveformSamples, isRecording: speechService.isRecording)
                        .frame(height: 44)
                        .padding(.horizontal, 4)

                    // Speaker Selector
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(speakerOptions, id: \.self) { speaker in
                                Button {
                                    commitLiveSegment(bookmarked: false)
                                    currentSpeaker = speaker
                                } label: {
                                    Text(speaker)
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(
                                            Capsule().fill(currentSpeaker == speaker ? Color.accentAmber : Color.surfaceElevated)
                                        )
                                        .foregroundStyle(currentSpeaker == speaker ? .white : Color.inkSecondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.surfaceCard)
                )

                // Live Scrolling Transcript
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(segments) { segment in
                                segmentRow(segment)
                                    .id(segment.id)
                            }

                            if !liveUncommittedText.isEmpty {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(currentSpeaker)
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(Color.accentAmber)
                                        Text(formatTimer(speechService.elapsedSeconds))
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(Color.inkSecondary)
                                    }
                                    Text(liveUncommittedText)
                                        .font(.subheadline)
                                        .foregroundStyle(Color.inkPrimary.opacity(0.85))
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(Color.surfaceElevated)
                                )
                                .id("live-tail")
                            }
                        }
                        .padding(.horizontal, 4)
                    }
                    .onChange(of: speechService.liveTranscript) { _, _ in
                        if liveUncommittedText.count > 160 {
                            commitLiveSegment(bookmarked: false)
                        }
                        withAnimation {
                            proxy.scrollTo("live-tail", anchor: .bottom)
                        }
                    }
                }

                if let error = speechService.errorMessage, !error.isEmpty {
                    HStack(spacing: 10) {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(Color.recordingCoral)
                        Spacer()
                        if permissionDenied {
                            Button("Grant") {
                                startMeetingRecording()
                            }
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(Color.accentAmber))

                            Button("Settings") {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.inkPrimary)
                        }
                    }
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.recordingCoral.opacity(0.10))
                    )
                }

                // Bottom Controls
                HStack(spacing: 12) {
                    Button {
                        bookmarkCurrentMoment()
                    } label: {
                        Label("Bookmark Moment", systemImage: "star.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Color.surfaceCard)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .stroke(Color.accentAmber, lineWidth: 1.5)
                                    )
                            )
                            .foregroundStyle(Color.accentAmber)
                    }
                    .disabled(isSummarizing)

                    Button {
                        finishAndSummarize()
                    } label: {
                        HStack(spacing: 8) {
                            if isSummarizing {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "checkmark.circle.fill")
                            }
                            Text(isSummarizing ? "Summarizing…" : "Finish & Summarize")
                                .font(.subheadline.weight(.bold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.recordingCoral)
                        )
                        .foregroundStyle(.white)
                    }
                    .disabled(isSummarizing)
                }
            }
            .padding(16)
            .background(Color.canvasBackground.ignoresSafeArea())
            .navigationTitle("Live Notetaker")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        speechService.cancelRecording()
                        AppGroupStore.shared.setNotetakerRecording(false)
                        dismiss()
                    }
                    .disabled(isSummarizing)
                }
            }
            .onAppear {
                startMeetingRecording()
            }
            .onDisappear {
                if speechService.isRecording {
                    speechService.cancelRecording()
                }
                AppGroupStore.shared.setNotetakerRecording(false)
            }
        }
        .interactiveDismissDisabled(speechService.isRecording || isSummarizing)
    }

    private func segmentRow(_ segment: MeetingSegment) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(segment.speakerLabel)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color.accentAmber)
                Text(formatTimer(segment.timestampSeconds))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(Color.inkSecondary)
                Spacer()
                if segment.isBookmarked {
                    Image(systemName: "star.fill")
                        .font(.caption)
                        .foregroundStyle(Color.accentAmber)
                }
            }
            Text(segment.text)
                .font(.subheadline)
                .foregroundStyle(Color.inkPrimary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.surfaceCard)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(segment.isBookmarked ? Color.accentAmber : Color.clear, lineWidth: 1.2)
                )
        )
    }

    private func startMeetingRecording() {
        Task {
            permissionDenied = false
            if !SpeechTranscriptionService.microphonePermissionGranted()
                || !SpeechTranscriptionService.speechPermissionGranted() {
                let granted = await speechService.requestPermissions()
                guard granted else {
                    permissionDenied = true
                    speechService.errorMessage = "Microphone and Speech Recognition permissions are required to record meetings."
                    return
                }
            }
            do {
                AppGroupStore.shared.setNotetakerRecording(true)
                try speechService.startRecording(
                    languageCode: store.settings.languageCode,
                    whisperBoost: store.settings.whisperBoostEnabled,
                    saveAudioFile: !store.settings.zeroDataRetention,
                    maxDurationSeconds: nil,
                    contextualWords: contextualWords,
                    preferOfflineOnly: store.settings.engineMode == .appleOnDevice,
                    onAutoStop: nil
                )
            } catch {
                AppGroupStore.shared.setNotetakerRecording(false)
                speechService.errorMessage = error.localizedDescription
            }
        }
    }

    private func refineSegmentText(_ raw: String) -> String {
        let refined = LocalTextRefiner.refine(
            rawText: raw,
            style: .natural,
            dictionary: store.dictionary,
            snippets: [],
            removeFillers: store.settings.removeFillersEnabled,
            smartFormatting: store.settings.smartFormattingEnabled,
            languageCode: store.settings.languageCode
        )
        return refined.cleanedText.isEmpty ? raw : refined.cleanedText
    }

    private func commitLiveSegment(bookmarked: Bool) {
        let pending = liveUncommittedText
        guard !pending.isEmpty else { return }
        let cleaned = refineSegmentText(pending)
        let segment = MeetingSegment(
            id: UUID(),
            timestampSeconds: speechService.elapsedSeconds,
            speakerLabel: currentSpeaker,
            text: cleaned,
            isBookmarked: bookmarked
        )
        segments.append(segment)
        consumedTranscriptLength = speechService.liveTranscript.count
    }

    private func bookmarkCurrentMoment() {
        VoxFlowHaptics.medium()
        if !liveUncommittedText.isEmpty {
            commitLiveSegment(bookmarked: true)
        } else if !segments.isEmpty {
            segments[segments.count - 1].isBookmarked = true
        } else {
            segments.append(
                MeetingSegment(
                    id: UUID(),
                    timestampSeconds: speechService.elapsedSeconds,
                    speakerLabel: currentSpeaker,
                    text: "Bookmarked moment",
                    isBookmarked: true
                )
            )
        }
    }

    private func finishAndSummarize() {
        isSummarizing = true
        Task {
            let result = await speechService.stopRecording()
            AppGroupStore.shared.setNotetakerRecording(false)

            // Capture any final uncommitted text
            if result.transcript.count > consumedTranscriptLength {
                let start = result.transcript.index(result.transcript.startIndex, offsetBy: consumedTranscriptLength)
                let tail = String(result.transcript[start...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !tail.isEmpty {
                    segments.append(
                        MeetingSegment(
                            id: UUID(),
                            timestampSeconds: result.duration,
                            speakerLabel: currentSpeaker,
                            text: refineSegmentText(tail),
                            isBookmarked: false
                        )
                    )
                }
            } else if segments.isEmpty {
                let fallback = result.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
                if !fallback.isEmpty {
                    segments.append(
                        MeetingSegment(
                            id: UUID(),
                            timestampSeconds: 0,
                            speakerLabel: currentSpeaker,
                            text: refineSegmentText(fallback),
                            isBookmarked: false
                        )
                    )
                }
            }

            let analysis = MeetingIntelligenceEngine.analyze(segments: segments)
            let resolvedTitle = meetingTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Meeting · \(Date().formatted(date: .abbreviated, time: .shortened))"
                : meetingTitle.trimmingCharacters(in: .whitespacesAndNewlines)

            let record = MeetingRecord(
                id: UUID(),
                title: resolvedTitle,
                createdAt: Date(),
                durationSeconds: result.duration,
                segments: segments,
                summary: analysis.summary,
                keyDecisions: analysis.keyDecisions,
                actionItems: analysis.actionItems,
                audioFileName: result.audioFileName
            )

            VoxFlowHaptics.success()
            onFinish(record)
            isSummarizing = false
            dismiss()
        }
    }

    private func formatTimer(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let hours = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }
}

// MARK: - Meeting Detail View (3 Segmented Tabs)

struct MeetingDetailView: View {
    enum DetailTab: String, CaseIterable, Identifiable {
        case summary = "Summary"
        case actionItems = "Action Items"
        case transcript = "Transcript"

        var id: String { rawValue }
    }

    @EnvironmentObject private var store: AppGroupStore

    @State private var meeting: MeetingRecord
    @State private var selectedTab: DetailTab
    @State private var transcriptSearch: String = ""
    @State private var bookmarkedOnly: Bool = false
    @State private var newActionItemText: String = ""

    init(meeting: MeetingRecord, initialTab: DetailTab = .summary) {
        _meeting = State(initialValue: meeting)
        _selectedTab = State(initialValue: initialTab)
    }

    private var filteredSegments: [MeetingSegment] {
        let query = transcriptSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return meeting.segments.filter { segment in
            let matchesBookmark = !bookmarkedOnly || segment.isBookmarked
            let matchesQuery = query.isEmpty
                || segment.text.lowercased().contains(query)
                || segment.speakerLabel.lowercased().contains(query)
            return matchesBookmark && matchesQuery
        }
    }

    private var markdownExport: String {
        var md = "# \(meeting.title)\n"
        md += "Date: \(meeting.createdAt.formatted(date: .long, time: .shortened))\n\n"
        md += "## Summary\n\(meeting.summary)\n\n"
        if !meeting.keyDecisions.isEmpty {
            md += "## Key Decisions\n"
            for d in meeting.keyDecisions { md += "- \(d)\n" }
            md += "\n"
        }
        if !meeting.actionItems.isEmpty {
            md += "## Action Items\n"
            for item in meeting.actionItems {
                let mark = item.isCompleted ? "x" : " "
                let owner = item.owner.map { " (@\($0))" } ?? ""
                md += "- [\(mark)] \(item.text)\(owner)\n"
            }
            md += "\n"
        }
        md += "## Transcript\n"
        for seg in meeting.segments {
            let star = seg.isBookmarked ? " ★" : ""
            md += "- [\(formatTimestamp(seg.timestampSeconds))] **\(seg.speakerLabel)**\(star): \(seg.text)\n"
        }
        return md
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Meeting Section", selection: $selectedTab) {
                ForEach(DetailTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            switch selectedTab {
            case .summary:
                summaryTab
            case .actionItems:
                actionItemsTab
            case .transcript:
                transcriptTab
            }
        }
        .background(Color.canvasBackground.ignoresSafeArea())
        .navigationTitle(meeting.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: markdownExport) {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
    }

    // MARK: - Tab 1: Summary & Decisions

    private var summaryTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Executive Summary", systemImage: "doc.text.magnifyingglass")
                        .font(.headline)
                        .foregroundStyle(Color.inkPrimary)
                    Text(meeting.summary.isEmpty ? "No summary generated." : meeting.summary)
                        .font(.body)
                        .foregroundStyle(Color.inkPrimary)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.surfaceCard)
                )

                VStack(alignment: .leading, spacing: 10) {
                    Label("Key Decisions", systemImage: "checkmark.seal.fill")
                        .font(.headline)
                        .foregroundStyle(Color.inkPrimary)

                    if meeting.keyDecisions.isEmpty {
                        Text("No explicit decisions detected in this meeting.")
                            .font(.subheadline)
                            .foregroundStyle(Color.inkSecondary)
                    } else {
                        ForEach(meeting.keyDecisions, id: \.self) { decision in
                            HStack(alignment: .top, spacing: 10) {
                                Circle()
                                    .fill(Color.accentAmber)
                                    .frame(width: 7, height: 7)
                                    .padding(.top, 6)
                                Text(decision)
                                    .font(.subheadline)
                                    .foregroundStyle(Color.inkPrimary)
                            }
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.surfaceCard)
                )
            }
            .padding(16)
        }
    }

    // MARK: - Tab 2: Action Items

    private var actionItemsTab: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                TextField("Add follow-up action item…", text: $newActionItemText)
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.surfaceCard)
                    )
                Button {
                    let clean = newActionItemText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !clean.isEmpty else { return }
                    meeting.actionItems.append(
                        MeetingActionItem(id: UUID(), text: clean, owner: nil, isCompleted: false)
                    )
                    store.saveMeeting(meeting)
                    newActionItemText = ""
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title2)
                        .foregroundStyle(Color.accentAmber)
                }
                .disabled(newActionItemText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 16)

            if meeting.actionItems.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "checklist")
                        .font(.largeTitle)
                        .foregroundStyle(Color.inkSecondary)
                    Text("No action items yet")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.inkPrimary)
                    Spacer()
                }
            } else {
                List {
                    ForEach($meeting.actionItems) { $item in
                        Button {
                            item.isCompleted.toggle()
                            store.saveMeeting(meeting)
                            VoxFlowHaptics.light()
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(item.isCompleted ? Color.successSage : Color.inkSecondary)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.text)
                                        .font(.subheadline)
                                        .strikethrough(item.isCompleted)
                                        .foregroundStyle(item.isCompleted ? Color.inkSecondary : Color.inkPrimary)

                                    if let owner = item.owner, !owner.isEmpty {
                                        Text("Owner: \(owner)")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(Color.accentAmber)
                                    }
                                }
                                Spacer()
                            }
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.surfaceCard)
                    }
                    .onDelete { offsets in
                        meeting.actionItems.remove(atOffsets: offsets)
                        store.saveMeeting(meeting)
                    }
                }
                .scrollContentBackground(.hidden)
            }
        }
    }

    // MARK: - Tab 3: Transcript

    private var transcriptTab: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(Color.inkSecondary)
                    TextField("Search transcript", text: $transcriptSearch)
                        .textFieldStyle(.plain)
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.surfaceCard)
                )

                Button {
                    withAnimation(VoxFlowTheme.springAnimation) {
                        bookmarkedOnly.toggle()
                    }
                } label: {
                    Image(systemName: bookmarkedOnly ? "star.fill" : "star")
                        .font(.body)
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(bookmarkedOnly ? Color.accentAmber : Color.surfaceCard)
                        )
                        .foregroundStyle(bookmarkedOnly ? .white : Color.inkSecondary)
                }
            }
            .padding(.horizontal, 16)

            if filteredSegments.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Text("No matching transcript segments")
                        .font(.subheadline)
                        .foregroundStyle(Color.inkSecondary)
                    Spacer()
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(filteredSegments) { segment in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(segment.speakerLabel)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(Color.accentAmber)
                                    Text(formatTimestamp(segment.timestampSeconds))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(Color.inkSecondary)
                                    Spacer()
                                    Button {
                                        toggleBookmark(segmentID: segment.id)
                                    } label: {
                                        Image(systemName: segment.isBookmarked ? "star.fill" : "star")
                                            .font(.caption)
                                            .foregroundStyle(segment.isBookmarked ? Color.accentAmber : Color.inkSecondary)
                                    }
                                    .buttonStyle(.plain)
                                }

                                Text(segment.text)
                                    .font(.subheadline)
                                    .foregroundStyle(Color.inkPrimary)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.surfaceCard)
                            )
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 20)
                }
            }
        }
    }

    private func toggleBookmark(segmentID: UUID) {
        guard let index = meeting.segments.firstIndex(where: { $0.id == segmentID }) else { return }
        meeting.segments[index].isBookmarked.toggle()
        store.saveMeeting(meeting)
        VoxFlowHaptics.light()
    }

    private func formatTimestamp(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}

// MARK: - Ask Meetings Sheet

private struct AskMeetingsSheet: View {
    @Environment(\.dismiss) private var dismiss

    let meetings: [MeetingRecord]
    let onSelectMeeting: (UUID) -> Void

    @State private var question: String = ""
    @State private var answerText: String = ""
    @State private var citations: [(meetingTitle: String, timestamp: Double, excerpt: String)] = []
    @State private var hasSearched: Bool = false

    private let starterPrompts = [
        "What decisions did we make?",
        "What are my open action items?",
        "What deadlines were mentioned?"
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                HStack(spacing: 8) {
                    TextField("Ask across all \(meetings.count) meetings…", text: $question)
                        .submitLabel(.search)
                        .onSubmit { runQuery() }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.surfaceCard)
                        )

                    Button {
                        runQuery()
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title)
                            .foregroundStyle(Color.accentAmber)
                    }
                    .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if !hasSearched {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("TRY ASKING")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Color.inkSecondary)

                        ForEach(starterPrompts, id: \.self) { prompt in
                            Button {
                                question = prompt
                                runQuery()
                            } label: {
                                HStack {
                                    Text(prompt)
                                        .font(.subheadline)
                                        .foregroundStyle(Color.inkPrimary)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(Color.inkSecondary)
                                }
                                .padding(12)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(Color.surfaceCard)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if hasSearched {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            VStack(alignment: .leading, spacing: 8) {
                                Label("Local AI Answer", systemImage: "sparkles")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Color.accentAmber)

                                Text(answerText)
                                    .font(.body)
                                    .foregroundStyle(Color.inkPrimary)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Color.surfaceCard)
                            )

                            if !citations.isEmpty {
                                Text("CITED EXCERPTS")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(Color.inkSecondary)

                                ForEach(Array(citations.enumerated()), id: \.offset) { _, citation in
                                    Button {
                                        if let match = meetings.first(where: { $0.title == citation.meetingTitle }) {
                                            onSelectMeeting(match.id)
                                        }
                                    } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            HStack {
                                                Text(citation.meetingTitle)
                                                    .font(.caption.weight(.bold))
                                                    .foregroundStyle(Color.accentAmber)
                                                Spacer()
                                                Text(formatTimestamp(citation.timestamp))
                                                    .font(.caption2.monospacedDigit())
                                                    .foregroundStyle(Color.inkSecondary)
                                            }
                                            Text("“\(citation.excerpt)”")
                                                .font(.caption)
                                                .foregroundStyle(Color.inkPrimary)
                                                .multilineTextAlignment(.leading)
                                        }
                                        .padding(12)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .fill(Color.surfaceCard)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(16)
            .background(Color.canvasBackground.ignoresSafeArea())
            .navigationTitle("Ask Meetings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func runQuery() {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let result = MeetingIntelligenceEngine.answerQuestion(trimmed, meetings: meetings)
        answerText = result.answer
        citations = result.citations
        hasSearched = true
    }

    private func formatTimestamp(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}
