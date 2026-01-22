//
//  WhisperCppProvider.swift
//  WisperFlow
//
//  SwiftWhisper (whisper.cpp) provider for Intel Macs
//

import Foundation
import AVFoundation
import SwiftWhisper

actor WhisperCppProvider: TranscriptionProvider {
    private var whisper: Whisper?
    private var currentModel: WhisperModel?

    nonisolated var isAvailable: Bool {
        true
    }

    nonisolated var supportedModels: [WhisperModel] {
        [.tiny, .base, .small, .medium]
    }

    func loadModel(_ model: WhisperModel, progress: @escaping @Sendable (Double) -> Void) async throws {
        let modelURL = try await downloadModelIfNeeded(model, progress: progress)

        await MainActor.run { progress(0.8) }

        let whisperInstance = Whisper(fromFileURL: modelURL)

        await MainActor.run { progress(1.0) }

        self.whisper = whisperInstance
        self.currentModel = model
    }

    func unloadModel() async {
        whisper = nil
        currentModel = nil
    }

    func isModelLoaded(_ model: WhisperModel) -> Bool {
        currentModel == model && whisper != nil
    }

    func transcribe(
        audioURL: URL,
        language: String?,
        prompt: String?,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> TranscriptResult {
        // Note: SwiftWhisper doesn't support initial prompt directly
        guard let whisperInstance = whisper, let model = currentModel else {
            throw TranscriptionError.modelNotFound
        }

        guard FileManager.default.fileExists(atPath: audioURL.path) else {
            throw TranscriptionError.audioFileNotFound
        }

        let startTime = Date()
        await MainActor.run { progress(0.05) }

        do {
            let audioData = try await loadAudioData(from: audioURL)
            await MainActor.run { progress(0.15) }

            // Start progress simulation timer since SwiftWhisper doesn't support progress callbacks
            let progressTask = Task {
                for step in 1...14 {
                    guard !Task.isCancelled else { break }
                    try? await Task.sleep(nanoseconds: 500_000_000) // 0.5 sec
                    let currentProgress = min(0.85, 0.15 + Double(step) * 0.05)
                    await MainActor.run { progress(currentProgress) }
                }
            }

            let segments = try await whisperInstance.transcribe(audioFrames: audioData)

            progressTask.cancel()
            await MainActor.run { progress(0.9) }

            let transcriptSegments: [TranscriptSegment] = segments.enumerated().map { index, segment in
                TranscriptSegment(
                    id: index,
                    startTime: TimeInterval(segment.startTime) / 1000.0,
                    endTime: TimeInterval(segment.endTime) / 1000.0,
                    text: segment.text.trimmingCharacters(in: CharacterSet.whitespaces)
                )
            }

            let fullText = transcriptSegments.map { $0.text }.joined(separator: " ")
            let processingDuration = Date().timeIntervalSince(startTime)

            await MainActor.run { progress(1.0) }

            return TranscriptResult(
                recordingID: UUID(),
                modelUsed: model.rawValue,
                language: language ?? "auto",
                text: fullText,
                segments: transcriptSegments,
                processingDuration: processingDuration
            )
        } catch let error as TranscriptionError {
            throw error
        } catch {
            throw TranscriptionError.transcriptionFailed(error)
        }
    }

    private func downloadModelIfNeeded(_ model: WhisperModel, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let modelsDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("WisperFlow/Models", isDirectory: true)

        try FileManager.default.createDirectory(at: modelsDir, withIntermediateDirectories: true)

        let modelFileName = "ggml-\(model.rawValue).bin"
        let localURL = modelsDir.appendingPathComponent(modelFileName)

        if FileManager.default.fileExists(atPath: localURL.path) {
            await MainActor.run { progress(0.7) }
            return localURL
        }

        let downloadURL = URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/\(modelFileName)")!

        await MainActor.run { progress(0.1) }

        let (tempURL, _) = try await URLSession.shared.download(from: downloadURL)

        await MainActor.run { progress(0.6) }

        try FileManager.default.moveItem(at: tempURL, to: localURL)

        await MainActor.run { progress(0.7) }

        return localURL
    }

    private func loadAudioData(from url: URL) async throws -> [Float] {
        let asset = AVURLAsset(url: url)
        let audioTrack = try await asset.loadTracks(withMediaType: .audio).first

        guard let track = audioTrack else {
            throw TranscriptionError.audioFileNotFound
        }

        let reader = try AVAssetReader(asset: asset)

        let outputSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false
        ]

        let output = AVAssetReaderTrackOutput(track: track, outputSettings: outputSettings)
        reader.add(output)
        reader.startReading()

        var audioFrames: [Float] = []

        while let sampleBuffer = output.copyNextSampleBuffer() {
            if let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) {
                let length = CMBlockBufferGetDataLength(blockBuffer)
                var data = [Float](repeating: 0, count: length / MemoryLayout<Float>.size)
                CMBlockBufferCopyDataBytes(blockBuffer, atOffset: 0, dataLength: length, destination: &data)
                audioFrames.append(contentsOf: data)
            }
        }

        return audioFrames
    }
}
