import SwiftUI

struct TickedSlider: View {
    @Binding var value: Double

    private let range: ClosedRange<Double> = -1.0...1.0
    private let ticks: [Double] = [-1.0, -0.75, -0.5, -0.25, 0.0, 0.25, 0.5, 0.75, 1.0]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Slider")
                .font(.headline)

            Text(formattedValue)
                .font(.system(.title, design: .monospaced).weight(.medium))
                .monospacedDigit()
                .frame(maxWidth: .infinity)
                .accessibilityLabel("Slider value")
                .accessibilityValue(formattedValue)

            VStack(spacing: 6) {
                Slider(value: $value, in: range)
                    .accessibilityLabel("Value")
                    .accessibilityValue(formattedValue)

                tickMarks
            }
        }
        .padding(20)
        .background(.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.quaternary, lineWidth: 1)
        }
    }

    private var formattedValue: String {
        String(format: "%.2f", value)
    }

    private var tickMarks: some View {
        GeometryReader { proxy in
            let inset = thumbInset
            let usableWidth = max(proxy.size.width - inset * 2, 1)

            ZStack(alignment: .topLeading) {
                ForEach(ticks, id: \.self) { tick in
                    let x = inset + usableWidth * normalized(tick)
                    VStack(spacing: 4) {
                        Rectangle()
                            .fill(tick == 0 ? Color.primary.opacity(0.7) : Color.secondary.opacity(0.7))
                            .frame(width: tick == 0 ? 2 : 1, height: tick.isMajorTick ? 10 : 7)
                        Text(tickLabel(tick))
                            .font(.system(size: 9, weight: tick == 0 ? .semibold : .regular, design: .monospaced))
                            .foregroundStyle(tick == 0 ? .primary : .secondary)
                            .fixedSize()
                    }
                    .position(x: x, y: 18)
                }
            }
        }
        .frame(height: 40)
        .accessibilityHidden(true)
    }

    private var thumbInset: CGFloat {
        #if os(macOS)
        10
        #else
        14
        #endif
    }

    private func normalized(_ tick: Double) -> CGFloat {
        CGFloat((tick - range.lowerBound) / (range.upperBound - range.lowerBound))
    }

    private func tickLabel(_ tick: Double) -> String {
        if tick == 0 {
            return "0"
        }
        if tick == tick.rounded() {
            return String(format: "%.0f", tick)
        }
        return String(format: "%g", tick)
    }
}

private extension Double {
    var isMajorTick: Bool {
        abs(self * 2 - (self * 2).rounded()) < 0.0001
    }
}

#Preview {
    TickedSlider(value: .constant(0.0))
        .padding()
}
