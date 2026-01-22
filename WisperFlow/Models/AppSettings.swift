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

    // Claude API settings
    var claudeModel: ClaudeModel {
        didSet { Self.defaults.set(claudeModel.rawValue, forKey: Keys.claudeModel) }
    }

    var summaryStyle: SummaryStyle {
        didSet { Self.defaults.set(summaryStyle.rawValue, forKey: Keys.summaryStyle) }
    }

    var summaryLanguage: String {
        didSet { Self.defaults.set(summaryLanguage, forKey: Keys.summaryLanguage) }
    }

    // Custom prompts for summary generation (empty = use defaults)
    var summarySystemPrompt: String {
        didSet { Self.defaults.set(summarySystemPrompt, forKey: Keys.summarySystemPrompt) }
    }

    var summaryUserPrompt: String {
        didSet { Self.defaults.set(summaryUserPrompt, forKey: Keys.summaryUserPrompt) }
    }

    // Cached to avoid repeated keychain queries during UI rendering
    private(set) var hasClaudeAPIKey: Bool = false

    func refreshClaudeAPIKeyStatus() {
        hasClaudeAPIKey = KeychainService.hasKey(.claudeAPIKey)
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

        // Claude settings
        let claudeModelRaw = Self.defaults.string(forKey: Keys.claudeModel) ?? ClaudeModel.claude35Sonnet.rawValue
        self.claudeModel = ClaudeModel(rawValue: claudeModelRaw) ?? .claude35Sonnet
        let summaryStyleRaw = Self.defaults.string(forKey: Keys.summaryStyle) ?? SummaryStyle.concise.rawValue
        self.summaryStyle = SummaryStyle(rawValue: summaryStyleRaw) ?? .concise
        self.summaryLanguage = Self.defaults.string(forKey: Keys.summaryLanguage) ?? "auto"
        self.summarySystemPrompt = Self.defaults.string(forKey: Keys.summarySystemPrompt) ?? ""
        self.summaryUserPrompt = Self.defaults.string(forKey: Keys.summaryUserPrompt) ?? ""

        // Check API key status (cached to avoid repeated keychain queries)
        self.hasClaudeAPIKey = KeychainService.hasKey(.claudeAPIKey)
    }

    private static var defaultRecordingsDirectory: URL {
        // Use Application Support directory for sandboxed app (always writable)
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let recordingsPath = appSupport.appendingPathComponent("WisperFlow/Recordings", isDirectory: true)

        try? FileManager.default.createDirectory(at: recordingsPath, withIntermediateDirectories: true)

        return recordingsPath
    }

    /// Validates that the recordings directory is writable, falls back to default if not
    func validateRecordingsDirectory() -> URL {
        // Test if the saved directory is writable
        let testFile = recordingsDirectory.appendingPathComponent(".write_test")
        do {
            try "test".write(to: testFile, atomically: true, encoding: .utf8)
            try FileManager.default.removeItem(at: testFile)
            return recordingsDirectory
        } catch {
            // Directory not writable (sandbox restriction), use default
            return Self.defaultRecordingsDirectory
        }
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
        static let claudeModel = "claudeModel"
        static let summaryStyle = "summaryStyle"
        static let summaryLanguage = "summaryLanguage"
        static let summarySystemPrompt = "summarySystemPrompt"
        static let summaryUserPrompt = "summaryUserPrompt"
    }
}
