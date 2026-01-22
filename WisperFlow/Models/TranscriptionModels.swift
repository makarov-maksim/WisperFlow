//
//  TranscriptionModels.swift
//  WisperFlow
//

import Foundation

enum WhisperModel: String, Codable, CaseIterable, Identifiable {
    case tiny = "tiny"
    case base = "base"
    case small = "small"
    case medium = "medium"
    case large = "large"
    case turbo = "turbo"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .tiny: return "Tiny"
        case .base: return "Base"
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        case .turbo: return "Turbo"
        }
    }

    var description: String {
        switch self {
        case .tiny: return "Fastest, lowest quality (~75MB)"
        case .base: return "Fast, basic quality (~140MB)"
        case .small: return "Balanced speed/quality (~460MB)"
        case .medium: return "Good quality, slower (~1.5GB)"
        case .large: return "Best quality, slowest (~3GB)"
        case .turbo: return "Optimized for speed (~800MB)"
        }
    }

    var approximateSizeMB: Int {
        switch self {
        case .tiny: return 75
        case .base: return 140
        case .small: return 460
        case .medium: return 1500
        case .large: return 3000
        case .turbo: return 800
        }
    }

    var recommendedForIntel: Bool {
        switch self {
        case .tiny, .base, .small, .medium: return true
        case .large, .turbo: return false
        }
    }
}

struct TranscriptResult: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let recordingID: UUID
    let createdAt: Date
    let modelUsed: String
    let language: String
    let text: String
    let segments: [TranscriptSegment]
    let processingDuration: TimeInterval
    var summary: String?
    var summaryCreatedAt: Date?

    nonisolated init(
        id: UUID = UUID(),
        recordingID: UUID,
        createdAt: Date = Date(),
        modelUsed: String,
        language: String,
        text: String,
        segments: [TranscriptSegment],
        processingDuration: TimeInterval,
        summary: String? = nil,
        summaryCreatedAt: Date? = nil
    ) {
        self.id = id
        self.recordingID = recordingID
        self.createdAt = createdAt
        self.modelUsed = modelUsed
        self.language = language
        self.text = text
        self.segments = segments
        self.processingDuration = processingDuration
        self.summary = summary
        self.summaryCreatedAt = summaryCreatedAt
    }
}

struct TranscriptSegment: Identifiable, Codable, Hashable, Sendable {
    let id: Int
    let startTime: TimeInterval
    let endTime: TimeInterval
    let text: String

    nonisolated init(id: Int, startTime: TimeInterval, endTime: TimeInterval, text: String) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.text = text
    }

    var formattedTimeRange: String {
        "\(formatTime(startTime)) --> \(formatTime(endTime))"
    }

    private func formatTime(_ time: TimeInterval) -> String {
        let hours = Int(time) / 3600
        let minutes = (Int(time) % 3600) / 60
        let seconds = Int(time) % 60
        let milliseconds = Int((time.truncatingRemainder(dividingBy: 1)) * 1000)
        return String(format: "%02d:%02d:%02d,%03d", hours, minutes, seconds, milliseconds)
    }
}

struct TranscriptionSettings: Codable {
    var model: WhisperModel
    var language: String
    var translateToEnglish: Bool
    var enableTimestamps: Bool
    var wordTimestamps: Bool

    static var `default`: TranscriptionSettings {
        TranscriptionSettings(
            model: .base,
            language: "auto",
            translateToEnglish: false,
            enableTimestamps: true,
            wordTimestamps: false
        )
    }
}

enum TranscriptionState: Equatable {
    case idle
    case loadingModel(progress: Double)
    case transcribing(progress: Double)
    case completed(TranscriptResult)
    case failed(String)

    var isProcessing: Bool {
        switch self {
        case .loadingModel, .transcribing:
            return true
        default:
            return false
        }
    }

    var progress: Double {
        switch self {
        case .loadingModel(let progress), .transcribing(let progress):
            return progress
        case .completed:
            return 1.0
        default:
            return 0.0
        }
    }

    var statusText: String {
        switch self {
        case .idle:
            return "Ready"
        case .loadingModel(let progress):
            return "Loading model... \(Int(progress * 100))%"
        case .transcribing(let progress):
            return "Transcribing... \(Int(progress * 100))%"
        case .completed:
            return "Completed"
        case .failed(let error):
            return "Error: \(error)"
        }
    }
}

enum TranscriptionError: LocalizedError {
    case modelNotFound
    case modelLoadFailed(Error)
    case transcriptionFailed(Error)
    case audioFileNotFound
    case unsupportedArchitecture
    case cancelled

    var errorDescription: String? {
        switch self {
        case .modelNotFound:
            return "Whisper model not found. Please download it first."
        case .modelLoadFailed(let error):
            return "Failed to load model: \(error.localizedDescription)"
        case .transcriptionFailed(let error):
            return "Transcription failed: \(error.localizedDescription)"
        case .audioFileNotFound:
            return "Audio file not found."
        case .unsupportedArchitecture:
            return "This architecture is not supported for transcription."
        case .cancelled:
            return "Transcription was cancelled."
        }
    }
}

struct ModelInfo: Identifiable {
    let id: String
    let model: WhisperModel
    var isDownloaded: Bool
    var downloadProgress: Double
    var sizeOnDisk: Int64?

    var formattedSize: String {
        if let size = sizeOnDisk {
            return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
        }
        return "~\(model.approximateSizeMB) MB"
    }
}

enum ExportFormat: String, CaseIterable, Identifiable {
    case txt = "txt"
    case srt = "srt"
    case vtt = "vtt"
    case json = "json"
    case markdown = "md"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .txt: return "Plain Text (.txt)"
        case .srt: return "SubRip Subtitle (.srt)"
        case .vtt: return "WebVTT (.vtt)"
        case .json: return "JSON (.json)"
        case .markdown: return "Markdown (.md)"
        }
    }

    var fileExtension: String { rawValue }
}
