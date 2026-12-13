import SwiftUI
import UIKit

struct LibraryView: View {
    enum LibrarySection: String, CaseIterable, Identifiable {
        case dictionary = "Keywords"
        case snippets = "Snippets"
        case styles = "Styles"

        var id: String { rawValue }
    }

    @EnvironmentObject private var store: AppGroupStore

    @State private var selectedSection: LibrarySection = .dictionary
    @State private var searchText: String = ""
    @State private var showAddDictionarySheet: Bool = false
    @State private var showAddSnippetSheet: Bool = false
    @State private var editingSnippet: VoiceSnippet?
    @State private var copiedBannerMessage: String?

    @State private var sampleSpokenInput: String =
        "um hey team so basically I wanted to share the Q4 roadmap update, actually make that Q1 roadmap, first we ship the voice keyboard, second we launch meeting summaries, and third we open source everything"

    private var filteredDictionary: [DictionaryEntry] {
        guard !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return store.dictionary
        }
        let query = searchText.lowercased()
        return store.dictionary.filter { entry in
            entry.term.lowercased().contains(query)
                || entry.category.lowercased().contains(query)
                || entry.spokenAliases.contains(where: { $0.lowercased().contains(query) })
        }
    }

    private var filteredSnippets: [VoiceSnippet] {
        guard !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return store.snippets
        }
        let query = searchText.lowercased()
        return store.snippets.filter { snippet in
            snippet.triggerPhrase.lowercased().contains(query)
                || snippet.expansionText.lowercased().contains(query)
                || snippet.category.lowercased().contains(query)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                Color.canvasBackground
                    .ignoresSafeArea()

                VStack(spacing: 12) {
                    Picker("Library Section", selection: $selectedSection) {
                        ForEach(LibrarySection.allCases) { section in
                            Text(section.rawValue).tag(section)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)

                    Group {
                        switch selectedSection {
                        case .dictionary:
                            dictionaryContent
                        case .snippets:
                            snippetsContent
                        case .styles:
                            stylesContent
                        }
                    }
                    .animation(VoxFlowTheme.springAnimation, value: selectedSection)
                }

                if let banner = copiedBannerMessage {
                    Text(banner)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.inkPrimary))
                        .padding(.bottom, 16)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .navigationTitle("Library")
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .automatic),
                prompt: selectedSection == .dictionary ? "Search keywords or aliases" : "Search snippets"
            )
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if selectedSection == .dictionary {
                        Button {
                            showAddDictionarySheet = true
                        } label: {
                            Label("Add Keyword", systemImage: "plus.circle.fill")
                                .font(.title3)
                                .foregroundStyle(Color.accentAmber)
                        }
                    } else if selectedSection == .snippets {
                        Button {
                            showAddSnippetSheet = true
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.title3)
                                .foregroundStyle(Color.accentAmber)
                        }
                    }
                }
            }
            .sheet(isPresented: $showAddDictionarySheet) {
                AddKeywordSheet(initialMode: .keyword)
            }
            .sheet(isPresented: $showAddSnippetSheet) {
                SnippetEditorSheet(existing: nil) { snippet in
                    store.addSnippet(snippet)
                }
            }
            .sheet(item: $editingSnippet) { snippet in
                SnippetEditorSheet(existing: snippet) { updated in
                    store.updateSnippet(updated)
                }
            }
        }
    }

    // MARK: - Dictionary Tab

    private var dictionaryContent: some View {
        Group {
            if filteredDictionary.isEmpty {
                emptyStateCard(
                    icon: "character.book.closed.fill",
                    title: "Custom Keywords & Dictionary",
                    subtitle: "Add Gujlish, Hinglish, names, and spoken aliases so VoxFlow writes your exact words every time.",
                    buttonTitle: "Add Keyword"
                ) {
                    showAddDictionarySheet = true
                }
            } else {
                List {
                    ForEach(filteredDictionary) { entry in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(entry.term)
                                    .font(.headline)
                                    .foregroundStyle(Color.inkPrimary)
                                Spacer()
                                Text(entry.category)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Color.accentAmber)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(
                                        Capsule().fill(Color.accentAmber.opacity(0.14))
                                    )
                            }

                            if !entry.spokenAliases.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 6) {
                                        ForEach(entry.spokenAliases, id: \.self) { alias in
                                            Text("“\(alias)”")
                                                .font(.caption)
                                                .foregroundStyle(Color.inkSecondary)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 3)
                                                .background(
                                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                        .fill(Color.surfaceElevated)
                                                )
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 6)
                        .listRowBackground(Color.surfaceCard)
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            store.deleteDictionaryEntry(id: filteredDictionary[index].id)
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
        }
    }

    // MARK: - Snippets Tab

    private var snippetsContent: some View {
        Group {
            if filteredSnippets.isEmpty {
                emptyStateCard(
                    icon: "text.badge.plus",
                    title: "Voice Snippets",
                    subtitle: "Say a short trigger phrase like \"my calendar link\" or \"intro blurb\" and VoxFlow expands it into your full text.",
                    buttonTitle: "Create Snippet"
                ) {
                    showAddSnippetSheet = true
                }
            } else {
                List {
                    ForEach(filteredSnippets) { snippet in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label(snippet.triggerPhrase, systemImage: "bolt.fill")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(Color.accentAmber)

                                Spacer()

                                Text("\(snippet.usageCount) uses")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(Color.inkSecondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(Color.surfaceElevated))
                            }

                            Text(snippet.expansionText)
                                .font(.subheadline)
                                .foregroundStyle(Color.inkPrimary)
                                .lineLimit(3)

                            HStack(spacing: 16) {
                                Button {
                                    UIPasteboard.general.string = snippet.expansionText
                                    store.incrementSnippetUsage(id: snippet.id)
                                    showToast("Copied snippet")
                                } label: {
                                    Label("Copy", systemImage: "doc.on.doc")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Color.inkSecondary)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    editingSnippet = snippet
                                } label: {
                                    Label("Edit", systemImage: "pencil")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Color.inkSecondary)
                                }
                                .buttonStyle(.plain)

                                Spacer()

                                Text(snippet.category)
                                    .font(.caption2)
                                    .foregroundStyle(Color.inkSecondary)
                            }
                        }
                        .padding(.vertical, 6)
                        .listRowBackground(Color.surfaceCard)
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            store.deleteSnippet(id: filteredSnippets[index].id)
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
        }
    }

    // MARK: - Styles Tab

    private var stylesContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Default Writing Style")
                        .font(.headline)
                        .foregroundStyle(Color.inkPrimary)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        ForEach(WritingStylePreset.allCases) { preset in
                            let isSelected = store.settings.defaultStyle == preset
                            Button {
                                var updated = store.settings
                                updated.defaultStyle = preset
                                store.saveSettings(updated)
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Image(systemName: preset.iconName)
                                            .font(.title3)
                                            .foregroundStyle(isSelected ? Color.accentAmber : Color.inkSecondary)
                                        Spacer()
                                        if isSelected {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundStyle(Color.accentAmber)
                                        }
                                    }

                                    Text(preset.displayName)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(Color.inkPrimary)

                                    Text(preset.description)
                                        .font(.caption)
                                        .foregroundStyle(Color.inkSecondary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                }
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(Color.surfaceCard)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                .stroke(isSelected ? Color.accentAmber : Color.clear, lineWidth: 2)
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Live Before / After Preview
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("Live Style Preview", systemImage: "wand.and.stars")
                            .font(.headline)
                            .foregroundStyle(Color.inkPrimary)
                        Spacer()
                        Text(store.settings.defaultStyle.displayName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.accentAmber)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.accentAmber.opacity(0.14)))
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("SPOKEN INPUT (EDITABLE)")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Color.inkSecondary)
                            Spacer()
                            HStack(spacing: 6) {
                                Button("English") {
                                    sampleSpokenInput = "um hey team so basically I wanted to share the Q4 roadmap update, actually make that Q1 roadmap, first we ship the voice keyboard, second we launch meeting summaries"
                                }
                                Button("Hinglish") {
                                    sampleSpokenInput = "um bhai आज शाम 5 baje nahi 6 baje office mein meeting hai nayi line bullet update slides bullet send report"
                                }
                                Button("Gujlish") {
                                    sampleSpokenInput = "hmm કેમ છો ભાઈ આજે સાંજે 5 vagye na wait 6 vagye meeting છે navi line file mokaljo"
                                }
                            }
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.accentAmber)
                        }

                        TextEditor(text: $sampleSpokenInput)
                            .font(.subheadline)
                            .frame(minHeight: 74)
                            .scrollContentBackground(.hidden)
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color.surfaceElevated)
                            )
                            .foregroundStyle(Color.inkPrimary)
                    }

                    let previewLanguage = IndicRomanizer.containsIndicScript(sampleSpokenInput)
                        ? (sampleSpokenInput.unicodeScalars.contains { (0x0A80...0x0AFF).contains($0.value) }
                            ? LanguageOption.gujlishCode
                            : LanguageOption.hinglishCode)
                        : store.settings.languageCode

                    let previewResult = LocalTextRefiner.refine(
                        rawText: sampleSpokenInput,
                        style: store.settings.defaultStyle,
                        dictionary: store.dictionary,
                        snippets: store.snippets,
                        removeFillers: store.settings.removeFillersEnabled,
                        smartFormatting: store.settings.smartFormattingEnabled,
                        languageCode: previewLanguage
                    )

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("AI-CLEANED OUTPUT")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Color.successSage)
                            Spacer()
                            Button {
                                UIPasteboard.general.string = previewResult.cleanedText
                                showToast("Copied preview")
                            } label: {
                                Label("Copy", systemImage: "doc.on.doc")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.accentAmber)
                            }
                        }

                        Text(previewResult.cleanedText.isEmpty ? "Start typing above to preview..." : previewResult.cleanedText)
                            .font(.subheadline)
                            .foregroundStyle(Color.inkPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color.canvasBackground)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .stroke(Color.successSage.opacity(0.35), lineWidth: 1)
                                    )
                            )
                    }
                }
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.surfaceCard)
                )
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
    }

    // MARK: - Helpers

    private func emptyStateCard(
        icon: String,
        title: String,
        subtitle: String,
        buttonTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: icon)
                .font(.system(size: 40))
                .foregroundStyle(Color.accentAmber)

            Text(title)
                .font(.title3.weight(.bold))
                .foregroundStyle(Color.inkPrimary)

            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(Color.inkSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)

            Button(action: action) {
                Label(buttonTitle, systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(Color.accentAmber))
                    .foregroundStyle(.white)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private func showToast(_ message: String) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(VoxFlowTheme.springAnimation) {
            copiedBannerMessage = message
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            withAnimation {
                if copiedBannerMessage == message {
                    copiedBannerMessage = nil
                }
            }
        }
    }
}

// MARK: - Unified Add Keyword & Voice Trigger Sheet

struct AddKeywordSheet: View {
    enum Mode: String, CaseIterable, Identifiable {
        case keyword = "Word / Alias"
        case snippet = "Voice Trigger"

        var id: String { rawValue }
    }

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppGroupStore

    @State private var mode: Mode
    @State private var term: String = ""
    @State private var aliasesText: String = ""
    @State private var expansionText: String = ""
    @State private var category: String = "Gujlish"

    private let categories = ["Gujlish", "Hinglish", "Names", "Work", "Tech", "Personal", "Other"]

    init(initialMode: Mode = .keyword) {
        _mode = State(initialValue: initialMode)
    }

    private var canSave: Bool {
        let primary = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !primary.isEmpty else { return false }
        if mode == .snippet {
            return !expansionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return true
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $mode) {
                        ForEach(Mode.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if mode == .keyword {
                    Section {
                        TextField("e.g. Kem cho, Dhruv, WhatsApp, bhai", text: $term)
                    } header: {
                        Text("Target Word or Keyword")
                    } footer: {
                        Text("Exact spelling VoxFlow should output whenever you say this word or any alias below.")
                    }

                    Section {
                        TextField("e.g. came show, ધ્રુવ, watsapp", text: $aliasesText)
                    } header: {
                        Text("Spoken Aliases (Comma-Separated)")
                    } footer: {
                        Text("Optional misheard variants in English, Gujarati, or Hindi that auto-convert to your keyword.")
                    }
                } else {
                    Section {
                        TextField("e.g. my address, aavu chu, daily update", text: $term)
                    } header: {
                        Text("Voice Keyword Trigger")
                    } footer: {
                        Text("Say this keyword phrase during dictation to automatically expand the full text below.")
                    }

                    Section("Expanded Output Text") {
                        TextEditor(text: $expansionText)
                            .frame(minHeight: 110)
                    }
                }

                Section("Category") {
                    Picker("Category", selection: $category) {
                        ForEach(categories, id: \.self) { item in
                            Text(item).tag(item)
                        }
                    }
                    .pickerStyle(.menu)
                }
            }
            .navigationTitle("Add New Keyword")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveKeyword()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSave)
                }
            }
        }
    }

    private func saveKeyword() {
        let cleanedPrimary = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedPrimary.isEmpty else { return }

        if mode == .keyword {
            let aliases = aliasesText
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let entry = DictionaryEntry(
                id: UUID(),
                term: cleanedPrimary,
                spokenAliases: aliases,
                category: category,
                createdAt: Date()
            )
            store.addDictionaryEntry(entry)
        } else {
            let snippet = VoiceSnippet(
                id: UUID(),
                triggerPhrase: cleanedPrimary,
                expansionText: expansionText.trimmingCharacters(in: .whitespacesAndNewlines),
                category: category,
                usageCount: 0,
                createdAt: Date()
            )
            store.addSnippet(snippet)
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

// MARK: - Snippet Editor Sheet

private struct SnippetEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let existing: VoiceSnippet?
    let onSave: (VoiceSnippet) -> Void

    @State private var triggerPhrase: String = ""
    @State private var expansionText: String = ""
    @State private var category: String = "General"

    private let categories = ["General", "Email", "Links", "Scheduling", "Code", "Personal"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("e.g. my calendar link", text: $triggerPhrase)
                } header: {
                    Text("Voice Trigger Phrase")
                } footer: {
                    Text("When you speak this phrase during dictation, VoxFlow expands it automatically.")
                }

                Section("Expanded Text") {
                    TextEditor(text: $expansionText)
                        .frame(minHeight: 120)
                }

                Section("Category") {
                    Picker("Category", selection: $category) {
                        ForEach(categories, id: \.self) { item in
                            Text(item).tag(item)
                        }
                    }
                    .pickerStyle(.menu)
                }
            }
            .navigationTitle(existing == nil ? "New Voice Snippet" : "Edit Snippet")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if let existing {
                    triggerPhrase = existing.triggerPhrase
                    expansionText = existing.expansionText
                    category = existing.category
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let snippet = VoiceSnippet(
                            id: existing?.id ?? UUID(),
                            triggerPhrase: triggerPhrase.trimmingCharacters(in: .whitespacesAndNewlines),
                            expansionText: expansionText.trimmingCharacters(in: .whitespacesAndNewlines),
                            category: category,
                            usageCount: existing?.usageCount ?? 0,
                            createdAt: existing?.createdAt ?? Date()
                        )
                        onSave(snippet)
                        dismiss()
                    }
                    .disabled(
                        triggerPhrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || expansionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                }
            }
        }
    }
}
