//
//  RecordingSession.swift
//  WisperFlow
//

import Foundation

struct RecordingSession: Identifiable, Codable, Hashable {
    let id: UUID
    let createdAt: Date
    var endedAt: Date?
    var audioFileURL: URL?
    var duration: TimeInterval
    var title: String
    var transcriptionID: UUID?

    var isRecording: Bool {
        endedAt == nil
    }

    var formattedDuration: String {
        let minutes = Int(duration) / 60
        let seconds = Int(duration) % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }

    var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: createdAt)
    }

    init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        endedAt: Date? = nil,
        audioFileURL: URL? = nil,
        duration: TimeInterval = 0,
        title: String = "",
        transcriptionID: UUID? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.endedAt = endedAt
        self.audioFileURL = audioFileURL
        self.duration = duration
        self.title = title.isEmpty ? "Recording \(Self.dateFormatter.string(from: createdAt))" : title
        self.transcriptionID = transcriptionID
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()
}

enum RecordingFormat: String, Codable, CaseIterable {
    case wav = "wav"
    case m4a = "m4a"

    var displayName: String {
        switch self {
        case .wav: return "WAV (Uncompressed)"
        case .m4a: return "M4A (Compressed)"
        }
    }

    var fileExtension: String {
        rawValue
    }
}

enum AudioQuality: String, Codable, CaseIterable {
    case low
    case medium
    case high

    var sampleRate: Double {
        switch self {
        case .low: return 16000
        case .medium: return 44100
        case .high: return 48000
        }
    }

    var displayName: String {
        switch self {
        case .low: return "Low (16 kHz)"
        case .medium: return "Medium (44.1 kHz)"
        case .high: return "High (48 kHz)"
        }
    }
}

enum AudioSource: String, Codable, CaseIterable {
    case microphone
    case systemAudio
    case microphoneAndSystem

    var displayName: String {
        switch self {
        case .microphone: return "Microphone Only"
        case .systemAudio: return "System Audio Only"
        case .microphoneAndSystem: return "Microphone + System Audio"
        }
    }

    var description: String {
        switch self {
        case .microphone: return "Record from your microphone"
        case .systemAudio: return "Record audio from apps (conferences, media)"
        case .microphoneAndSystem: return "Record both your voice and app audio"
        }
    }

    var includesMicrophone: Bool {
        self == .microphone || self == .microphoneAndSystem
    }

    var includesSystemAudio: Bool {
        self == .systemAudio || self == .microphoneAndSystem
    }
}
