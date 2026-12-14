import SwiftUI
import UIKit

struct QuickNotesView: View {
    @EnvironmentObject private var store: AppGroupStore
    @EnvironmentObject private var navState: AppNavigationState

    @State private var searchText: String = ""
    @State private var selectedTagFilter: String?
    @State private var selectedNote: VoiceNote?
    @State private var toastMessage: String?

    private var allTags: [String] {
        let tags = Set(store.notes.flatMap(\.tags))
        return tags.sorted()
    }

    private var sortedAndFilteredNotes: [VoiceNote] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = store.notes.filter { note in
            let matchesQuery = query.isEmpty
                || note.title.lowercased().contains(query)
                || note.body.lowercased().contains(query)
                || note.tags.contains(where: { $0.lowercased().contains(query) })
            let matchesTag = selectedTagFilter == nil || note.tags.contains(selectedTagFilter!)
            return matchesQuery && matchesTag
        }
        return filtered.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned {
                return lhs.isPinned && !rhs.isPinned
            }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                Color.canvasBackground
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    if !allTags.isEmpty {
                        tagFilterBar
                    }

                    if sortedAndFilteredNotes.isEmpty {
                        emptyNotesView
                    } else {
                        ScrollView {
                            LazyVGrid(
                                columns: [GridItem(.adaptive(minimum: 165), spacing: 12)],
                                spacing: 12
                            ) {
                                ForEach(sortedAndFilteredNotes) { note in
                                    noteCard(note)
                                }
                            }
                            .padding(16)
                        }
                    }
                }

                if let toastMessage {
                    Text(toastMessage)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.canvasBackground)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.inkPrimary))
                        .padding(.bottom, 16)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .navigationTitle("Quick Notes")
            .searchable(text: $searchText, prompt: "Search voice notes or tags")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        navState.showQuickNoteSheet = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.body.weight(.medium))
                            .foregroundStyle(Color.inkPrimary)
                    }
                    .accessibilityLabel("New voice note")
                }
            }
            .sheet(isPresented: $navState.showQuickNoteSheet) {
                QuickNoteCaptureSheet { note in
                    store.saveNote(note)
                    showToast("Saved note")
                }
            }
            .sheet(item: $selectedNote) { note in
                VoiceNoteDetailSheet(note: note) { updated in
                    store.saveNote(updated)
                } onDelete: { id in
                    store.deleteNote(id: id)
                }
            }
        }
    }

    // MARK: - Tag Filter Bar

    private var tagFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip(title: "All", isSelected: selectedTagFilter == nil) {
                    selectedTagFilter = nil
                }
                ForEach(allTags, id: \.self) { tag in
                    filterChip(title: tag, isSelected: selectedTagFilter == tag) {
                        selectedTagFilter = (selectedTagFilter == tag) ? nil : tag
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    private func filterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    Capsule().fill(isSelected ? Color.inkPrimary : Color.surfaceCard)
                )
                .overlay(
                    Capsule()
                        .strokeBorder(Color.inkSecondary.opacity(isSelected ? 0 : 0.14), lineWidth: 0.75)
                )
                .foregroundStyle(isSelected ? Color.canvasBackground : Color.inkSecondary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Note Card

    private func noteCard(_ note: VoiceNote) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 6) {
                Text(note.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.inkPrimary)
                    .lineLimit(2)
                Spacer(minLength: 4)
                Button {
                    togglePin(note)
                } label: {
                    Image(systemName: note.isPinned ? "pin.fill" : "pin")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(note.isPinned ? Color.inkPrimary : Color.inkSecondary)
                }
                .buttonStyle(.plain)
            }

            Text(note.body)
                .font(.caption)
                .foregroundStyle(Color.inkSecondary)
                .lineLimit(4)
                .frame(maxWidth: .infinity, alignment: .leading)

            if !note.tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(note.tags, id: \.self) { tag in
                            Text("#\(tag)")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(Color.inkSecondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(Color.surfaceElevated)
                                )
                        }
                    }
                }
            }

            Spacer(minLength: 0)

            HStack {
                Text(note.updatedAt, style: .date)
                    .font(.caption2)
                    .foregroundStyle(Color.inkSecondary)

                Spacer()

                Button {
                    UIPasteboard.general.string = markdownExport(for: note)
                    showToast("Copied note")
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.caption)
                        .foregroundStyle(Color.inkSecondary)
                }
                .buttonStyle(.plain)

                ShareLink(item: markdownExport(for: note)) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.caption)
                        .foregroundStyle(Color.inkSecondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(minHeight: 155, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.surfaceCard)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    note.isPinned ? Color.inkPrimary.opacity(0.35) : Color.inkSecondary.opacity(0.10),
                    lineWidth: note.isPinned ? 1.0 : 0.75
                )
        )
        .onTapGesture {
            selectedNote = note
        }
        .contextMenu {
            Button {
                togglePin(note)
            } label: {
                Label(note.isPinned ? "Unpin" : "Pin to Top", systemImage: note.isPinned ? "pin.slash" : "pin")
            }
            Button {
                UIPasteboard.general.string = markdownExport(for: note)
                showToast("Copied note")
            } label: {
                Label("Copy Markdown", systemImage: "doc.on.doc")
            }
            Button(role: .destructive) {
                store.deleteNote(id: note.id)
            } label: {
                Label("Delete Note", systemImage: "trash")
            }
        }
    }

    // MARK: - Empty State

    private var emptyNotesView: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "note.text")
                .font(.system(size: 36, weight: .medium))
                .foregroundStyle(Color.inkSecondary)

            Text("Quick Voice Notes")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Color.inkPrimary)

            Text("Capture ideas hands-free. VoxFlow cleans your speech, writes a title, and formats it in Markdown.")
                .font(.subheadline)
                .foregroundStyle(Color.inkSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)

            Button {
                navState.showQuickNoteSheet = true
            } label: {
                Label("Record Voice Note", systemImage: "mic.fill")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 22)
                    .padding(.vertical, 13)
                    .background(Capsule().fill(Color.inkPrimary))
                    .foregroundStyle(Color.canvasBackground)
            }
            .buttonStyle(.plain)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Helpers

    private func togglePin(_ note: VoiceNote) {
        var updated = note
        updated.isPinned.toggle()
        updated.updatedAt = Date()
        withAnimation(VoxFlowTheme.springAnimation) {
            store.saveNote(updated)
        }
        VoxFlowHaptics.light()
    }

    private func markdownExport(for note: VoiceNote) -> String {
        var md = "# \(note.title)\n\n\(note.body)"
        if !note.tags.isEmpty {
            md += "\n\nTags: " + note.tags.map { "#\($0)" }.joined(separator: " ")
        }
        return md
    }

    private func showToast(_ message: String) {
        VoxFlowHaptics.light()
        withAnimation(VoxFlowTheme.springAnimation) {
            toastMessage = message
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            withAnimation {
                if toastMessage == message {
                    toastMessage = nil
                }
            }
        }
    }
}

// MARK: - Quick Note Capture Sheet

private struct QuickNoteCaptureSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppGroupStore

    let onSave: (VoiceNote) -> Void

    @StateObject private var speechService = SpeechTranscriptionService()
    @State private var noteTitle: String = ""
    @State private var noteBody: String = ""
    @State private var selectedTags: [String] = []
    @State private var customTagInput: String = ""
    @State private var recordedDuration: Double = 0
    @State private var permissionDenied: Bool = false

    private let suggestedTags = ["Idea", "Todo", "Work", "Personal", "Follow-up", "Journal"]

    private var contextualWords: [String] {
        store.dictionary.map(\.term) + store.dictionary.flatMap(\.spokenAliases)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(spacing: 14) {
                        QuickLanguagePillBar(
                            selectedLanguageCode: store.settings.languageCode,
                            compact: true
                        ) { option in
                            var updated = store.settings
                            updated.languageCode = option.id
                            store.saveSettings(updated)
                            VoxFlowHaptics.light()
                        }

                        HStack(spacing: 14) {
                            VoiceStudioOrbButton(
                                isRecording: speechService.isRecording,
                                isProcessing: speechService.isProcessing,
                                audioLevel: speechService.audioLevel,
                                size: 66
                            ) {
                                toggleRecording()
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text(
                                    speechService.isRecording
                                        ? "Listening…"
                                        : (speechService.isProcessing ? "Polishing note…" : "Tap to dictate your note")
                                )
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Color.inkPrimary)

                                LiveWaveformView(
                                    samples: speechService.waveformSamples,
                                    isRecording: speechService.isRecording,
                                    barCount: 22,
                                    maxHeight: 26
                                )
                                .frame(height: 26)
                            }
                            Spacer(minLength: 0)
                        }

                        if speechService.isRecording && !speechService.liveTranscript.isEmpty {
                            Text(speechService.liveTranscript)
                                .font(.caption)
                                .foregroundStyle(Color.inkSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        if let error = speechService.errorMessage, !error.isEmpty {
                            HStack(spacing: 8) {
                                Text(error)
                                    .font(.caption)
                                    .foregroundStyle(Color.recordingCoral)
                                Spacer()
                                if permissionDenied {
                                    Button("Settings") {
                                        if let url = URL(string: UIApplication.openSettingsURLString) {
                                            UIApplication.shared.open(url)
                                        }
                                    }
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.inkPrimary)
                                }
                            }
                        }
                    }
                    .padding(16)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.surfaceCard)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.inkSecondary.opacity(0.10), lineWidth: 0.75)
                    )

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Title")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.inkSecondary)
                        TextField("Auto-generated from first sentence", text: $noteTitle)
                            .padding(12)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.surfaceCard)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.inkSecondary.opacity(0.10), lineWidth: 0.75)
                            )
                            .foregroundStyle(Color.inkPrimary)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Note")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.inkSecondary)
                        TextEditor(text: $noteBody)
                            .frame(minHeight: 150)
                            .scrollContentBackground(.hidden)
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.surfaceCard)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.inkSecondary.opacity(0.10), lineWidth: 0.75)
                            )
                            .foregroundStyle(Color.inkPrimary)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Tags")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.inkSecondary)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(suggestedTags, id: \.self) { tag in
                                    let isSelected = selectedTags.contains(tag)
                                    Button {
                                        if isSelected {
                                            selectedTags.removeAll { $0 == tag }
                                        } else {
                                            selectedTags.append(tag)
                                        }
                                    } label: {
                                        Text("#\(tag)")
                                            .font(.caption.weight(.medium))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(
                                                Capsule().fill(isSelected ? Color.inkPrimary : Color.surfaceCard)
                                            )
                                            .overlay(
                                                Capsule()
                                                    .strokeBorder(Color.inkSecondary.opacity(isSelected ? 0 : 0.12), lineWidth: 0.75)
                                            )
                                            .foregroundStyle(isSelected ? Color.canvasBackground : Color.inkSecondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        HStack {
                            TextField("Add custom tag", text: $customTagInput)
                                .textFieldStyle(.plain)
                                .padding(10)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color.surfaceCard)
                                )
                            Button("Add") {
                                let clean = customTagInput.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !clean.isEmpty && !selectedTags.contains(clean) {
                                    selectedTags.append(clean)
                                }
                                customTagInput = ""
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.inkPrimary)
                        }
                    }
                }
                .padding(16)
            }
            .background(Color.canvasBackground.ignoresSafeArea())
            .navigationTitle("New Voice Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        speechService.cancelRecording()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let bodyTrimmed = noteBody.trimmingCharacters(in: .whitespacesAndNewlines)
                        let finalTitle = noteTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? autoTitle(from: bodyTrimmed)
                            : noteTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        let now = Date()
                        let note = VoiceNote(
                            id: UUID(),
                            title: finalTitle,
                            body: bodyTrimmed,
                            tags: selectedTags,
                            isPinned: false,
                            durationSeconds: recordedDuration,
                            createdAt: now,
                            updatedAt: now
                        )
                        onSave(note)
                        dismiss()
                    }
                    .disabled(noteBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onDisappear {
                if speechService.isRecording {
                    speechService.cancelRecording()
                }
            }
        }
    }

    private func toggleRecording() {
        if speechService.isRecording {
            Task {
                let result = await speechService.stopRecording()
                recordedDuration += result.duration
                let trimmed = result.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }

                let refined = LocalTextRefiner.refine(
                    rawText: trimmed,
                    style: store.settings.defaultStyle,
                    dictionary: store.dictionary,
                    snippets: store.snippets,
                    removeFillers: store.settings.removeFillersEnabled,
                    smartFormatting: store.settings.smartFormattingEnabled,
                    languageCode: store.settings.languageCode
                )
                let finalCleaned = await OptionalLLMRefiner.refineIfEnabled(
                    text: refined.cleanedText,
                    style: store.settings.defaultStyle,
                    settings: store.settings
                )

                if noteBody.isEmpty {
                    noteBody = finalCleaned
                } else {
                    noteBody += "\n\n" + finalCleaned
                }

                if noteTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    noteTitle = autoTitle(from: noteBody)
                }
                VoxFlowHaptics.success()
            }
        } else {
            Task {
                permissionDenied = false
                if !SpeechTranscriptionService.microphonePermissionGranted()
                    || !SpeechTranscriptionService.speechPermissionGranted() {
                    let granted = await speechService.requestPermissions()
                    guard granted else {
                        permissionDenied = true
                        speechService.errorMessage = "Enable Microphone & Speech permissions in Settings to record voice notes."
                        return
                    }
                }
                do {
                    try speechService.startRecording(
                        languageCode: store.settings.languageCode,
                        whisperBoost: store.settings.whisperBoostEnabled,
                        saveAudioFile: false,
                        maxDurationSeconds: 180,
                        contextualWords: contextualWords,
                        preferOfflineOnly: store.settings.engineMode == .appleOnDevice,
                        onAutoStop: nil
                    )
                } catch {
                    speechService.errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func autoTitle(from text: String) -> String {
        let firstSentence = text
            .components(separatedBy: CharacterSet(charactersIn: ".!?\n"))
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if firstSentence.isEmpty { return "Voice Note" }
        if firstSentence.count <= 48 { return firstSentence }
        return String(firstSentence.prefix(45)).trimmingCharacters(in: .whitespaces) + "..."
    }
}

// MARK: - Voice Note Detail & Editor Sheet

private struct VoiceNoteDetailSheet: View {
    @Environment(\.dismiss) private var dismiss

    @State private var note: VoiceNote
    @State private var newTag: String = ""
    let onSave: (VoiceNote) -> Void
    let onDelete: (UUID) -> Void

    init(note: VoiceNote, onSave: @escaping (VoiceNote) -> Void, onDelete: @escaping (UUID) -> Void) {
        _note = State(initialValue: note)
        self.onSave = onSave
        self.onDelete = onDelete
    }

    private var markdownString: String {
        var md = "# \(note.title)\n\n\(note.body)"
        if !note.tags.isEmpty {
            md += "\n\nTags: " + note.tags.map { "#\($0)" }.joined(separator: " ")
        }
        return md
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Title") {
                    TextField("Note title", text: $note.title)
                }

                Section("Content") {
                    TextEditor(text: $note.body)
                        .frame(minHeight: 200)
                }

                Section("Tags") {
                    if !note.tags.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(note.tags, id: \.self) { tag in
                                    HStack(spacing: 4) {
                                        Text("#\(tag)")
                                            .font(.caption.weight(.medium))
                                        Button {
                                            note.tags.removeAll { $0 == tag }
                                        } label: {
                                            Image(systemName: "xmark.circle.fill")
                                                .font(.caption2)
                                        }
                                    }
                                    .foregroundStyle(Color.inkPrimary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(Color.surfaceElevated))
                                }
                            }
                        }
                    }

                    HStack {
                        TextField("Add tag", text: $newTag)
                        Button("Add") {
                            let clean = newTag.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !clean.isEmpty && !note.tags.contains(clean) {
                                note.tags.append(clean)
                            }
                            newTag = ""
                        }
                        .disabled(newTag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                Section {
                    Toggle("Pin to Top", isOn: $note.isPinned)
                        .tint(Color.inkPrimary)

                    Button {
                        UIPasteboard.general.string = markdownString
                        VoxFlowHaptics.light()
                    } label: {
                        Label("Copy Markdown", systemImage: "doc.on.doc")
                    }

                    ShareLink(item: markdownString) {
                        Label("Export Markdown", systemImage: "square.and.arrow.up")
                    }

                    Button(role: .destructive) {
                        onDelete(note.id)
                        dismiss()
                    } label: {
                        Label("Delete Note", systemImage: "trash")
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Edit Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        note.updatedAt = Date()
                        onSave(note)
                        dismiss()
                    }
                }
            }
        }
    }
}
