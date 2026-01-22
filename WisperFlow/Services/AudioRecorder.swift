//
//  AudioRecorder.swift
//  WisperFlow
//

import Foundation
@preconcurrency import AVFoundation
import ScreenCaptureKit
import CoreMedia
import Combine

@Observable
@MainActor
final class AudioRecorder: NSObject {
    // Microphone capture
    private var audioEngine: AVAudioEngine?
    private var audioFile: AVAudioFile?
    private var recordingURL: URL?

    // System audio capture
    private var systemStream: SCStream?
    private var systemAudioSamples: [(CMSampleBuffer, Date)] = []

    var isRecording = false
    var audioLevel: Float = 0
    var duration: TimeInterval = 0
    var error: Error?

    private var durationTimer: Timer?
    private var startTime: Date?

    private let settings: AppSettings
    private var currentAudioSource: AudioSource = .microphone

    init(settings: AppSettings) {
        self.settings = settings
        super.init()
    }

    var currentRecordingURL: URL? {
        recordingURL
    }

    // MARK: - Permissions

    func requestMicrophonePermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    func checkMicrophonePermission() -> Bool {
        AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }

    func requestScreenCapturePermission() -> Bool {
        // CGRequestScreenCaptureAccess triggers the permission dialog if not yet granted
        // and returns the current authorization status
        CGRequestScreenCaptureAccess()
        return CGPreflightScreenCaptureAccess()
    }

    func checkScreenCapturePermission() -> Bool {
        // CGPreflightScreenCaptureAccess checks without triggering a dialog
        CGPreflightScreenCaptureAccess()
    }

    /// More reliable permission check using ScreenCaptureKit directly
    func checkScreenCapturePermissionAsync() async -> Bool {
        do {
            // Try to get shareable content - this will fail if permission is denied
            _ = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            return true
        } catch {
            return false
        }
    }

    // MARK: - Recording

    func startRecording() async throws {
        guard !isRecording else { return }

        currentAudioSource = settings.audioSource
        print("🎙️ Starting recording with source: \(currentAudioSource)")

        switch currentAudioSource {
        case .microphone:
            print("🎙️ Using microphone recording")
            try startMicrophoneRecording()
        case .systemAudio:
            print("🎙️ Using system audio recording")
            try await startSystemAudioRecording()
        case .microphoneAndSystem:
            print("🎙️ Using combined recording")
            try await startCombinedRecording()
        }

        isRecording = true
        startTime = Date()
        duration = 0

        durationTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let startTime = self.startTime else { return }
                self.duration = Date().timeIntervalSince(startTime)
            }
        }
    }

    func stopRecording() async -> URL? {
        guard isRecording else { return nil }

        durationTimer?.invalidate()
        durationTimer = nil

        switch currentAudioSource {
        case .microphone:
            stopMicrophoneRecording()
        case .systemAudio:
            await stopSystemAudioRecording()
        case .microphoneAndSystem:
            await stopCombinedRecording()
        }

        audioFile = nil
        isRecording = false
        audioLevel = 0

        let url = recordingURL
        recordingURL = nil
        startTime = nil

        return url
    }

    // MARK: - Microphone Recording

    private func startMicrophoneRecording() throws {
        let audioEngine = AVAudioEngine()
        self.audioEngine = audioEngine

        let inputNode = audioEngine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)

        let recordingURL = generateRecordingURL()
        self.recordingURL = recordingURL

        let audioFile: AVAudioFile
        do {
            audioFile = try createAudioFile(at: recordingURL, format: inputFormat, channels: 1)
        } catch {
            self.error = error
            throw error
        }
        self.audioFile = audioFile

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
            Task { @MainActor [weak self] in
                self?.processAudioBuffer(buffer)
            }

            do {
                try audioFile.write(from: buffer)
            } catch {
                Task { @MainActor [weak self] in
                    self?.error = error
                }
            }
        }

        do {
            try audioEngine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            self.error = error
            throw error
        }
    }

    private func stopMicrophoneRecording() {
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        audioEngine = nil
    }

    // MARK: - System Audio Recording

    private func startSystemAudioRecording() async throws {
        // Request screen capture permission - this triggers the system dialog
        // and adds the app to the Screen Recording list in System Settings
        let preflightResult = CGPreflightScreenCaptureAccess()
        print("🔐 CGPreflightScreenCaptureAccess: \(preflightResult)")

        if !preflightResult {
            print("🔐 Requesting screen capture access...")
            let requestResult = CGRequestScreenCaptureAccess()
            print("🔐 CGRequestScreenCaptureAccess returned: \(requestResult)")
            try? await Task.sleep(nanoseconds: 500_000_000)
        }

        print("🎬 Fetching SCShareableContent...")
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            print("✅ SCShareableContent fetched: \(content.displays.count) displays, \(content.windows.count) windows")
        } catch {
            print("❌ SCShareableContent error: \(error)")
            print("❌ Error type: \(type(of: error))")
            print("❌ Error localizedDescription: \(error.localizedDescription)")
            if let nsError = error as NSError? {
                print("❌ NSError domain: \(nsError.domain), code: \(nsError.code)")
                print("❌ NSError userInfo: \(nsError.userInfo)")
            }
            throw error
        }

        guard let display = content.displays.first else {
            throw AudioRecorderError.noDisplayAvailable
        }

        let filter = SCContentFilter(display: display, excludingWindows: [])

        let streamConfig = SCStreamConfiguration()
        streamConfig.capturesAudio = true
        streamConfig.excludesCurrentProcessAudio = true
        streamConfig.sampleRate = Int(settings.audioQuality.sampleRate)
        streamConfig.channelCount = 2

        // Minimize video capture
        streamConfig.width = 2
        streamConfig.height = 2
        streamConfig.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        streamConfig.showsCursor = false

        let stream = SCStream(filter: filter, configuration: streamConfig, delegate: self)
        self.systemStream = stream

        let recordingURL = generateRecordingURL()
        self.recordingURL = recordingURL

        let audioFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: settings.audioQuality.sampleRate,
            channels: 2,
            interleaved: false
        )!

        audioFile = try createAudioFile(at: recordingURL, format: audioFormat, channels: 2)

        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: .global(qos: .userInitiated))
        // Add output for video to prevent "stream output NOT found" errors
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: .global(qos: .background))
        try await stream.startCapture()
    }

    private func stopSystemAudioRecording() async {
        do {
            try await systemStream?.stopCapture()
        } catch {
            print("Error stopping system audio stream: \(error)")
        }
        systemStream = nil
    }

    // MARK: - Combined Recording

    private func startCombinedRecording() async throws {
        // Request screen capture permission
        let preflightResult = CGPreflightScreenCaptureAccess()
        print("🔐 [Combined] CGPreflightScreenCaptureAccess: \(preflightResult)")

        if !preflightResult {
            print("🔐 [Combined] Requesting screen capture access...")
            CGRequestScreenCaptureAccess()
            try? await Task.sleep(nanoseconds: 500_000_000)
        }

        // Start system audio capture
        print("🎬 [Combined] Fetching SCShareableContent...")
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            print("✅ [Combined] Got \(content.displays.count) displays, \(content.windows.count) windows")
        } catch {
            print("❌ [Combined] SCShareableContent failed: \(error)")
            throw error
        }

        guard let display = content.displays.first else {
            throw AudioRecorderError.noDisplayAvailable
        }

        let filter = SCContentFilter(display: display, excludingWindows: [])

        let streamConfig = SCStreamConfiguration()
        streamConfig.capturesAudio = true
        streamConfig.excludesCurrentProcessAudio = true
        streamConfig.sampleRate = Int(settings.audioQuality.sampleRate)
        streamConfig.channelCount = 2

        streamConfig.width = 2
        streamConfig.height = 2
        streamConfig.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        streamConfig.showsCursor = false

        // Also include microphone in the stream
        streamConfig.captureMicrophone = true

        let stream = SCStream(filter: filter, configuration: streamConfig, delegate: self)
        self.systemStream = stream

        let recordingURL = generateRecordingURL()
        self.recordingURL = recordingURL

        let audioFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: settings.audioQuality.sampleRate,
            channels: 2,
            interleaved: false
        )!

        audioFile = try createAudioFile(at: recordingURL, format: audioFormat, channels: 2)

        // Add output for system audio
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: .global(qos: .userInitiated))
        // Add output for microphone audio (required when captureMicrophone = true)
        try stream.addStreamOutput(self, type: .microphone, sampleHandlerQueue: .global(qos: .userInitiated))
        // Add output for video to prevent "stream output NOT found" errors (we ignore video frames)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: .global(qos: .background))
        try await stream.startCapture()
    }

    private func stopCombinedRecording() async {
        do {
            try await systemStream?.stopCapture()
        } catch {
            print("Error stopping combined stream: \(error)")
        }
        systemStream = nil
    }

    // MARK: - Input Devices

    func getAvailableInputDevices() -> [AVCaptureDevice] {
        let discoverySession = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external],
            mediaType: .audio,
            position: .unspecified
        )
        return discoverySession.devices
    }

    // MARK: - Private Methods

    private func generateRecordingURL() -> URL {
        let fileName = "recording_\(Date().timeIntervalSince1970).\(settings.recordingFormat.fileExtension)"
        return settings.recordingsDirectory.appendingPathComponent(fileName)
    }

    private func createAudioFile(at url: URL, format: AVAudioFormat, channels: Int) throws -> AVAudioFile {
        let fileSettings: [String: Any]

        switch settings.recordingFormat {
        case .wav:
            fileSettings = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: settings.audioQuality.sampleRate,
                AVNumberOfChannelsKey: channels,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false
            ]
        case .m4a:
            fileSettings = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: settings.audioQuality.sampleRate,
                AVNumberOfChannelsKey: channels,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ]
        }

        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        return try AVAudioFile(
            forWriting: url,
            settings: fileSettings,
            commonFormat: format.commonFormat,
            interleaved: format.isInterleaved
        )
    }

    private nonisolated func processAudioBuffer(_ buffer: AVAudioPCMBuffer) {
        guard let channelData = buffer.floatChannelData?[0] else { return }

        let frameLength = Int(buffer.frameLength)
        var sum: Float = 0

        for i in 0..<frameLength {
            let sample = channelData[i]
            sum += sample * sample
        }

        let rms = sqrt(sum / Float(frameLength))
        let level = 20 * log10(max(rms, 0.000001))
        let normalizedLevel = max(0, min(1, (level + 60) / 60))

        Task { @MainActor [weak self] in
            self?.audioLevel = normalizedLevel
        }
    }

    private nonisolated func processSystemAudioSampleBuffer(_ sampleBuffer: CMSampleBuffer) {
        guard let dataBuffer = sampleBuffer.dataBuffer else { return }

        var length = 0
        var dataPointer: UnsafeMutablePointer<Int8>?
        CMBlockBufferGetDataPointer(dataBuffer, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &dataPointer)

        guard let data = dataPointer else { return }

        let floatCount = length / MemoryLayout<Float>.size
        let floatData = data.withMemoryRebound(to: Float.self, capacity: floatCount) { ptr in
            Array(UnsafeBufferPointer(start: ptr, count: floatCount))
        }

        var sum: Float = 0
        for sample in floatData {
            sum += sample * sample
        }

        let rms = sqrt(sum / Float(max(floatCount, 1)))
        let level = 20 * log10(max(rms, 0.000001))
        let normalizedLevel = max(0, min(1, (level + 60) / 60))

        Task { @MainActor [weak self] in
            self?.audioLevel = normalizedLevel
        }
    }
}

// MARK: - SCStreamDelegate

extension AudioRecorder: SCStreamDelegate {
    nonisolated func stream(_ stream: SCStream, didStopWithError error: any Error) {
        Task { @MainActor [weak self] in
            self?.error = error
            self?.isRecording = false
        }
    }
}

// MARK: - SCStreamOutput

extension AudioRecorder: SCStreamOutput {
    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        // Handle both system audio and microphone audio
        guard type == .audio || type == .microphone else { return }

        processSystemAudioSampleBuffer(sampleBuffer)

        // Convert CMSampleBuffer to AVAudioPCMBuffer
        guard let pcmBuffer = createPCMBuffer(from: sampleBuffer) else {
            return
        }

        let inputFormat = pcmBuffer.format

        // Write to file on main actor - wrap buffer for Sendable compliance
        let bufferWrapper = SendableBufferWrapper(buffer: pcmBuffer, format: inputFormat)
        Task { @MainActor [weak self] in
            guard let self = self, let audioFile = self.audioFile else { return }
            self.writeBufferToFile(bufferWrapper.buffer, inputFormat: bufferWrapper.format, to: audioFile)
        }
    }

    /// Convert CMSampleBuffer to AVAudioPCMBuffer correctly
    private nonisolated func createPCMBuffer(from sampleBuffer: CMSampleBuffer) -> AVAudioPCMBuffer? {
        guard let formatDescription = sampleBuffer.formatDescription,
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(formatDescription) else {
            return nil
        }

        let frameCount = AVAudioFrameCount(sampleBuffer.numSamples)
        guard frameCount > 0 else { return nil }

        // Create a non-interleaved format for the output buffer (easier to work with)
        guard let outputFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: asbd.pointee.mSampleRate,
            channels: asbd.pointee.mChannelsPerFrame,
            interleaved: false
        ) else {
            return nil
        }

        guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: frameCount) else {
            return nil
        }
        outputBuffer.frameLength = frameCount

        // Get the audio data from the sample buffer
        guard let dataBuffer = sampleBuffer.dataBuffer else { return nil }

        var length = 0
        var dataPointer: UnsafeMutablePointer<Int8>?
        let status = CMBlockBufferGetDataPointer(dataBuffer, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &dataPointer)

        guard status == kCMBlockBufferNoErr, let data = dataPointer else { return nil }

        let channelCount = Int(asbd.pointee.mChannelsPerFrame)
        let isSourceInterleaved = (asbd.pointee.mFormatFlags & kAudioFormatFlagIsNonInterleaved) == 0

        guard let destChannels = outputBuffer.floatChannelData else { return nil }

        if isSourceInterleaved {
            // Source is interleaved: LRLRLRLR...
            // Need to deinterleave to separate channels
            let srcFloats = data.withMemoryRebound(to: Float.self, capacity: Int(frameCount) * channelCount) { $0 }

            for frame in 0..<Int(frameCount) {
                for channel in 0..<channelCount {
                    destChannels[channel][frame] = srcFloats[frame * channelCount + channel]
                }
            }
        } else {
            // Source is non-interleaved: LLL...RRR...
            // Copy each channel directly
            let bytesPerChannel = Int(frameCount) * MemoryLayout<Float>.size
            for channel in 0..<channelCount {
                let srcOffset = channel * bytesPerChannel
                if srcOffset + bytesPerChannel <= length {
                    memcpy(destChannels[channel], data.advanced(by: srcOffset), bytesPerChannel)
                }
            }
        }

        return outputBuffer
    }
}

// Wrapper to pass AVAudioPCMBuffer across actor boundaries
private struct SendableBufferWrapper: @unchecked Sendable {
    let buffer: AVAudioPCMBuffer
    let format: AVAudioFormat
}

extension AudioRecorder {
    @MainActor
    private func writeBufferToFile(_ inputBuffer: AVAudioPCMBuffer, inputFormat: AVAudioFormat, to audioFile: AVAudioFile) {
        let fileFormat = audioFile.processingFormat

        if inputFormat == fileFormat {
            // Formats match, write directly
            do {
                try audioFile.write(from: inputBuffer)
            } catch {
                // Silently ignore write errors to avoid spam
            }
        } else {
            // Need to convert format
            guard let converter = AVAudioConverter(from: inputFormat, to: fileFormat) else {
                return
            }

            let outputFrameCapacity = AVAudioFrameCount(
                Double(inputBuffer.frameLength) * fileFormat.sampleRate / inputFormat.sampleRate
            )
            guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: fileFormat, frameCapacity: max(outputFrameCapacity, 1)) else {
                return
            }

            var error: NSError?
            converter.convert(to: outputBuffer, error: &error) { inNumPackets, outStatus in
                outStatus.pointee = .haveData
                return inputBuffer
            }

            if error == nil && outputBuffer.frameLength > 0 {
                do {
                    try audioFile.write(from: outputBuffer)
                } catch {
                    // Silently ignore write errors
                }
            }
        }
    }
}

// MARK: - Errors

enum AudioRecorderError: LocalizedError {
    case microphoneAccessDenied
    case screenCaptureAccessDenied
    case recordingFailed(Error)
    case noInputDevice
    case noDisplayAvailable

    var errorDescription: String? {
        switch self {
        case .microphoneAccessDenied:
            return "Microphone access was denied. Please enable it in System Settings."
        case .screenCaptureAccessDenied:
            return "Screen recording permission is required to capture system audio. Please enable it in System Settings > Privacy & Security > Screen Recording."
        case .recordingFailed(let error):
            return "Recording failed: \(error.localizedDescription)"
        case .noInputDevice:
            return "No audio input device available."
        case .noDisplayAvailable:
            return "No display available for audio capture."
        }
    }
}
