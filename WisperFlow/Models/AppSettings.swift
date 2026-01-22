//
//  AppSettings.swift
//  WisperFlow
//

import Foundation

@Observable
final class AppSettings {
    private static let defaults = UserDefaults.standard

    // Recording settings
    var recordingFormat: RecordingFormat {
        didSet { Self.defaults.set(recordingFormat.rawValue, forKey: Keys.recordingFormat) }
    }

    var audioQuality: AudioQuality {
        didSet { Self.defaults.set(audioQuality.rawValue, forKey: Keys.audioQuality) }
    }

    var recordingsDirectory: URL {
        didSet { Self.defaults.set(recordingsDirectory.path, forKey: Keys.recordingsDirectory) }
    }

    var selectedInputDeviceID: String? {
        didSet { Self.defaults.set(selectedInputDeviceID, forKey: Keys.selectedInputDevice) }
    }

    var audioSource: AudioSource {
        didSet { Self.defaults.set(audioSource.rawValue, forKey: Keys.audioSource) }
    }

    // Transcription settings
    var selectedWhisperModel: String {
        didSet { Self.defaults.set(selectedWhisperModel, forKey: Keys.selectedWhisperModel) }
    }

    var autoTranscribeAfterRecording: Bool {
        didSet { Self.defaults.set(autoTranscribeAfterRecording, forKey: Keys.autoTranscribe) }
    }

    var transcriptionLanguage: String {
        didSet { Self.defaults.set(transcriptionLanguage, forKey: Keys.transcriptionLanguage) }
    }

    // Initial prompt to help recognize specific terms (e.g., English words in Russian speech)
    var transcriptionPrompt: String {
        didSet { Self.defaults.set(transcriptionPrompt, forKey: Keys.transcriptionPrompt) }
    }

    init() {
        let formatRaw = Self.defaults.string(forKey: Keys.recordingFormat) ?? RecordingFormat.m4a.rawValue
        self.recordingFormat = RecordingFormat(rawValue: formatRaw) ?? .m4a

        let qualityRaw = Self.defaults.string(forKey: Keys.audioQuality) ?? AudioQuality.medium.rawValue
        self.audioQuality = AudioQuality(rawValue: qualityRaw) ?? .medium

        if let dirPath = Self.defaults.string(forKey: Keys.recordingsDirectory) {
            self.recordingsDirectory = URL(fileURLWithPath: dirPath)
        } else {
            self.recordingsDirectory = Self.defaultRecordingsDirectory
        }

        self.selectedInputDeviceID = Self.defaults.string(forKey: Keys.selectedInputDevice)

        let audioSourceRaw = Self.defaults.string(forKey: Keys.audioSource) ?? AudioSource.microphone.rawValue
        self.audioSource = AudioSource(rawValue: audioSourceRaw) ?? .microphone

        self.selectedWhisperModel = Self.defaults.string(forKey: Keys.selectedWhisperModel) ?? "base"
        self.autoTranscribeAfterRecording = Self.defaults.bool(forKey: Keys.autoTranscribe)
        self.transcriptionLanguage = Self.defaults.string(forKey: Keys.transcriptionLanguage) ?? "auto"
        self.transcriptionPrompt = Self.defaults.string(forKey: Keys.transcriptionPrompt) ?? ""
    }

    private static var defaultRecordingsDirectory: URL {
        let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let recordingsPath = documentsPath.appendingPathComponent("WisperFlow Recordings", isDirectory: true)

        try? FileManager.default.createDirectory(at: recordingsPath, withIntermediateDirectories: true)

        return recordingsPath
    }

    private enum Keys {
        static let recordingFormat = "recordingFormat"
        static let audioQuality = "audioQuality"
        static let recordingsDirectory = "recordingsDirectory"
        static let selectedInputDevice = "selectedInputDevice"
        static let audioSource = "audioSource"
        static let selectedWhisperModel = "selectedWhisperModel"
        static let autoTranscribe = "autoTranscribeAfterRecording"
        static let transcriptionLanguage = "transcriptionLanguage"
        static let transcriptionPrompt = "transcriptionPrompt"
    }
}
