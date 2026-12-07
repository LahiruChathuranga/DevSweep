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
    @Environment(\.colorScheme) private var scheme
    var padding: CGFloat = 18
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(StudioPalette.innerCard(scheme),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(StudioPalette.border(scheme), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(scheme == .dark ? 0.16 : 0.04), radius: 5, y: 1)
    }
}

/// Amber warning banner matching the Claude Design callout style.
struct WarningBanner<Trailing: View>: View {
    let symbol: String
    let title: String
    let detail: String
    @ViewBuilder var trailing: Trailing

    init(symbol: String = "exclamationmark.triangle", title: String, detail: String,
         @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.symbol = symbol
        self.title = title
        self.detail = detail
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(.orange)
                .font(.callout.weight(.semibold))
            Text("\(Text(title).fontWeight(.semibold).foregroundStyle(.primary)) \(Text(detail).foregroundStyle(.secondary))")
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(.orange.opacity(0.32), lineWidth: 1)
        )
    }
}

/// Compact uppercase section label used in KPI and dashboard cards.
struct CardEyebrow: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(.secondary)
    }
}
