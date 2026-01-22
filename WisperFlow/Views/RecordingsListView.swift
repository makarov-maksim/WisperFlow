//
//  RecordingsListView.swift
//  WisperFlow
//

import SwiftUI

struct RecordingsListView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var appState = appState

        List(selection: $appState.selectedRecordingID) {
            if appState.recordings.isEmpty {
                ContentUnavailableView(
                    "No Recordings",
                    systemImage: "mic.slash",
                    description: Text("Start recording to see your recordings here")
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(appState.recordings) { recording in
                    RecordingRowView(recording: recording)
                        .tag(recording.id)
                        .contextMenu {
                            Button("Show in Finder") {
                                if let url = recording.audioFileURL {
                                    NSWorkspace.shared.selectFile(url.path, inFileViewerRootedAtPath: "")
                                }
                            }
                            .disabled(recording.audioFileURL == nil)

                            Divider()

                            Button("Delete", role: .destructive) {
                                appState.deleteRecording(recording)
                            }
                        }
                }
                .onDelete { indexSet in
                    for index in indexSet {
                        appState.deleteRecording(appState.recordings[index])
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("Recordings")
    }
}

struct RecordingRowView: View {
    let recording: RecordingSession

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(recording.title)
                .font(.headline)
                .lineLimit(1)

            HStack(spacing: 8) {
                Label(recording.formattedDuration, systemImage: "clock")

                if recording.transcriptionID != nil {
                    Image(systemName: "text.bubble")
                        .foregroundStyle(.green)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

#Preview {
    let appState = AppState()
    appState.recordings = [
        RecordingSession(
            createdAt: Date(),
            duration: 125,
            title: "Meeting Notes"
        ),
        RecordingSession(
            createdAt: Date().addingTimeInterval(-3600),
            duration: 320,
            title: "Interview Recording",
            transcriptionID: UUID()
        ),
        RecordingSession(
            createdAt: Date().addingTimeInterval(-86400),
            duration: 45,
            title: "Quick Note"
        )
    ]

    return NavigationSplitView {
        RecordingsListView()
    } detail: {
        Text("Detail")
    }
    .environment(appState)
    .frame(width: 600, height: 400)
}
