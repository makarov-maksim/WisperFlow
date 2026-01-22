//
//  RecordingControlView.swift
//  WisperFlow
//

import SwiftUI

/// Compact recording toolbar for the top of the window
struct RecordingToolbar: View {
    @Environment(AppState.self) private var appState
    var audioRecorder: AudioRecorder?

    @State private var permissionDenied = false
    @State private var screenCapturePermissionDenied = false

    var body: some View {
        HStack(spacing: 16) {
            // Record button
            Button {
                Task {
                    await toggleRecording()
                }
            } label: {
                ZStack {
                    Circle()
                        .fill(appState.isRecording ? Color.red : Color.accentColor)
                        .frame(width: 32, height: 32)

                    if appState.isRecording {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(.white)
                            .frame(width: 12, height: 12)
                    } else {
                        Circle()
                            .fill(.white)
                            .frame(width: 10, height: 10)
                    }
                }
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.space, modifiers: [])
            .help(appState.isRecording ? "Stop Recording (Space)" : "Start Recording (Space)")

            // Duration
            Text(formattedDuration)
                .font(.system(size: 18, weight: .medium, design: .monospaced))
                .foregroundStyle(appState.isRecording ? .red : .primary)
                .frame(width: 90)

            // Audio level meter
            AudioLevelView(level: audioRecorder?.audioLevel ?? 0)
                .frame(width: 120, height: 20)

            // Audio source
            HStack(spacing: 4) {
                Image(systemName: audioSourceIcon)
                Text(appState.settings.audioSource.displayName)
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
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
        return String(format: "%02d:%02d", minutes, seconds)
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

        if audioSource.includesMicrophone {
            let hasPermission = await recorder.requestMicrophonePermission()
            guard hasPermission else {
                permissionDenied = true
                return
            }
        }

        do {
            try await recorder.startRecording()
            appState.startRecording()

            if let url = recorder.currentRecordingURL {
                appState.updateCurrentSession(audioFileURL: url)
            }
        } catch let error as AudioRecorderError {
            if case .noDisplayAvailable = error {
                screenCapturePermissionDenied = true
            } else {
                appState.showError("Failed to start recording: \(error.localizedDescription)")
            }
        } catch let error as NSError {
            if error.domain == "com.apple.ScreenCaptureKit.SCStreamErrorDomain" ||
               error.code == -3801 ||
               error.localizedDescription.lowercased().contains("not allowed") {
                screenCapturePermissionDenied = true
            } else {
                appState.showError("Failed to start recording: \(error.localizedDescription)")
            }
        } catch {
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

        let duration = recorder.duration

        if let url = await recorder.stopRecording() {
            appState.updateCurrentSession(audioFileURL: url)
        }

        appState.stopRecording(duration: duration)
    }
}

/// Ultra-compact recording toolbar for the window's title bar
struct RecordingToolbarCompact: View {
    @Environment(AppState.self) private var appState
    var audioRecorder: AudioRecorder?

    @State private var permissionDenied = false
    @State private var screenCapturePermissionDenied = false

    var body: some View {
        HStack {
            Spacer()

            HStack(spacing: 12) {
                // Record button
                Button {
                    Task {
                        await toggleRecording()
                    }
                } label: {
                    ZStack {
                        Circle()
                            .fill(appState.isRecording ? Color.red : Color.accentColor)
                            .frame(width: 24, height: 24)

                        if appState.isRecording {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(.white)
                                .frame(width: 8, height: 8)
                        } else {
                            Circle()
                                .fill(.white)
                                .frame(width: 8, height: 8)
                        }
                    }
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.space, modifiers: [])
                .help(appState.isRecording ? "Stop Recording (Space)" : "Start Recording (Space)")

                // Duration
                Text(formattedDuration)
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundStyle(appState.isRecording ? .red : .secondary)

                // Audio level (mini)
                AudioLevelMini(level: audioRecorder?.audioLevel ?? 0)
                    .frame(width: 60, height: 12)

                // Audio source icon
                Image(systemName: audioSourceIcon)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help(appState.settings.audioSource.displayName)
            }
            .padding(.horizontal, 16)
        }
        .frame(maxWidth: .infinity)
        .alert("Microphone Access Required", isPresented: $permissionDenied) {
            Button("Open Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                    NSWorkspace.shared.open(url)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("WisperFlow needs microphone access to record audio.")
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
            Text("WisperFlow needs screen recording permission to capture system audio.")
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
        return String(format: "%02d:%02d", minutes, seconds)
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

        if audioSource.includesMicrophone {
            let hasPermission = await recorder.requestMicrophonePermission()
            guard hasPermission else {
                permissionDenied = true
                return
            }
        }

        do {
            try await recorder.startRecording()
            appState.startRecording()

            if let url = recorder.currentRecordingURL {
                appState.updateCurrentSession(audioFileURL: url)
            }
        } catch let error as AudioRecorderError {
            if case .noDisplayAvailable = error {
                screenCapturePermissionDenied = true
            } else {
                appState.showError("Failed to start recording: \(error.localizedDescription)")
            }
        } catch let error as NSError {
            if error.domain == "com.apple.ScreenCaptureKit.SCStreamErrorDomain" ||
               error.code == -3801 ||
               error.localizedDescription.lowercased().contains("not allowed") {
                screenCapturePermissionDenied = true
            } else {
                appState.showError("Failed to start recording: \(error.localizedDescription)")
            }
        } catch {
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

        let duration = recorder.duration

        if let url = await recorder.stopRecording() {
            appState.updateCurrentSession(audioFileURL: url)
        }

        appState.stopRecording(duration: duration)
    }
}

/// Mini audio level indicator for compact toolbar
struct AudioLevelMini: View {
    let level: Float

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.secondary.opacity(0.2))

                RoundedRectangle(cornerRadius: 2)
                    .fill(level > 0.7 ? Color.red : (level > 0.4 ? Color.orange : Color.green))
                    .frame(width: geometry.size.width * CGFloat(level))
            }
        }
    }
}

#Preview {
    RecordingToolbarCompact()
        .environment(AppState())
        .padding()
}
