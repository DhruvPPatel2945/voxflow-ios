import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var store: AppGroupStore
    @EnvironmentObject private var daemon: BackgroundDictationDaemon

    @State private var showLLMConfig: Bool = false
    @State private var showClearHistoryConfirm: Bool = false
    @State private var showImportPicker: Bool = false
    @State private var statusAlertTitle: String = ""
    @State private var statusAlertMessage: String = ""
    @State private var showStatusAlert: Bool = false

    private var backupExportURL: URL? {
        guard let data = store.exportBackupJSON() else { return nil }
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("VoxFlow-Backup.json")
        do {
            try data.write(to: fileURL, options: .atomic)
            return fileURL
        } catch {
            return nil
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                // MARK: - Flow Background Audio Session
                Section {
                    HStack {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(daemon.isSessionWarm ? Color.successSage : Color.inkSecondary.opacity(0.4))
                                .frame(width: 8, height: 8)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Flow Keyboard Audio Session")
                                    .foregroundStyle(Color.inkPrimary)
                                Text(daemon.isSessionWarm ? "Active in background for instant keyboard dictation." : "Start once to enable error-free keyboard dictation in any app.")
                                    .font(.caption)
                                    .foregroundStyle(Color.inkSecondary)
                            }
                        }
                        Spacer()
                        Button(daemon.isSessionWarm ? "Stop" : "Start") {
                            if daemon.isSessionWarm {
                                daemon.stopSession()
                            } else {
                                Task {
                                    _ = await daemon.warmUpSession()
                                }
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(daemon.isSessionWarm ? Color.inkPrimary : Color.canvasBackground)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule().fill(daemon.isSessionWarm ? Color.surfaceElevated : Color.inkPrimary)
                        )
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("Keyboard Engine")
                }

                // MARK: - Speech & Language
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Quick Language Mode")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.inkSecondary)

                        QuickLanguagePillBar(
                            selectedLanguageCode: store.settings.languageCode,
                            compact: false
                        ) { option in
                            var updated = store.settings
                            updated.languageCode = option.id
                            store.saveSettings(updated)
                            VoxFlowHaptics.light()
                        }
                    }
                    .padding(.vertical, 4)

                    Picker("All Languages", selection: binding(\.languageCode)) {
                        ForEach(LanguageOption.supportedLanguages) { lang in
                            Text(lang.name).tag(lang.id)
                        }
                    }

                    Picker("Speech Engine", selection: binding(\.engineMode)) {
                        ForEach(TranscriptionEngineMode.allCases) { mode in
                            VStack(alignment: .leading) {
                                Text(mode == .hybridAuto ? "\(mode.displayName) (Recommended)" : mode.displayName)
                                Text(mode.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(Color.inkSecondary)
                            }
                            .tag(mode)
                        }
                    }

                    Toggle(isOn: binding(\.whisperBoostEnabled)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Quiet Speech Boost")
                            Text("Amplifies soft or whispered speech for low-volume environments.")
                                .font(.caption)
                                .foregroundStyle(Color.inkSecondary)
                        }
                    }
                } header: {
                    Text("Speech & Language")
                } footer: {
                    Text("Hybrid Auto uses Apple Speech streaming with smart English, Hinglish, and Gujlish polish.")
                }

                // MARK: - Text Refinement
                Section {
                    Toggle(isOn: binding(\.removeFillersEnabled)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Automatic Filler Removal")
                            Text("Strips English, Hinglish, and Gujlish filler words and false starts.")
                                .font(.caption)
                                .foregroundStyle(Color.inkSecondary)
                        }
                    }

                    Toggle(isOn: binding(\.smartFormattingEnabled)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Smart Formatting & Self-Correction")
                            Text("Formats spoken lists, adds punctuation, and applies mid-sentence corrections.")
                                .font(.caption)
                                .foregroundStyle(Color.inkSecondary)
                        }
                    }
                } header: {
                    Text("Text Refinement")
                }

                // MARK: - Privacy
                Section {
                    Toggle(isOn: binding(\.zeroDataRetention)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Zero Data Retention")
                            Text("Disables saving dictation history and removes temporary audio immediately.")
                                .font(.caption)
                                .foregroundStyle(Color.inkSecondary)
                        }
                    }

                    HStack(spacing: 10) {
                        Image(systemName: "lock.shield")
                            .foregroundStyle(Color.inkSecondary)
                        Text("All text cleanup, personal dictionary biasing, and meeting intelligence run locally on your iPhone.")
                            .font(.caption)
                            .foregroundStyle(Color.inkSecondary)
                    }
                } header: {
                    Text("Privacy")
                }

                // MARK: - Optional Local / BYOK LLM
                Section {
                    DisclosureGroup(isExpanded: $showLLMConfig) {
                        Toggle("Enable Optional LLM Refiner", isOn: binding(\.optionalLLMEnabled))

                        TextField("Endpoint URL (e.g. http://localhost:11434/v1/chat/completions)", text: binding(\.optionalLLMEndpoint))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)

                        TextField("Model Name (e.g. llama3.2, qwen2.5)", text: binding(\.optionalLLMModel))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        SecureField("API Key (Optional for local servers)", text: binding(\.optionalLLMAPIKey))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        Text("Optional. VoxFlow works offline with zero API keys using its built-in LocalTextRefiner.")
                            .font(.caption)
                            .foregroundStyle(Color.inkSecondary)
                    } label: {
                        HStack {
                            Label("Local / BYOK LLM Endpoint", systemImage: "cpu")
                            Spacer()
                            Text(store.settings.optionalLLMEnabled ? "On" : "Off")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Color.inkSecondary)
                        }
                    }
                } header: {
                    Text("Advanced")
                }

                // MARK: - Backup & Restore
                Section {
                    if let exportURL = backupExportURL {
                        ShareLink(item: exportURL) {
                            Label("Export Backup (JSON)", systemImage: "square.and.arrow.up")
                                .foregroundStyle(Color.inkPrimary)
                        }
                    }

                    Button {
                        showImportPicker = true
                    } label: {
                        Label("Import Backup (JSON)", systemImage: "square.and.arrow.down")
                            .foregroundStyle(Color.inkPrimary)
                    }

                    Button(role: .destructive) {
                        showClearHistoryConfirm = true
                    } label: {
                        Label("Clear Dictation History", systemImage: "trash")
                    }
                } header: {
                    Text("Backup & Storage")
                }

                // MARK: - Keyboard Setup
                Section {
                    Button {
                        var updated = store.settings
                        updated.hasCompletedOnboarding = false
                        store.saveSettings(updated)
                    } label: {
                        Label("Re-run Keyboard Setup", systemImage: "keyboard")
                            .foregroundStyle(Color.inkPrimary)
                    }

                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        Label("Open iOS Settings", systemImage: "arrow.up.right.square")
                            .foregroundStyle(Color.inkPrimary)
                    }
                } header: {
                    Text("Setup")
                } footer: {
                    Text("VoxFlow · On-Device Voice Dictation")
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 12)
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(Color.canvasBackground)
            .navigationTitle("Settings")
            .confirmationDialog(
                "Clear all dictation history?",
                isPresented: $showClearHistoryConfirm,
                titleVisibility: .visible
            ) {
                Button("Clear History", role: .destructive) {
                    store.clearHistory()
                    VoxFlowHaptics.success()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes all saved dictations. Your Personal Dictionary, Snippets, Notes, and Meetings remain intact.")
            }
            .fileImporter(
                isPresented: $showImportPicker,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false
            ) { result in
                handleImport(result)
            }
            .alert(statusAlertTitle, isPresented: $showStatusAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(statusAlertMessage)
            }
        }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding(
            get: { store.settings[keyPath: keyPath] },
            set: { newValue in
                var updated = store.settings
                updated[keyPath: keyPath] = newValue
                store.saveSettings(updated)
            }
        )
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed { url.stopAccessingSecurityScopedResource() }
            }
            do {
                let data = try Data(contentsOf: url)
                let ok = store.importBackupJSON(data)
                statusAlertTitle = ok ? "Backup Restored" : "Import Failed"
                statusAlertMessage = ok
                    ? "Your VoxFlow settings, dictionary, snippets, notes, and meetings have been restored."
                    : "The selected JSON file could not be parsed as a valid VoxFlow backup."
                showStatusAlert = true
            } catch {
                statusAlertTitle = "Import Failed"
                statusAlertMessage = error.localizedDescription
                showStatusAlert = true
            }
        case .failure(let error):
            statusAlertTitle = "Import Failed"
            statusAlertMessage = error.localizedDescription
            showStatusAlert = true
        }
    }
}
