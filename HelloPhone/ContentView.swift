import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

struct ContentView: View {
    @State private var sliderValue = 0.0
    @State private var soundError: String?
    @State private var playRequestID = 0

    @MainActor
    private static var nextPlayRequestID = 0

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                header
                TickedSlider(value: $sliderValue)
                playSoundButton
                if let soundError {
                    Text(soundError)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 36)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .background(Color.helloBackground)
    }

    private var header: some View {
        VStack(spacing: 10) {
            Image(systemName: "hand.wave.fill")
                .font(.system(size: 36, weight: .medium))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)

            Text("Hello, World!")
                .font(.largeTitle.weight(.semibold))
                .multilineTextAlignment(.center)

            Text("A small native demo for macOS, iPhone, and iPad.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }

    private var playSoundButton: some View {
        Button {
            playSound()
        } label: {
            Label("Play Sound", systemImage: "speaker.wave.2.fill")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .accessibilityHint("Plays a short chime")
    }

    private func playSound() {
        Self.nextPlayRequestID += 1
        let requestID = Self.nextPlayRequestID
        playRequestID = requestID
        Task {
            do {
                try await SoundPlayer.shared.playChime(requestID: requestID)
                guard requestID == playRequestID else { return }
                soundError = nil
            } catch {
                guard requestID == playRequestID else { return }
                soundError = "Could not play sound: \(error.localizedDescription)"
            }
        }
    }
}

private extension Color {
    static var helloBackground: Color {
        #if os(macOS)
        Color(nsColor: .windowBackgroundColor)
        #else
        Color(uiColor: .systemGroupedBackground)
        #endif
    }
}

#Preview {
    ContentView()
}
