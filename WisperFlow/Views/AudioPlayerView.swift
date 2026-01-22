//
//  AudioPlayerView.swift
//  WisperFlow
//

import SwiftUI

struct AudioPlayerView: View {
    let audioURL: URL
    @State private var playerService = AudioPlayerService()
    @State private var isLoaded = false
    @State private var sliderValue: Double = 0
    @State private var isDragging = false

    var body: some View {
        VStack(spacing: 12) {
            if let error = playerService.error {
                HStack {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if isLoaded {
                // Time slider
                HStack(spacing: 8) {
                    Text(formatTime(playerService.currentTime))
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .frame(width: 50, alignment: .trailing)

                    Slider(
                        value: $sliderValue,
                        in: 0...max(playerService.duration, 0.01),
                        onEditingChanged: { editing in
                            isDragging = editing
                            if !editing {
                                playerService.seek(to: sliderValue)
                            }
                        }
                    )
                    .onChange(of: playerService.currentTime) { _, newValue in
                        if !isDragging {
                            sliderValue = newValue
                        }
                    }

                    Text(formatTime(playerService.duration))
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .frame(width: 50, alignment: .leading)
                }

                // Play/Pause button
                HStack(spacing: 16) {
                    Button {
                        playerService.stop()
                    } label: {
                        Image(systemName: "stop.fill")
                    }
                    .buttonStyle(.borderless)
                    .disabled(!playerService.isPlaying && playerService.currentTime == 0)

                    Button {
                        playerService.togglePlayPause()
                    } label: {
                        Image(systemName: playerService.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title2)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
            } else {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .onAppear {
            loadAudio()
        }
        .onChange(of: audioURL) { _, newURL in
            loadAudio()
        }
        .onDisappear {
            playerService.stop()
        }
    }

    private func loadAudio() {
        do {
            try playerService.load(url: audioURL)
            isLoaded = true
            sliderValue = 0
        } catch {
            isLoaded = false
        }
    }

    private func formatTime(_ time: TimeInterval) -> String {
        let minutes = Int(time) / 60
        let seconds = Int(time) % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
}

/// Floating audio player bar for bottom of window
struct FloatingAudioPlayer: View {
    let audioURL: URL
    let title: String

    @State private var playerService = AudioPlayerService()
    @State private var isLoaded = false
    @State private var sliderValue: Double = 0
    @State private var isDragging = false

    var body: some View {
        HStack(spacing: 16) {
            // Play/Pause button
            Button {
                playerService.togglePlayPause()
            } label: {
                Image(systemName: playerService.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title3)
                    .frame(width: 20)
            }
            .buttonStyle(.plain)
            .disabled(!isLoaded)

            // Title
            Text(title)
                .font(.callout)
                .lineLimit(1)
                .frame(width: 120, alignment: .leading)

            // Time slider
            if isLoaded {
                Text(formatTime(playerService.currentTime))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)

                Slider(
                    value: $sliderValue,
                    in: 0...max(playerService.duration, 0.01),
                    onEditingChanged: { editing in
                        isDragging = editing
                        if !editing {
                            playerService.seek(to: sliderValue)
                        }
                    }
                )
                .onChange(of: playerService.currentTime) { _, newValue in
                    if !isDragging {
                        sliderValue = newValue
                    }
                }

                Text(formatTime(playerService.duration))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            } else if playerService.error != nil {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                Spacer()
            } else {
                ProgressView()
                    .controlSize(.small)
                Spacer()
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            Divider()
        }
        .onAppear {
            loadAudio()
        }
        .onChange(of: audioURL) { _, _ in
            loadAudio()
        }
        .onDisappear {
            playerService.stop()
        }
    }

    private func loadAudio() {
        playerService.stop()
        do {
            try playerService.load(url: audioURL)
            isLoaded = true
            sliderValue = 0
        } catch {
            isLoaded = false
        }
    }

    private func formatTime(_ time: TimeInterval) -> String {
        let minutes = Int(time) / 60
        let seconds = Int(time) % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
}

#Preview {
    AudioPlayerView(audioURL: URL(fileURLWithPath: "/tmp/test.wav"))
        .frame(width: 400)
        .padding()
}

#Preview("Floating Player") {
    VStack {
        Spacer()
        FloatingAudioPlayer(audioURL: URL(fileURLWithPath: "/tmp/test.wav"), title: "Test Recording")
    }
    .frame(width: 600, height: 400)
}
