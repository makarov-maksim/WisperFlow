//
//  MainView.swift
//  WisperFlow
//

import SwiftUI

struct MainView: View {
    @Environment(AppState.self) private var appState
    @State private var audioRecorder: AudioRecorder?

    var body: some View {
        @Bindable var appState = appState

        NavigationSplitView {
            RecordingsListView()
                .navigationSplitViewColumnWidth(min: 200, ideal: 250)
        } detail: {
            VStack(spacing: 0) {
                RecordingControlView(audioRecorder: audioRecorder)
                    .frame(maxWidth: .infinity)
                    .padding()

                Divider()

                if let selectedRecording = appState.selectedRecording {
                    RecordingDetailView(recording: selectedRecording)
                        .id(selectedRecording.id) // Force view recreation when recording changes
                } else {
                    ContentUnavailableView(
                        "No Recording Selected",
                        systemImage: "waveform",
                        description: Text("Select a recording from the sidebar or start a new one")
                    )
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    appState.showSettings.toggle()
                } label: {
                    Image(systemName: "gear")
                }
            }
        }
        .sheet(isPresented: $appState.showSettings) {
            SettingsView()
        }
        .alert("Error", isPresented: $appState.showError) {
            Button("OK") {
                appState.errorMessage = nil
            }
        } message: {
            if let message = appState.errorMessage {
                Text(message)
            }
        }
        .onAppear {
            if audioRecorder == nil {
                audioRecorder = AudioRecorder(settings: appState.settings)
            }
        }
    }
}

struct RecordingDetailView: View {
    let recording: RecordingSession
    @Environment(AppState.self) private var appState
    @State private var showTranscription = false

    private var hasTranscription: Bool {
        appState.getTranscription(for: recording.id) != nil
    }

    var body: some View {
        VStack(spacing: 0) {
            if showTranscription {
                TranscriptionView(recording: recording)
                    .id(recording.id)
            } else {
                VStack(spacing: 16) {
                    Spacer()

                    Image(systemName: "waveform")
                        .font(.system(size: 48))
                        .foregroundStyle(.secondary)

                    Text(recording.title)
                        .font(.title2)
                        .fontWeight(.semibold)

                    HStack(spacing: 24) {
                        Label(recording.formattedDate, systemImage: "calendar")
                        Label(recording.formattedDuration, systemImage: "clock")
                    }
                    .foregroundStyle(.secondary)

                    if let audioURL = recording.audioFileURL {
                        // Built-in audio player
                        AudioPlayerView(audioURL: audioURL)
                            .frame(maxWidth: 400)
                            .padding(.vertical)

                        // Transcription button
                        Button {
                            showTranscription = true
                        } label: {
                            if hasTranscription {
                                Label("View Transcription", systemImage: "text.bubble.fill")
                            } else {
                                Label("Transcribe", systemImage: "text.bubble")
                            }
                        }
                        .buttonStyle(.borderedProminent)

                        if hasTranscription {
                            Text("Transcription available")
                                .font(.caption)
                                .foregroundStyle(.green)
                        }
                    } else {
                        Text("Audio file not available")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()
                }
                .padding()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .toolbar {
            if showTranscription {
                ToolbarItem(placement: .navigation) {
                    Button {
                        showTranscription = false
                    } label: {
                        Label("Back", systemImage: "chevron.left")
                    }
                }
            }
        }
    }
}

#Preview {
    MainView()
        .environment(AppState())
        .frame(width: 800, height: 600)
}
