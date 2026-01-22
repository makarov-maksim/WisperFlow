//
//  TranscriptionSettingsView.swift
//  WisperFlow
//

import SwiftUI

struct TranscriptionSettingsView: View {
    @Environment(AppState.self) private var appState
    @State private var modelManager = ModelManager()
    @State private var isDownloading = false
    @State private var downloadError: String?

    var body: some View {
        @Bindable var settings = appState.settings

        Form {
            Section("Model Selection") {
                Picker("Active Model", selection: $settings.selectedWhisperModel) {
                    ForEach(modelManager.availableModels) { modelInfo in
                        HStack(spacing: 6) {
                            Text(modelInfo.model.displayName)
                            if modelInfo.isDownloaded {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                                    .font(.caption2)
                            } else {
                                Text("(not downloaded)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .tag(modelInfo.model.rawValue)
                    }
                }

                Text(modelDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let selectedModel = modelManager.availableModels.first(where: { $0.model.rawValue == settings.selectedWhisperModel }),
                   !selectedModel.isDownloaded {
                    Label("Selected model is not downloaded. It will be downloaded when you start transcription.", systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            Section("Available Models") {
                ForEach(modelManager.availableModels) { modelInfo in
                    ModelRow(
                        modelInfo: modelInfo,
                        isDownloading: isDownloading && modelManager.currentlyDownloading == modelInfo.model,
                        downloadProgress: modelManager.downloadProgress,
                        onDownload: {
                            Task {
                                await downloadModel(modelInfo.model)
                            }
                        },
                        onDelete: {
                            deleteModel(modelInfo.model)
                        }
                    )
                }
            }

            Section("Language") {
                Picker("Transcription Language", selection: $settings.transcriptionLanguage) {
                    Text("Auto-detect").tag("auto")
                    Divider()
                    Text("English").tag("en")
                    Text("Russian").tag("ru")
                    Text("Spanish").tag("es")
                    Text("French").tag("fr")
                    Text("German").tag("de")
                    Text("Italian").tag("it")
                    Text("Portuguese").tag("pt")
                    Text("Japanese").tag("ja")
                    Text("Chinese").tag("zh")
                    Text("Korean").tag("ko")
                }
            }

            Section("Vocabulary Hints") {
                TextField("Initial prompt", text: $settings.transcriptionPrompt, axis: .vertical)
                    .lineLimit(3...6)

                Text("Enter words or phrases to help the model recognize specific terms (e.g., technical jargon, names, English words in Russian speech). Example: API, pull request, feature, Claude, Anthropic")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Options") {
                Toggle("Auto-transcribe after recording", isOn: $settings.autoTranscribeAfterRecording)

                HStack {
                    Text("Architecture")
                    Spacer()
                    Text(ArchitectureInfo.architectureName)
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Text("Provider")
                    Spacer()
                    Text(ArchitectureInfo.recommendedProvider.displayName)
                        .foregroundStyle(.secondary)
                }
            }

            if let error = downloadError {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            modelManager.refreshModelList()
        }
    }

    private var modelDescription: String {
        guard let model = WhisperModel(rawValue: appState.settings.selectedWhisperModel) else {
            return ""
        }
        return model.description
    }

    private func downloadModel(_ model: WhisperModel) async {
        isDownloading = true
        downloadError = nil

        do {
            try await modelManager.downloadModel(model) { _ in }
        } catch {
            downloadError = error.localizedDescription
        }

        isDownloading = false
    }

    private func deleteModel(_ model: WhisperModel) {
        do {
            try modelManager.deleteModel(model)
        } catch {
            downloadError = error.localizedDescription
        }
    }
}

struct ModelRow: View {
    let modelInfo: ModelInfo
    let isDownloading: Bool
    let downloadProgress: Double
    let onDownload: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(modelInfo.model.displayName)
                            .font(.headline)

                        if modelInfo.isDownloaded {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                                .font(.caption)
                        }

                        if !modelInfo.model.recommendedForIntel && !ArchitectureInfo.isAppleSilicon {
                            Text("Not recommended")
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.orange.opacity(0.2))
                                .foregroundStyle(.orange)
                                .clipShape(Capsule())
                        }
                    }

                    Text(modelInfo.model.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if modelInfo.isDownloaded {
                        Text(modelInfo.formattedSize)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    } else if !isDownloading {
                        Text("~\(modelInfo.model.approximateSizeMB) MB")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }

                Spacer()

                if isDownloading {
                    Text("\(Int(downloadProgress * 100))%")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .frame(width: 40, alignment: .trailing)
                } else if modelInfo.isDownloaded {
                    Button(role: .destructive) {
                        onDelete()
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                } else {
                    Button {
                        onDownload()
                    } label: {
                        Label("Download", systemImage: "arrow.down.circle")
                    }
                    .buttonStyle(.borderless)
                }
            }

            if isDownloading {
                ProgressView(value: downloadProgress)
                    .progressViewStyle(.linear)
            }
        }
        .padding(.vertical, 4)
    }
}

#Preview {
    TranscriptionSettingsView()
        .environment(AppState())
        .frame(width: 500, height: 600)
}
