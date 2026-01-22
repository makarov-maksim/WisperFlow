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

        switch currentAudioSource {
        case .microphone:
            try startMicrophoneRecording()
        case .systemAudio:
            try await startSystemAudioRecording()
        case .microphoneAndSystem:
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
        let preflightResult = CGPreflightScreenCaptureAccess()

        if !preflightResult {
            CGRequestScreenCaptureAccess()
            try? await Task.sleep(nanoseconds: 500_000_000)
        }

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)

        guard let display = content.displays.first else {
            throw AudioRecorderError.noDisplayAvailable
        }

        let filter = SCContentFilter(display: display, excludingWindows: [])

        // Use 48000 Hz for system audio (native macOS rate) to avoid conversion issues
        let systemAudioSampleRate: Double = 48000

        let streamConfig = SCStreamConfiguration()
        streamConfig.capturesAudio = true
        streamConfig.excludesCurrentProcessAudio = true
        streamConfig.sampleRate = Int(systemAudioSampleRate)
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
            sampleRate: systemAudioSampleRate,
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
        try? await systemStream?.stopCapture()
        systemStream = nil
    }

    // MARK: - Combined Recording

    private func startCombinedRecording() async throws {
        let preflightResult = CGPreflightScreenCaptureAccess()

        if !preflightResult {
            CGRequestScreenCaptureAccess()
            try? await Task.sleep(nanoseconds: 500_000_000)
        }

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)

        guard let display = content.displays.first else {
            throw AudioRecorderError.noDisplayAvailable
        }

        let filter = SCContentFilter(display: display, excludingWindows: [])

        // Use 48000 Hz for system audio (native macOS rate) to avoid conversion issues
        let systemAudioSampleRate: Double = 48000

        let streamConfig = SCStreamConfiguration()
        streamConfig.capturesAudio = true
        streamConfig.excludesCurrentProcessAudio = true
        streamConfig.sampleRate = Int(systemAudioSampleRate)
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
            sampleRate: systemAudioSampleRate,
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
        try? await systemStream?.stopCapture()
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
        let directory = settings.validateRecordingsDirectory()
        return directory.appendingPathComponent(fileName)
    }

    private func createAudioFile(at url: URL, format: AVAudioFormat, channels: Int) throws -> AVAudioFile {
        let fileSettings: [String: Any]

        // Use the sample rate from the passed format, not from settings
        let sampleRate = format.sampleRate

        switch settings.recordingFormat {
        case .wav:
            // Use 32-bit float to match the input format and avoid conversion issues
            fileSettings = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels,
                AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsFloatKey: true,
                AVLinearPCMIsBigEndianKey: false
            ]
        case .m4a:
            fileSettings = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: sampleRate,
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
        // Only process system audio (microphone mixing not yet implemented)
        guard type == .audio else { return }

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

        guard sampleBuffer.numSamples > 0 else { return nil }

        let channelCount = Int(asbd.pointee.mChannelsPerFrame)

        // Create output format matching the source
        guard let outputFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: asbd.pointee.mSampleRate,
            channels: AVAudioChannelCount(channelCount),
            interleaved: false
        ) else {
            return nil
        }

        // For non-interleaved audio, use AudioBufferList to get proper channel data
        let isNonInterleaved = (asbd.pointee.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0

        if isNonInterleaved {
            var blockBuffer: CMBlockBuffer?

            var bufferListSizeNeeded: Int = 0
            // First call to get the size needed
            CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
                sampleBuffer,
                bufferListSizeNeededOut: &bufferListSizeNeeded,
                bufferListOut: nil,
                bufferListSize: 0,
                blockBufferAllocator: nil,
                blockBufferMemoryAllocator: nil,
                flags: 0,
                blockBufferOut: nil
            )

            // Allocate proper size
            let properBufferListPtr = UnsafeMutablePointer<AudioBufferList>.allocate(capacity: (bufferListSizeNeeded + MemoryLayout<AudioBufferList>.size - 1) / MemoryLayout<AudioBufferList>.size)
            defer { properBufferListPtr.deallocate() }

            let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
                sampleBuffer,
                bufferListSizeNeededOut: nil,
                bufferListOut: properBufferListPtr,
                bufferListSize: bufferListSizeNeeded,
                blockBufferAllocator: nil,
                blockBufferMemoryAllocator: nil,
                flags: 0,
                blockBufferOut: &blockBuffer
            )

            guard status == noErr else { return nil }

            let buffers = UnsafeMutableAudioBufferListPointer(properBufferListPtr)
            guard buffers.count > 0 else { return nil }

            // Use actual frame count from buffer data (critical for correct playback speed)
            let actualFrameCount = AVAudioFrameCount(buffers[0].mDataByteSize / UInt32(MemoryLayout<Float>.size))

            guard let correctedBuffer = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: actualFrameCount) else {
                return nil
            }
            correctedBuffer.frameLength = actualFrameCount

            guard let destChannels = correctedBuffer.floatChannelData else { return nil }

            for (index, buffer) in buffers.enumerated() where index < channelCount {
                if let srcData = buffer.mData {
                    let sampleCount = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
                    memcpy(destChannels[index], srcData, sampleCount * MemoryLayout<Float>.size)
                }
            }

            return correctedBuffer
        } else {
            // Interleaved audio - deinterleave manually
            guard let dataBuffer = sampleBuffer.dataBuffer else { return nil }

            var length = 0
            var dataPointer: UnsafeMutablePointer<Int8>?
            let status = CMBlockBufferGetDataPointer(dataBuffer, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &dataPointer)

            guard status == kCMBlockBufferNoErr, let data = dataPointer else { return nil }

            // Calculate actual frame count from data length
            let actualFrameCount = AVAudioFrameCount(length / (MemoryLayout<Float>.size * channelCount))

            // Create buffer with actual frame count
            guard let interleavedBuffer = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: actualFrameCount) else {
                return nil
            }
            interleavedBuffer.frameLength = actualFrameCount

            guard let destChannels = interleavedBuffer.floatChannelData else { return nil }

            let srcFloats = data.withMemoryRebound(to: Float.self, capacity: Int(actualFrameCount) * channelCount) { $0 }

            for frame in 0..<Int(actualFrameCount) {
                for channel in 0..<channelCount {
                    destChannels[channel][frame] = srcFloats[frame * channelCount + channel]
                }
            }

            return interleavedBuffer
        }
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

        // Check if formats are compatible (same sample rate and channel count)
        let sampleRatesMatch = abs(inputFormat.sampleRate - fileFormat.sampleRate) < 1.0
        let channelsMatch = inputFormat.channelCount == fileFormat.channelCount

        if sampleRatesMatch && channelsMatch {
            try? audioFile.write(from: inputBuffer)
        } else {
            guard let converter = AVAudioConverter(from: inputFormat, to: fileFormat) else {
                return
            }

            // Calculate output frame count based on sample rate ratio
            let sampleRateRatio = fileFormat.sampleRate / inputFormat.sampleRate
            let outputFrameCapacity = AVAudioFrameCount(ceil(Double(inputBuffer.frameLength) * sampleRateRatio))

            guard outputFrameCapacity > 0,
                  let outputBuffer = AVAudioPCMBuffer(pcmFormat: fileFormat, frameCapacity: outputFrameCapacity) else {
                return
            }

            var error: NSError?
            var inputBufferConsumed = false

            let status = converter.convert(to: outputBuffer, error: &error) { inNumPackets, outStatus in
                if inputBufferConsumed {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                inputBufferConsumed = true
                outStatus.pointee = .haveData
                return inputBuffer
            }

            if (status == .haveData || status == .inputRanDry) && outputBuffer.frameLength > 0 {
                try? audioFile.write(from: outputBuffer)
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
