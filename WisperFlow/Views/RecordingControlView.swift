//
//  RecordingControlView.swift
//  WisperFlow
//

import SwiftUI

struct RecordingControlView: View {
    @Environment(AppState.self) private var appState
    var audioRecorder: AudioRecorder?

    @State private var permissionDenied = false
    @State private var screenCapturePermissionDenied = false

    var body: some View {
        VStack(spacing: 16) {
            // Audio source indicator
            HStack {
                Image(systemName: audioSourceIcon)
                Text(appState.settings.audioSource.displayName)
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            AudioLevelView(level: audioRecorder?.audioLevel ?? 0)
                .frame(height: 40)

            HStack(spacing: 24) {
                Text(formattedDuration)
                    .font(.system(size: 48, weight: .light, design: .monospaced))
                    .foregroundStyle(appState.isRecording ? .red : .primary)
            }

            Button {
                Task {
                    await toggleRecording()
                }
            } label: {
                ZStack {
                    Circle()
                        .fill(appState.isRecording ? Color.red : Color.accentColor)
                        .frame(width: 72, height: 72)

                    if appState.isRecording {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(.white)
                            .frame(width: 24, height: 24)
                    } else {
                        Circle()
                            .fill(.white)
                            .frame(width: 24, height: 24)
                    }
                }
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.space, modifiers: [])

            Text(appState.isRecording ? "Recording... Press Space to stop" : "Press Space to start recording")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .alert("Microphone Access Required", isPresented: $permissionDenied) {
            Button("Open Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                    NSWorkspace.shared.open(url)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("WisperFlow needs microphone access to record audio. Please enable it in System Settings.")
        }
        .alert("Screen Recording Permission Required", isPresented: $screenCapturePermissionDenied) {
            Button("Open Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                    NSWorkspace.shared.open(url)
                }
            }
            Button("Quit App") {
                NSApplication.shared.terminate(nil)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("WisperFlow needs screen recording permission to capture system audio.\n\n1. Click 'Open Settings' and enable WisperFlow\n2. Click 'Quit App'\n3. Restart WisperFlow manually")
        }
    }

    private var audioSourceIcon: String {
        switch appState.settings.audioSource {
        case .microphone:
            return "mic.fill"
        case .systemAudio:
            return "speaker.wave.2.fill"
        case .microphoneAndSystem:
            return "mic.and.signal.meter.fill"
        }
    }

    private var formattedDuration: String {
        let duration = audioRecorder?.duration ?? appState.recordingDuration
        let minutes = Int(duration) / 60
        let seconds = Int(duration) % 60
        let centiseconds = Int((duration.truncatingRemainder(dividingBy: 1)) * 100)
        return String(format: "%02d:%02d.%02d", minutes, seconds, centiseconds)
    }

    private func toggleRecording() async {
        guard let recorder = audioRecorder else { return }

        if appState.isRecording {
            await stopRecording()
        } else {
            await startRecording(with: recorder)
        }
    }

    private func startRecording(with recorder: AudioRecorder) async {
        let audioSource = appState.settings.audioSource

        // Check microphone permission if needed
        if audioSource.includesMicrophone {
            let hasPermission = await recorder.requestMicrophonePermission()
            guard hasPermission else {
                permissionDenied = true
                return
            }
        }

        // For system audio, we skip pre-check and just try to record
        // CGPreflightScreenCaptureAccess can return false even when permission is granted
        // until the app is restarted

        do {
            print("▶️ Calling recorder.startRecording()...")
            try await recorder.startRecording()
            print("✅ Recording started successfully")
            appState.startRecording()

            if let url = recorder.currentRecordingURL {
                appState.updateCurrentSession(audioFileURL: url)
            }
        } catch let error as AudioRecorderError {
            print("❌ AudioRecorderError: \(error)")
            if case .noDisplayAvailable = error {
                // This likely means permission was denied
                screenCapturePermissionDenied = true
            } else {
                appState.showError("Failed to start recording: \(error.localizedDescription)")
            }
        } catch let error as NSError {
            print("❌ NSError: domain=\(error.domain), code=\(error.code)")
            print("❌ NSError description: \(error.localizedDescription)")
            print("❌ NSError userInfo: \(error.userInfo)")
            // ScreenCaptureKit errors for permission denied
            // SCStreamError code 1 = "attempting to capture content that is not allowed"
            if error.domain == "com.apple.ScreenCaptureKit.SCStreamErrorDomain" ||
               error.code == -3801 || // kCGErrorNotImplemented (often permission related)
               error.localizedDescription.lowercased().contains("not allowed") {
                screenCapturePermissionDenied = true
            } else {
                appState.showError("Failed to start recording: \(error.localizedDescription)")
            }
        } catch {
            print("❌ Unknown error: \(error)")
            print("❌ Error type: \(type(of: error))")
            // Check if this is a screen capture permission error
            let errorString = error.localizedDescription.lowercased()
            if errorString.contains("permission") || errorString.contains("authorized") ||
               errorString.contains("screen") || errorString.contains("not allowed") {
                screenCapturePermissionDenied = true
            } else {
                appState.showError("Failed to start recording: \(error.localizedDescription)")
            }
        }
    }

    private func stopRecording() async {
        guard let recorder = audioRecorder else { return }

        if let url = await recorder.stopRecording() {
            appState.updateCurrentSession(audioFileURL: url)
        }

        appState.stopRecording()
    }
}

#Preview {
    RecordingControlView()
        .environment(AppState())
        .frame(width: 400, height: 300)
}
