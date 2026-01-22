//
//  AudioLevelView.swift
//  WisperFlow
//

import SwiftUI

struct AudioLevelView: View {
    let level: Float
    let barCount: Int = 30

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 2) {
                ForEach(0..<barCount, id: \.self) { index in
                    BarView(
                        isActive: isBarActive(at: index),
                        color: barColor(at: index)
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func isBarActive(at index: Int) -> Bool {
        let threshold = Float(index) / Float(barCount)
        return level > threshold
    }

    private func barColor(at index: Int) -> Color {
        let position = Float(index) / Float(barCount)
        if position < 0.6 {
            return .green
        } else if position < 0.85 {
            return .yellow
        } else {
            return .red
        }
    }
}

private struct BarView: View {
    let isActive: Bool
    let color: Color

    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(isActive ? color : color.opacity(0.2))
            .animation(.easeOut(duration: 0.05), value: isActive)
    }
}

struct WaveformView: View {
    let level: Float
    @State private var phase: Double = 0

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let amplitude = CGFloat(level) * size.height * 0.4
                let frequency: CGFloat = 3
                let midY = size.height / 2

                var path = Path()
                path.move(to: CGPoint(x: 0, y: midY))

                for x in stride(from: 0, to: size.width, by: 2) {
                    let relativeX = x / size.width
                    let sine = sin(relativeX * .pi * 2 * frequency + phase)
                    let y = midY + sine * amplitude
                    path.addLine(to: CGPoint(x: x, y: y))
                }

                context.stroke(path, with: .color(.accentColor), lineWidth: 2)
            }
            .onChange(of: timeline.date) {
                phase += 0.1
            }
        }
    }
}

#Preview("Audio Level - Low") {
    AudioLevelView(level: 0.3)
        .frame(width: 300, height: 40)
        .padding()
}

#Preview("Audio Level - High") {
    AudioLevelView(level: 0.9)
        .frame(width: 300, height: 40)
        .padding()
}
