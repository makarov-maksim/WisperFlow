//
//  WhisperKitProvider.swift
//  WisperFlow
//
//  WhisperKit provider for Apple Silicon Macs
//

import Foundation

#if arch(arm64)
import WhisperKit

actor WhisperKitProvider: TranscriptionProvider {
    private var whisperKit: WhisperKit?
    private var currentModel: WhisperModel?

    nonisolated var isAvailable: Bool {
        true
    }

    nonisolated var supportedModels: [WhisperModel] {
        WhisperModel.allCases
    }

    func loadModel(_ model: WhisperModel, progress: @escaping @Sendable (Double) -> Void) async throws {
        do {
            await MainActor.run { progress(0.1) }

            // Get recommended models for this device
            let recommendedModels = WhisperKit.recommendedModels()
            print("Recommended models: \(recommendedModels)")

            await MainActor.run { progress(0.2) }

            // Fetch all available models
            let availableModels = try await WhisperKit.fetchAvailableModels()
            print("Available models: \(availableModels)")

            // Find matching model
            let targetVariant = whisperKitModelVariant(for: model)

            // First try exact match, then try contains
            let selectedModel: String
            if availableModels.contains(targetVariant) {
                selectedModel = targetVariant
            } else if let matchingModel = availableModels.first(where: { $0.contains(targetVariant) || targetVariant.contains($0) }) {
                selectedModel = matchingModel
            } else {
                print("No matching model found for variant: \(targetVariant)")
                print("Will try using the model name directly")
                selectedModel = targetVariant
            }

            print("Selected model: \(selectedModel)")

            await MainActor.run { progress(0.3) }

            print("Creating WhisperKit config...")

            // Initialize WhisperKit - it will download the model automatically
            let config = WhisperKitConfig(
                model: selectedModel,
                verbose: true,
                logLevel: .debug,
                prewarm: false,
                load: true,
                useBackgroundDownloadSession: false
            )

            print("Config created, initializing WhisperKit...")

            await MainActor.run { progress(0.5) }

            print("Starting WhisperKit initialization with model: \(selectedModel)")

            let kit = try await WhisperKit(config)

            print("WhisperKit instance created")

            await MainActor.run { progress(1.0) }

            self.whisperKit = kit
            self.currentModel = model

            print("Model loaded successfully: \(selectedModel)")
        } catch let error as NSError {
            print("WhisperKit load error: \(error)")
            print("Error domain: \(error.domain)")
            print("Error code: \(error.code)")
            print("Error description: \(error.localizedDescription)")
            print("Error userInfo: \(error.userInfo)")
            throw TranscriptionError.modelLoadFailed(error)
        } catch {
            print("WhisperKit load error (unknown): \(error)")
            print("Error type: \(type(of: error))")
            throw TranscriptionError.modelLoadFailed(error)
        }
    }

    func unloadModel() async {
        whisperKit = nil
        currentModel = nil
    }

    func isModelLoaded(_ model: WhisperModel) -> Bool {
        currentModel == model && whisperKit != nil
    }

    func transcribe(
        audioURL: URL,
        language: String?,
        prompt: String?,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> TranscriptResult {
        guard let kit = whisperKit, let model = currentModel else {
            throw TranscriptionError.modelNotFound
        }

        guard FileManager.default.fileExists(atPath: audioURL.path) else {
            throw TranscriptionError.audioFileNotFound
        }

        let startTime = Date()
        await MainActor.run { progress(0.05) }

        do {
            // Encode prompt text to tokens if provided
            var promptTokens: [Int]? = nil
            if let promptText = prompt, !promptText.isEmpty, let tokenizer = kit.tokenizer {
                // Add leading space as per Whisper convention
                promptTokens = tokenizer.encode(text: " " + promptText.trimmingCharacters(in: .whitespaces))
            }

            let options = DecodingOptions(
                task: .transcribe,
                language: language == "auto" ? nil : language,
                usePrefillPrompt: true,
                usePrefillCache: promptTokens == nil, // Disable cache when using custom prompt
                skipSpecialTokens: true,
                withoutTimestamps: false,
                promptTokens: promptTokens
            )

            await MainActor.run { progress(0.1) }

            // Use transcribe with callback for progress updates
            var segmentCount = 0
            let results = try await kit.transcribe(
                audioPath: audioURL.path,
                decodeOptions: options,
                callback: { transcriptionProgress in
                    segmentCount += 1
                    // Estimate progress based on segments processed
                    // Each segment is roughly 30 seconds, estimate based on current segment
                    let estimatedProgress = min(0.85, 0.1 + Double(segmentCount) * 0.05)
                    Task { @MainActor in
                        progress(estimatedProgress)
                    }
                    return true // continue transcription
                }
            )

            await MainActor.run { progress(0.9) }

            guard let result = results.first else {
                throw TranscriptionError.transcriptionFailed(
                    NSError(domain: "WisperFlow", code: -1, userInfo: [NSLocalizedDescriptionKey: "No transcription result"])
                )
            }

            let segments: [TranscriptSegment] = result.segments.enumerated().map { index, segment in
                TranscriptSegment(
                    id: index,
                    startTime: TimeInterval(segment.start),
                    endTime: TimeInterval(segment.end),
                    text: segment.text.trimmingCharacters(in: CharacterSet.whitespaces)
                )
            }

            let fullText = segments.map { $0.text }.joined(separator: " ")
            let processingDuration = Date().timeIntervalSince(startTime)

            await MainActor.run { progress(1.0) }

            let detectedLanguage = result.language.isEmpty ? (language ?? "unknown") : result.language

            return TranscriptResult(
                recordingID: UUID(),
                modelUsed: model.rawValue,
                language: detectedLanguage,
                text: fullText,
                segments: segments,
                processingDuration: processingDuration
            )
        } catch let error as TranscriptionError {
            throw error
        } catch {
            throw TranscriptionError.transcriptionFailed(error)
        }
    }

    private func whisperKitModelVariant(for model: WhisperModel) -> String {
        switch model {
        case .tiny: return "openai_whisper-tiny"
        case .base: return "openai_whisper-base"
        case .small: return "openai_whisper-small"
        case .medium: return "openai_whisper-large-v2"  // medium not available, use large-v2
        case .large: return "openai_whisper-large-v3"
        case .turbo: return "openai_whisper-large-v3-v20240930_626MB"  // turbo disabled, use optimized large
        }
    }
}

#else

actor WhisperKitProvider: TranscriptionProvider {
    nonisolated var isAvailable: Bool { false }
    nonisolated var supportedModels: [WhisperModel] { [] }

    func loadModel(_ model: WhisperModel, progress: @escaping @Sendable (Double) -> Void) async throws {
        throw TranscriptionError.unsupportedArchitecture
    }

    func unloadModel() async {}

    func isModelLoaded(_ model: WhisperModel) -> Bool { false }

    func transcribe(
        audioURL: URL,
        language: String?,
        prompt: String?,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> TranscriptResult {
        throw TranscriptionError.unsupportedArchitecture
    }
}

#endif
