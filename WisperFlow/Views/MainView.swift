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

        ZStack(alignment: .bottom) {
            NavigationSplitView {
                RecordingsListView()
                    .navigationSplitViewColumnWidth(min: 200, ideal: 250)
            } detail: {
                // Main content area
                if let selectedRecording = appState.selectedRecording {
                    RecordingDetailView(recording: selectedRecording)
                        .id(selectedRecording.id)
                        .padding(.bottom, selectedRecording.audioFileURL != nil ? 80 : 0)
                } else {
                    ContentUnavailableView(
                        "No Recording Selected",
                        systemImage: "waveform",
                        description: Text("Select a recording from the sidebar or start a new one")
                    )
                }
            }

            // Floating audio player
            if let recording = appState.selectedRecording,
               let audioURL = recording.audioFileURL {
                FloatingAudioPlayer(audioURL: audioURL, title: recording.title)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: appState.selectedRecording?.audioFileURL)
        .toolbarBackground(.hidden, for: .windowToolbar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                RecordingToolbarCompact(audioRecorder: audioRecorder)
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

    var body: some View {
        TranscriptionView(recording: recording)
            .id(recording.id)
    }
}

#Preview {
    MainView()
        .environment(AppState())
        .frame(width: 800, height: 600)
}
