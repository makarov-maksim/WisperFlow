//
//  TranscriptionService.swift
//  WisperFlow
//

import Foundation

@Observable
@MainActor
final class TranscriptionService {
    private(set) var state: TranscriptionState = .idle
    private(set) var currentProvider: ProviderType

    private let whisperKitProvider: WhisperKitProvider
    private let whisperCppProvider: WhisperCppProvider
    private var currentModel: WhisperModel?

    let modelManager: ModelManager

    init() {
        self.whisperKitProvider = WhisperKitProvider()
        self.whisperCppProvider = WhisperCppProvider()
        self.modelManager = ModelManager()
        self.currentProvider = ArchitectureInfo.recommendedProvider
    }

    var supportedModels: [WhisperModel] {
        switch currentProvider {
        case .whisperKit:
            return whisperKitProvider.supportedModels
        case .whisperCpp:
            return whisperCppProvider.supportedModels
        }
    }

    func loadModel(_ model: WhisperModel) async throws {
        print("TranscriptionService.loadModel called for: \(model.rawValue)")
        print("Current provider: \(currentProvider)")

        let isLoaded: Bool
        switch currentProvider {
        case .whisperKit:
            isLoaded = await whisperKitProvider.isModelLoaded(model)
        case .whisperCpp:
            isLoaded = await whisperCppProvider.isModelLoaded(model)
        }

        print("Model already loaded: \(isLoaded)")
        guard !isLoaded else { return }

        state = .loadingModel(progress: 0)

        do {
            print("Starting model load...")
            switch currentProvider {
            case .whisperKit:
                print("Using WhisperKit provider")
                try await whisperKitProvider.loadModel(model) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        self?.state = .loadingModel(progress: progress)
                    }
                }
            case .whisperCpp:
                print("Using WhisperCpp provider")
                try await whisperCppProvider.loadModel(model) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        self?.state = .loadingModel(progress: progress)
                    }
                }
            }
            currentModel = model
            state = .idle
            print("Model load completed successfully")
        } catch {
            print("Model load failed: \(error)")
            state = .failed(error.localizedDescription)
            throw error
        }
    }

    func transcribe(
        audioURL: URL,
        recordingID: UUID,
        language: String? = nil,
        prompt: String? = nil
    ) async throws -> TranscriptResult {
        guard currentModel != nil else {
            throw TranscriptionError.modelNotFound
        }

        state = .transcribing(progress: 0)

        do {
            let result: TranscriptResult
            switch currentProvider {
            case .whisperKit:
                result = try await whisperKitProvider.transcribe(
                    audioURL: audioURL,
                    language: language,
                    prompt: prompt
                ) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        self?.state = .transcribing(progress: progress)
                    }
                }
            case .whisperCpp:
                result = try await whisperCppProvider.transcribe(
                    audioURL: audioURL,
                    language: language,
                    prompt: prompt
                ) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        self?.state = .transcribing(progress: progress)
                    }
                }
            }

            let finalResult = TranscriptResult(
                id: result.id,
                recordingID: recordingID,
                createdAt: result.createdAt,
                modelUsed: result.modelUsed,
                language: result.language,
                text: result.text,
                segments: result.segments,
                processingDuration: result.processingDuration
            )

            state = .completed(finalResult)
            return finalResult
        } catch {
            state = .failed(error.localizedDescription)
            throw error
        }
    }

    func cancel() async {
        switch currentProvider {
        case .whisperKit:
            await whisperKitProvider.unloadModel()
        case .whisperCpp:
            await whisperCppProvider.unloadModel()
        }
        currentModel = nil
        state = .idle
    }

    func reset() {
        state = .idle
    }

    func switchProvider(to provider: ProviderType) async {
        guard provider != currentProvider else { return }

        switch currentProvider {
        case .whisperKit:
            await whisperKitProvider.unloadModel()
        case .whisperCpp:
            await whisperCppProvider.unloadModel()
        }
        currentModel = nil
        currentProvider = provider
        state = .idle
    }
}

extension TranscriptionService {
    func exportTranscript(_ result: TranscriptResult, format: ExportFormat) -> String {
        switch format {
        case .txt:
            return exportAsText(result)
        case .srt:
            return exportAsSRT(result)
        case .vtt:
            return exportAsVTT(result)
        case .json:
            return exportAsJSON(result)
        case .markdown:
            return exportAsMarkdown(result)
        }
    }

    private func exportAsText(_ result: TranscriptResult) -> String {
        result.text
    }

    private func exportAsSRT(_ result: TranscriptResult) -> String {
        var output = ""
        for (index, segment) in result.segments.enumerated() {
            output += "\(index + 1)\n"
            output += "\(formatSRTTime(segment.startTime)) --> \(formatSRTTime(segment.endTime))\n"
            output += "\(segment.text)\n\n"
        }
        return output
    }

    private func exportAsVTT(_ result: TranscriptResult) -> String {
        var output = "WEBVTT\n\n"
        for segment in result.segments {
            output += "\(formatVTTTime(segment.startTime)) --> \(formatVTTTime(segment.endTime))\n"
            output += "\(segment.text)\n\n"
        }
        return output
    }

    private func exportAsJSON(_ result: TranscriptResult) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        guard let data = try? encoder.encode(result),
              let jsonString = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return jsonString
    }

    private func exportAsMarkdown(_ result: TranscriptResult) -> String {
        var output = "# Transcription\n\n"
        output += "**Date:** \(DateFormatter.localizedString(from: result.createdAt, dateStyle: .medium, timeStyle: .short))\n"
        output += "**Model:** \(result.modelUsed)\n"
        output += "**Language:** \(result.language)\n"
        output += "**Processing Time:** \(String(format: "%.1f", result.processingDuration)) seconds\n\n"
        output += "---\n\n"
        output += result.text
        return output
    }

    private func formatSRTTime(_ time: TimeInterval) -> String {
        let hours = Int(time) / 3600
        let minutes = (Int(time) % 3600) / 60
        let seconds = Int(time) % 60
        let milliseconds = Int((time.truncatingRemainder(dividingBy: 1)) * 1000)
        return String(format: "%02d:%02d:%02d,%03d", hours, minutes, seconds, milliseconds)
    }

    private func formatVTTTime(_ time: TimeInterval) -> String {
        let hours = Int(time) / 3600
        let minutes = (Int(time) % 3600) / 60
        let seconds = Int(time) % 60
        let milliseconds = Int((time.truncatingRemainder(dividingBy: 1)) * 1000)
        return String(format: "%02d:%02d:%02d.%03d", hours, minutes, seconds, milliseconds)
    }
}
