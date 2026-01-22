//
//  WhisperKitProvider.swift
//  WisperFlow
//
//  WhisperKit provider for Apple Silicon Macs
//

import Foundation
import AVFoundation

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
        await MainActor.run { progress(0.02) }

        // Get audio duration for accurate progress calculation
        let audioDuration = await getAudioDuration(url: audioURL)
        print("Audio duration: \(audioDuration) seconds")

        do {
            // Encode prompt text to tokens if provided
            var promptTokens: [Int]? = nil
            if let promptText = prompt, !promptText.isEmpty, let tokenizer = kit.tokenizer {
                // Add leading space as per Whisper convention
                promptTokens = tokenizer.encode(text: " " + promptText.trimmingCharacters(in: .whitespaces))
            }

            // Use VAD chunking and concurrent workers for faster processing
            var options = DecodingOptions(
                task: .transcribe,
                language: language == "auto" ? nil : language,
                usePrefillPrompt: true,
                usePrefillCache: promptTokens == nil,
                skipSpecialTokens: true,
                withoutTimestamps: false,
                promptTokens: promptTokens
            )
            options.chunkingStrategy = .vad  // VAD chunking for speed
            options.concurrentWorkerCount = 16  // Parallel processing on macOS

            await MainActor.run { progress(0.05) }

            // Track progress based on processed audio time
            let totalDuration = audioDuration
            let results = try await kit.transcribe(
                audioPath: audioURL.path,
                decodeOptions: options,
                callback: { transcriptionProgress in
                    // Calculate progress based on window ID and audio duration
                    // Each window is ~30 seconds
                    let windowSeconds = Double(transcriptionProgress.windowId + 1) * 30.0
                    let currentProgress: Double

                    if totalDuration > 0 {
                        // Use actual audio duration for accurate progress
                        currentProgress = min(0.95, 0.05 + (windowSeconds / totalDuration) * 0.90)
                    } else {
                        // Fallback: estimate based on window count
                        currentProgress = min(0.95, 0.05 + Double(transcriptionProgress.windowId + 1) * 0.03)
                    }

                    Task { @MainActor in
                        progress(currentProgress)
                    }
                    print("Transcription progress: \(Int(currentProgress * 100))% (window \(transcriptionProgress.windowId))")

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

    private func getAudioDuration(url: URL) async -> TimeInterval {
        do {
            let asset = AVURLAsset(url: url)
            let duration = try await asset.load(.duration)
            return CMTimeGetSeconds(duration)
        } catch {
            print("Failed to get audio duration: \(error)")
            return 0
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
