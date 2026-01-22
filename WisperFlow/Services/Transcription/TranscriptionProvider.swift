//
//  TranscriptionProvider.swift
//  WisperFlow
//

import Foundation

protocol TranscriptionProvider: Actor {
    nonisolated var isAvailable: Bool { get }
    nonisolated var supportedModels: [WhisperModel] { get }

    func loadModel(_ model: WhisperModel, progress: @escaping @Sendable (Double) -> Void) async throws
    func unloadModel() async
    func isModelLoaded(_ model: WhisperModel) -> Bool

    func transcribe(
        audioURL: URL,
        language: String?,
        prompt: String?,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> TranscriptResult
}

enum ProviderType: String {
    case whisperKit = "WhisperKit"
    case whisperCpp = "SwiftWhisper"

    var displayName: String {
        switch self {
        case .whisperKit: return "WhisperKit (Apple Silicon)"
        case .whisperCpp: return "SwiftWhisper (Intel)"
        }
    }
}

struct ArchitectureInfo {
    static var isAppleSilicon: Bool {
        #if arch(arm64)
        return true
        #else
        return false
        #endif
    }

    static var recommendedProvider: ProviderType {
        isAppleSilicon ? .whisperKit : .whisperCpp
    }

    static var architectureName: String {
        isAppleSilicon ? "Apple Silicon" : "Intel"
    }
}
