//
//  AppState.swift
//  WisperFlow
//

import Foundation
import SwiftUI

@Observable
@MainActor
final class AppState {
    // Settings
    var settings = AppSettings()

    // Recording state
    var isRecording = false
    var currentSession: RecordingSession?
    var recordingDuration: TimeInterval = 0
    var audioLevel: Float = 0

    // Recordings history
    var recordings: [RecordingSession] = []

    // Transcriptions storage
    var transcriptions: [TranscriptResult] = []

    // UI state
    var selectedRecordingID: UUID?
    var showSettings = false

    var selectedRecording: RecordingSession? {
        guard let id = selectedRecordingID else { return nil }
        return recordings.first { $0.id == id }
    }
    var errorMessage: String?
    var showError = false

    // Transcription state
    var isTranscribing = false
    var transcriptionProgress: Double = 0

    private let recordingsKey = "savedRecordings"
    private let transcriptionsKey = "savedTranscriptions"

    init() {
        loadRecordings()
        loadTranscriptions()
    }

    func startRecording() {
        let session = RecordingSession()
        currentSession = session
        isRecording = true
        recordingDuration = 0
        audioLevel = 0
    }

    func stopRecording(duration: TimeInterval? = nil) {
        guard var session = currentSession else { return }
        session.endedAt = Date()
        session.duration = duration ?? recordingDuration

        recordings.insert(session, at: 0)
        saveRecordings()

        // Auto-select the new recording
        selectedRecordingID = session.id

        currentSession = nil
        isRecording = false
        recordingDuration = 0
        audioLevel = 0
    }

    func renameRecording(_ recording: RecordingSession, to newTitle: String) {
        guard let index = recordings.firstIndex(where: { $0.id == recording.id }) else { return }
        recordings[index].title = newTitle
        saveRecordings()
    }

    func deleteRecording(_ recording: RecordingSession) {
        if let url = recording.audioFileURL {
            try? FileManager.default.removeItem(at: url)
        }

        // Delete associated transcription
        deleteTranscription(for: recording.id)

        recordings.removeAll { $0.id == recording.id }
        saveRecordings()

        if selectedRecordingID == recording.id {
            selectedRecordingID = nil
        }
    }

    func updateCurrentSession(audioFileURL: URL) {
        currentSession?.audioFileURL = audioFileURL
    }

    func showError(_ message: String) {
        errorMessage = message
        showError = true
    }

    // MARK: - Persistence

    private func saveRecordings() {
        if let encoded = try? JSONEncoder().encode(recordings) {
            UserDefaults.standard.set(encoded, forKey: recordingsKey)
        }
    }

    private func loadRecordings() {
        guard let data = UserDefaults.standard.data(forKey: recordingsKey),
              let decoded = try? JSONDecoder().decode([RecordingSession].self, from: data) else {
            return
        }
        recordings = decoded
    }

    // MARK: - Transcription Persistence

    func saveTranscription(_ result: TranscriptResult, for recording: RecordingSession) {
        // Remove existing transcription for this recording if any
        transcriptions.removeAll { $0.recordingID == recording.id }

        // Add new transcription
        transcriptions.append(result)
        saveTranscriptions()

        // Update recording's transcriptionID
        if let index = recordings.firstIndex(where: { $0.id == recording.id }) {
            recordings[index].transcriptionID = result.id
            saveRecordings()
        }
    }

    func getTranscription(for recordingID: UUID) -> TranscriptResult? {
        transcriptions.first { $0.recordingID == recordingID }
    }

    func deleteTranscription(for recordingID: UUID) {
        transcriptions.removeAll { $0.recordingID == recordingID }
        saveTranscriptions()

        // Clear transcriptionID from recording
        if let index = recordings.firstIndex(where: { $0.id == recordingID }) {
            recordings[index].transcriptionID = nil
            saveRecordings()
        }
    }

    private func saveTranscriptions() {
        if let encoded = try? JSONEncoder().encode(transcriptions) {
            UserDefaults.standard.set(encoded, forKey: transcriptionsKey)
        }
    }

    private func loadTranscriptions() {
        guard let data = UserDefaults.standard.data(forKey: transcriptionsKey),
              let decoded = try? JSONDecoder().decode([TranscriptResult].self, from: data) else {
            return
        }
        transcriptions = decoded
    }
}

enum RecordingState {
    case idle
    case recording
    case paused

    var displayText: String {
        switch self {
        case .idle: return "Ready"
        case .recording: return "Recording"
        case .paused: return "Paused"
        }
    }
}
