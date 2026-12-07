import SwiftUI
import DevSweepKit

extension StorageCategory {
    var color: Color {
        switch self {
        case .xcode: .blue
        case .simulators: .cyan
        case .node: .green
        case .mobile: .orange
        case .python: .yellow
        case .docker: .indigo
        case .aiModels: .pink
        case .largeFiles: .purple
        }
    }
}

enum ByteFormat {
    static func string(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// Circular gauge: used vs available, with the development slice highlighted.
struct CapacityRing: View {
    let usedFraction: Double
    let devFraction: Double

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: 18)
            Circle()
                .trim(from: 0, to: usedFraction)
                .stroke(Color.secondary.opacity(0.45),
                        style: StrokeStyle(lineWidth: 18, lineCap: .butt))
                .rotationEffect(.degrees(-90))
            Circle()
                .trim(from: 0, to: min(devFraction, usedFraction))
                .stroke(Color.accentColor,
                        style: StrokeStyle(lineWidth: 18, lineCap: .butt))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 2) {
                Text("\(Int((usedFraction * 100).rounded()))%")
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .monospacedDigit()
                Text("used")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .animation(.smooth(duration: 0.6), value: usedFraction)
        .animation(.smooth(duration: 0.6), value: devFraction)
    }
}

/// Horizontal stacked bar for the category breakdown.
struct SegmentedBar: View {
    let segments: [(color: Color, value: Double)]

    var body: some View {
        GeometryReader { proxy in
            let total = max(segments.reduce(0) { $0 + $1.value }, 1)
            HStack(spacing: 2) {
                ForEach(segments.indices, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(segments[index].color)
                        .frame(width: max(2, proxy.size.width * segments[index].value / total))
                }
            }
        }
        .frame(height: 12)
        .animation(.smooth, value: segments.map(\.value))
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
    }
}
