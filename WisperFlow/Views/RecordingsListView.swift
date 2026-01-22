//
//  RecordingsListView.swift
//  WisperFlow
//

import SwiftUI

struct RecordingsListView: View {
    @Environment(AppState.self) private var appState
    @State private var editingRecordingID: UUID?
    @State private var editingTitle: String = ""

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
                    RecordingRowView(
                        recording: recording,
                        isEditing: editingRecordingID == recording.id,
                        editingTitle: $editingTitle,
                        onCommitRename: {
                            if !editingTitle.isEmpty {
                                appState.renameRecording(recording, to: editingTitle)
                            }
                            editingRecordingID = nil
                        },
                        onCancelRename: {
                            editingRecordingID = nil
                        }
                    )
                    .tag(recording.id)
                    .contextMenu {
                        Button("Rename") {
                            editingTitle = recording.title
                            editingRecordingID = recording.id
                        }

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
    let isEditing: Bool
    @Binding var editingTitle: String
    let onCommitRename: () -> Void
    let onCancelRename: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if isEditing {
                TextField("Title", text: $editingTitle)
                    .textFieldStyle(.plain)
                    .font(.headline)
                    .focused($isFocused)
                    .onSubmit {
                        onCommitRename()
                    }
                    .onExitCommand {
                        onCancelRename()
                    }
                    .onAppear {
                        isFocused = true
                    }
            } else {
                Text(recording.title)
                    .font(.headline)
                    .lineLimit(1)
            }

            Text(recording.formattedDate)
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Label(recording.formattedDuration, systemImage: "clock")

                if recording.transcriptionID != nil {
                    Image(systemName: "text.bubble.fill")
                        .foregroundStyle(.green)
                }
            }
            .font(.caption2)
            .foregroundStyle(.tertiary)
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

#Preview("Row") {
    RecordingRowView(
        recording: RecordingSession(
            createdAt: Date(),
            duration: 125,
            title: "Meeting Notes"
        ),
        isEditing: false,
        editingTitle: .constant(""),
        onCommitRename: {},
        onCancelRename: {}
    )
    .padding()
}
