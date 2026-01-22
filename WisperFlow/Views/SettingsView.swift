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

            aboutTab
                .tabItem {
                    Label("About", systemImage: "info.circle")
                }
                .tag(2)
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
