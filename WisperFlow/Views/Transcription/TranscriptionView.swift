//
//  TranscriptionView.swift
//  WisperFlow
//

import SwiftUI
import UniformTypeIdentifiers

struct TranscriptionView: View {
    let recording: RecordingSession
    @Environment(AppState.self) private var appState
    @State private var transcriptionService = TranscriptionService()
    @State private var transcriptResult: TranscriptResult?
    @State private var showExportSheet = false
    @State private var selectedExportFormat: ExportFormat = .txt

    var body: some View {
        VStack(spacing: 0) {
            headerView

            Divider()

            contentView
        }
        .sheet(isPresented: $showExportSheet) {
            ExportSheet(
                result: transcriptResult!,
                transcriptionService: transcriptionService
            )
        }
        .onAppear {
            // Load existing transcription if available
            if let existing = appState.getTranscription(for: recording.id) {
                transcriptResult = existing
            }
        }
    }

    @ViewBuilder
    private var headerView: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(recording.title)
                    .font(.headline)
                Text(recording.formattedDate)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if transcriptionService.state.isProcessing {
                ProgressView()
                    .controlSize(.small)
                    .padding(.trailing, 8)
            }

            if transcriptResult != nil {
                Button("Export") {
                    showExportSheet = true
                }
                .buttonStyle(.bordered)
            }

            Button(transcribeButtonTitle) {
                Task {
                    await transcribe()
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(transcriptionService.state.isProcessing || recording.audioFileURL == nil)
        }
        .padding()
    }

    @ViewBuilder
    private var contentView: some View {
        switch transcriptionService.state {
        case .idle:
            if let result = transcriptResult {
                TranscriptTextView(result: result)
            } else {
                ContentUnavailableView(
                    "No Transcription",
                    systemImage: "text.bubble",
                    description: Text("Click 'Transcribe' to convert this recording to text")
                )
            }

        case .loadingModel(let progress):
            VStack(spacing: 16) {
                ProgressView(value: progress) {
                    Text("Loading model...")
                }
                Text("\(Int(progress * 100))%")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(40)

        case .transcribing(let progress):
            VStack(spacing: 16) {
                ProgressView(value: progress) {
                    Text("Transcribing...")
                }
                Text("\(Int(progress * 100))%")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(40)

        case .completed(let result):
            TranscriptTextView(result: result)
                .onAppear {
                    transcriptResult = result
                }

        case .failed(let error):
            ContentUnavailableView(
                "Transcription Failed",
                systemImage: "exclamationmark.triangle",
                description: Text(error)
            )
        }
    }

    private var transcribeButtonTitle: String {
        if transcriptionService.state.isProcessing {
            return "Processing..."
        } else if transcriptResult != nil {
            return "Re-transcribe"
        } else {
            return "Transcribe"
        }
    }

    private func transcribe() async {
        print("transcribe() called")
        print("audioFileURL: \(recording.audioFileURL?.path ?? "nil")")

        guard let audioURL = recording.audioFileURL else {
            print("No audio URL!")
            return
        }

        do {
            let modelName = appState.settings.selectedWhisperModel
            print("Selected model from settings: \(modelName)")
            let model = WhisperModel(rawValue: modelName) ?? .base
            print("Parsed model: \(model.rawValue)")

            try await transcriptionService.loadModel(model)

            print("Model loaded, starting transcription...")

            let result = try await transcriptionService.transcribe(
                audioURL: audioURL,
                recordingID: recording.id,
                language: appState.settings.transcriptionLanguage == "auto" ? nil : appState.settings.transcriptionLanguage,
                prompt: appState.settings.transcriptionPrompt.isEmpty ? nil : appState.settings.transcriptionPrompt
            )

            transcriptResult = result
            appState.saveTranscription(result, for: recording)
            print("Transcription completed and saved!")
        } catch {
            print("Transcription error: \(error)")
            appState.showError(error.localizedDescription)
        }
    }
}

struct TranscriptTextView: View {
    let result: TranscriptResult
    @State private var showSegments = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Transcription")
                    .font(.headline)

                Spacer()

                Toggle("Show timestamps", isOn: $showSegments)
                    .toggleStyle(.switch)
                    .controlSize(.small)

                HStack(spacing: 8) {
                    Label(result.language.uppercased(), systemImage: "globe")
                    Label(result.modelUsed, systemImage: "cpu")
                    Label(String(format: "%.1fs", result.processingDuration), systemImage: "clock")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding()

            Divider()

            ScrollView {
                if showSegments {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(result.segments) { segment in
                            SegmentRow(segment: segment)
                        }
                    }
                    .padding()
                } else {
                    Text(result.text)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
            }
        }
    }
}

struct SegmentRow: View {
    let segment: TranscriptSegment

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(formatTime(segment.startTime))
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .frame(width: 60, alignment: .trailing)

            Text(segment.text)
                .textSelection(.enabled)
        }
    }

    private func formatTime(_ time: TimeInterval) -> String {
        let minutes = Int(time) / 60
        let seconds = Int(time) % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
}

struct ExportSheet: View {
    let result: TranscriptResult
    let transcriptionService: TranscriptionService

    @Environment(\.dismiss) private var dismiss
    @State private var selectedFormat: ExportFormat = .txt

    var body: some View {
        VStack(spacing: 20) {
            Text("Export Transcription")
                .font(.headline)

            Picker("Format", selection: $selectedFormat) {
                ForEach(ExportFormat.allCases) { format in
                    Text(format.displayName).tag(format)
                }
            }
            .pickerStyle(.radioGroup)

            HStack {
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Export") {
                    exportFile()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 400)
    }

    private func exportFile() {
        let content = transcriptionService.exportTranscript(result, format: selectedFormat)
        let fileName = "transcription.\(selectedFormat.fileExtension)"

        let panel = NSSavePanel()
        panel.nameFieldStringValue = fileName
        panel.allowedContentTypes = [.plainText]

        if panel.runModal() == .OK, let url = panel.url {
            do {
                try content.write(to: url, atomically: true, encoding: .utf8)
                dismiss()
            } catch {
                // Handle error
            }
        }
    }
}

#Preview {
    let recording = RecordingSession(
        createdAt: Date(),
        duration: 125,
        title: "Sample Recording"
    )

    return TranscriptionView(recording: recording)
        .environment(AppState())
        .frame(width: 600, height: 500)
}
