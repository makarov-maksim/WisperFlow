//
//  SettingsView.swift
//  WisperFlow
//

import SwiftUI
import AVFoundation

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState

    @State private var selectedTab = 0
    @State private var inputDevices: [AVCaptureDevice] = []
    @State private var claudeAPIKey = ""
    @State private var isTestingConnection = false
    @State private var connectionTestResult: ConnectionTestResult?
    private let claudeService = ClaudeService()

    enum ConnectionTestResult {
        case success
        case failure(String)
    }

    var body: some View {
        @Bindable var settings = appState.settings

        TabView(selection: $selectedTab) {
            recordingSettingsTab
                .tabItem {
                    Label("Recording", systemImage: "mic.fill")
                }
                .tag(0)

            TranscriptionSettingsView()
                .tabItem {
                    Label("Transcription", systemImage: "text.bubble")
                }
                .tag(1)

            claudeSettingsTab
                .tabItem {
                    Label("Claude API", systemImage: "sparkles")
                }
                .tag(2)

            aboutTab
                .tabItem {
                    Label("About", systemImage: "info.circle")
                }
                .tag(3)
        }
        .frame(width: 550, height: 500)
        .onAppear {
            loadInputDevices()
        }
    }

    @ViewBuilder
    private var recordingSettingsTab: some View {
        @Bindable var settings = appState.settings

        Form {
            Section("Audio Source") {
                Picker("Source", selection: $settings.audioSource) {
                    ForEach(AudioSource.allCases, id: \.self) { source in
                        VStack(alignment: .leading) {
                            Text(source.displayName)
                        }
                        .tag(source)
                    }
                }
                .pickerStyle(.radioGroup)

                Text(settings.audioSource.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if settings.audioSource.includesSystemAudio {
                    HStack {
                        Image(systemName: "info.circle")
                            .foregroundStyle(.blue)
                        Text("System audio capture requires Screen Recording permission")
                            .font(.caption)
                    }
                    .padding(.top, 4)
                }
            }

            Section("Audio Format") {
                Picker("Format", selection: $settings.recordingFormat) {
                    ForEach(RecordingFormat.allCases, id: \.self) { format in
                        Text(format.displayName).tag(format)
                    }
                }

                Picker("Quality", selection: $settings.audioQuality) {
                    ForEach(AudioQuality.allCases, id: \.self) { quality in
                        Text(quality.displayName).tag(quality)
                    }
                }
            }

            Section("Microphone") {
                Picker("Input Device", selection: $settings.selectedInputDeviceID) {
                    Text("System Default").tag(nil as String?)
                    ForEach(inputDevices, id: \.uniqueID) { device in
                        Text(device.localizedName).tag(device.uniqueID as String?)
                    }
                }
                .disabled(!settings.audioSource.includesMicrophone)

                if !settings.audioSource.includesMicrophone {
                    Text("Microphone is not used with current audio source")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Storage") {
                HStack {
                    Text("Save Location")
                    Spacer()
                    Text(settings.recordingsDirectory.lastPathComponent)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Button("Choose...") {
                        chooseDirectory()
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private var claudeSettingsTab: some View {
        @Bindable var settings = appState.settings

        Form {
            Section("API Key") {
                if settings.hasClaudeAPIKey {
                    HStack {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text("API Key is configured")
                        Spacer()
                        Button("Remove") {
                            KeychainService.delete(.claudeAPIKey)
                            appState.settings.refreshClaudeAPIKeyStatus()
                            claudeAPIKey = ""
                            connectionTestResult = nil
                        }
                        .foregroundStyle(.red)
                    }
                } else {
                    SecureField("Enter API Key", text: $claudeAPIKey)
                        .textFieldStyle(.roundedBorder)

                    Button("Save API Key") {
                        if !claudeAPIKey.isEmpty {
                            _ = KeychainService.save(claudeAPIKey, for: .claudeAPIKey)
                            appState.settings.refreshClaudeAPIKeyStatus()
                            claudeAPIKey = ""
                        }
                    }
                    .disabled(claudeAPIKey.isEmpty)
                }

                HStack {
                    Button {
                        Task {
                            await testConnection()
                        }
                    } label: {
                        if isTestingConnection {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Text("Test Connection")
                        }
                    }
                    .disabled(!settings.hasClaudeAPIKey || isTestingConnection)

                    if let result = connectionTestResult {
                        switch result {
                        case .success:
                            Label("Connection successful", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        case .failure(let error):
                            Label(error, systemImage: "xmark.circle.fill")
                                .foregroundStyle(.red)
                        }
                    }
                }

                Link("Get API key from Anthropic Console", destination: URL(string: "https://console.anthropic.com/settings/keys")!)
                    .font(.caption)
            }

            Section("Summary Settings") {
                Picker("Model", selection: $settings.claudeModel) {
                    ForEach(ClaudeModel.allCases) { model in
                        VStack(alignment: .leading) {
                            Text(model.displayName)
                            Text(model.description)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .tag(model)
                    }
                }

                Picker("Summary Style", selection: $settings.summaryStyle) {
                    ForEach(SummaryStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }

                Picker("Summary Language", selection: $settings.summaryLanguage) {
                    Text("Same as transcript").tag("auto")
                    Divider()
                    Text("English").tag("en")
                    Text("Russian").tag("ru")
                    Text("Spanish").tag("es")
                    Text("French").tag("fr")
                    Text("German").tag("de")
                    Text("Chinese").tag("zh")
                    Text("Japanese").tag("ja")
                }
            }

            Section("Custom Prompts") {
                VStack(alignment: .leading, spacing: 4) {
                    Text("System Prompt")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextEditor(text: $settings.summarySystemPrompt)
                        .font(.body.monospaced())
                        .frame(height: 80)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
                        )

                    if settings.summarySystemPrompt.isEmpty {
                        Text("Default: \"\(ClaudeService.defaultSystemPrompt.prefix(60))...\"")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Instructions Prompt")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextEditor(text: $settings.summaryUserPrompt)
                        .font(.body.monospaced())
                        .frame(height: 80)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
                        )

                    if settings.summaryUserPrompt.isEmpty {
                        Text("Default: Uses \"\(settings.summaryStyle.displayName)\" style prompt")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }

                if !settings.summarySystemPrompt.isEmpty || !settings.summaryUserPrompt.isEmpty {
                    Button("Reset to Defaults") {
                        settings.summarySystemPrompt = ""
                        settings.summaryUserPrompt = ""
                    }
                    .foregroundStyle(.red)
                }

                Text("Leave empty to use default prompts. Custom prompts override the selected style.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func testConnection() async {
        isTestingConnection = true
        connectionTestResult = nil

        do {
            let success = try await claudeService.testConnection()
            connectionTestResult = success ? .success : .failure("Connection failed")
        } catch {
            connectionTestResult = .failure(error.localizedDescription)
        }

        isTestingConnection = false
    }

    @ViewBuilder
    private var aboutTab: some View {
        Form {
            Section("Application") {
                HStack {
                    Text("Version")
                    Spacer()
                    Text("1.0.0")
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Text("Architecture")
                    Spacer()
                    Text(ProcessInfo.processInfo.machineArchitecture)
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Text("Transcription Provider")
                    Spacer()
                    Text(ArchitectureInfo.recommendedProvider.displayName)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Credits") {
                Link("WhisperKit by Argmax", destination: URL(string: "https://github.com/argmaxinc/WhisperKit")!)
                Link("SwiftWhisper by exPHAT", destination: URL(string: "https://github.com/exPHAT/SwiftWhisper")!)
                Link("Whisper by OpenAI", destination: URL(string: "https://github.com/openai/whisper")!)
                Link("Claude by Anthropic", destination: URL(string: "https://www.anthropic.com/claude")!)
            }
        }
        .formStyle(.grouped)
    }

    private func loadInputDevices() {
        let discoverySession = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external],
            mediaType: .audio,
            position: .unspecified
        )
        inputDevices = discoverySession.devices
    }

    private func chooseDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "Choose a folder to save recordings"

        if panel.runModal() == .OK, let url = panel.url {
            appState.settings.recordingsDirectory = url
        }
    }
}

extension ProcessInfo {
    var machineArchitecture: String {
        #if arch(arm64)
        return "Apple Silicon"
        #elseif arch(x86_64)
        return "Intel"
        #else
        return "Unknown"
        #endif
    }
}

#Preview {
    SettingsView()
        .environment(AppState())
}
