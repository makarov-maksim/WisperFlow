//
//  ModelManager.swift
//  WisperFlow
//

import Foundation

#if arch(arm64)
import WhisperKit
#endif

@Observable
@MainActor
final class ModelManager {
    private(set) var availableModels: [ModelInfo] = []
    private(set) var isLoading = false
    private(set) var currentlyDownloading: WhisperModel?
    private(set) var downloadProgress: Double = 0
    private(set) var remoteModels: [String] = []

    private let modelsDirectory: URL

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        self.modelsDirectory = appSupport.appendingPathComponent("WisperFlow/Models", isDirectory: true)

        try? FileManager.default.createDirectory(at: modelsDirectory, withIntermediateDirectories: true)

        refreshModelList()
    }

    func refreshModelList() {
        let recommendedModels: [WhisperModel] = ArchitectureInfo.isAppleSilicon
            ? WhisperModel.allCases
            : [.tiny, .base, .small, .medium]

        availableModels = recommendedModels.map { model in
            let isDownloaded = checkModelExists(model)
            let size = isDownloaded ? getModelSize(model) : nil
            return ModelInfo(
                id: model.rawValue,
                model: model,
                isDownloaded: isDownloaded,
                downloadProgress: isDownloaded ? 1.0 : 0.0,
                sizeOnDisk: size
            )
        }
    }

    func fetchRemoteModels() async {
        #if arch(arm64)
        do {
            remoteModels = try await WhisperKit.fetchAvailableModels()
            print("Fetched remote models: \(remoteModels)")
        } catch {
            print("Failed to fetch remote models: \(error)")
        }
        #endif
    }

    func downloadModel(_ model: WhisperModel, progress: @escaping (Double) -> Void) async throws {
        print("ModelManager.downloadModel called for: \(model.rawValue)")

        currentlyDownloading = model
        downloadProgress = 0
        isLoading = true

        defer {
            currentlyDownloading = nil
            downloadProgress = 0
            isLoading = false
        }

        #if arch(arm64)
        do {
            // Fetch available models if not already done
            if remoteModels.isEmpty {
                remoteModels = try await WhisperKit.fetchAvailableModels()
                print("Available remote models: \(remoteModels)")
            }

            let targetVariant = whisperKitModelName(for: model)
            print("Looking for model variant: \(targetVariant)")

            // Find matching model
            guard let matchingModel = remoteModels.first(where: { $0.contains(targetVariant) || $0 == targetVariant }) else {
                print("No matching model found for: \(targetVariant)")
                throw TranscriptionError.modelNotFound
            }

            print("Downloading model: \(matchingModel)")

            // Start simulated progress for WhisperKit (no native progress callback)
            // Estimate based on model size: ~1 MB/s download speed assumed
            let estimatedSizeMB = Double(model.approximateSizeMB)
            let estimatedDuration = max(5.0, estimatedSizeMB / 10.0) // At least 5 seconds
            let progressTask = Task { @MainActor [weak self] in
                var elapsed: Double = 0
                while elapsed < estimatedDuration {
                    try? await Task.sleep(for: .milliseconds(500))
                    elapsed += 0.5
                    let simulatedProgress = min(0.95, elapsed / estimatedDuration)
                    self?.downloadProgress = simulatedProgress
                    progress(simulatedProgress)
                }
            }

            // Download using WhisperKit
            let modelURL = try await WhisperKit.download(
                variant: matchingModel,
                downloadBase: modelsDirectory,
                useBackgroundSession: false
            )

            progressTask.cancel()
            downloadProgress = 1.0
            progress(1.0)

            print("Model downloaded to: \(modelURL.path)")

            refreshModelList()
        } catch {
            print("Download error: \(error)")
            throw TranscriptionError.modelLoadFailed(error)
        }
        #else
        // Intel Mac - download ggml model
        try await downloadGGMLModel(model, progress: progress)
        #endif
    }

    private func downloadGGMLModel(_ model: WhisperModel, progress: @escaping (Double) -> Void) async throws {
        let modelFileName = "ggml-\(model.rawValue).bin"
        let localURL = modelsDirectory.appendingPathComponent(modelFileName)

        guard !FileManager.default.fileExists(atPath: localURL.path) else {
            progress(1.0)
            return
        }

        let downloadURL = URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/\(modelFileName)")!

        print("Downloading GGML model from: \(downloadURL)")

        // Use delegate-based download for progress tracking
        let delegate = DownloadProgressDelegate { [weak self] downloadedProgress in
            Task { @MainActor [weak self] in
                self?.downloadProgress = downloadedProgress
                progress(downloadedProgress)
            }
        }

        let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
        let (tempURL, response) = try await session.download(from: downloadURL)

        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            throw TranscriptionError.modelLoadFailed(
                NSError(domain: "WisperFlow", code: -1, userInfo: [NSLocalizedDescriptionKey: "Failed to download model"])
            )
        }

        try FileManager.default.moveItem(at: tempURL, to: localURL)
        progress(1.0)
        refreshModelList()
    }

    func deleteModel(_ model: WhisperModel) throws {
        let modelPath = getModelPath(for: model)

        if FileManager.default.fileExists(atPath: modelPath.path) {
            try FileManager.default.removeItem(at: modelPath)
        }

        refreshModelList()
    }

    func modelPath(for model: WhisperModel) -> URL? {
        let path = getModelPath(for: model)
        guard FileManager.default.fileExists(atPath: path.path) else {
            return nil
        }
        return path
    }

    private func checkModelExists(_ model: WhisperModel) -> Bool {
        let path = getModelPath(for: model)
        return FileManager.default.fileExists(atPath: path.path)
    }

    private func getModelPath(for model: WhisperModel) -> URL {
        #if arch(arm64)
        // WhisperKit downloads to: modelsDirectory/models/argmaxinc/whisperkit-coreml/modelName
        let modelName = whisperKitModelName(for: model)
        return modelsDirectory
            .appendingPathComponent("models/argmaxinc/whisperkit-coreml", isDirectory: true)
            .appendingPathComponent(modelName, isDirectory: true)
        #else
        // GGML models are stored directly in modelsDirectory
        return modelsDirectory.appendingPathComponent("ggml-\(model.rawValue).bin")
        #endif
    }

    private func getModelSize(_ model: WhisperModel) -> Int64? {
        let path = getModelPath(for: model)

        // For directories (WhisperKit models), calculate total size
        guard let enumerator = FileManager.default.enumerator(at: path, includingPropertiesForKeys: [.fileSizeKey]) else {
            return nil
        }

        var totalSize: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let size = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                totalSize += Int64(size)
            }
        }

        return totalSize > 0 ? totalSize : nil
    }

    private func whisperKitModelName(for model: WhisperModel) -> String {
        switch model {
        case .tiny: return "openai_whisper-tiny"
        case .base: return "openai_whisper-base"
        case .small: return "openai_whisper-small"
        case .medium: return "openai_whisper-large-v2"
        case .large: return "openai_whisper-large-v3"
        case .turbo: return "openai_whisper-large-v3-v20240930_626MB"
        }
    }
}

// MARK: - Download Progress Delegate

private final class DownloadProgressDelegate: NSObject, URLSessionDownloadDelegate, Sendable {
    private let onProgress: @Sendable (Double) -> Void

    init(onProgress: @escaping @Sendable (Double) -> Void) {
        self.onProgress = onProgress
        super.init()
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let progress = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        onProgress(progress)
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        // Required delegate method - actual file handling done in async/await
    }
}
