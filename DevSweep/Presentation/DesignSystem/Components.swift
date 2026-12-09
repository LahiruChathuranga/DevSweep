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

/// Animated progress card shown while moving items to Trash or deleting simulators.
struct CleaningProgressCard: View {
    let title: String
    let done: Int
    let total: Int
    let currentItemName: String?
    let totalBytes: Int64
    var tint: Color = .accentColor
    var indeterminate: Bool = false

    @State private var rotation: Double = 0
    @State private var pulse = false

    private var fraction: Double {
        guard total > 0 else { return 0 }
        return min(1, max(0, Double(done) / Double(total)))
    }

    var body: some View {
        Card(padding: 24) {
            HStack(spacing: 24) {
                ZStack {
                    // Subtle outer pulse halo
                    Circle()
                        .fill(tint.opacity(pulse ? 0.14 : 0.05))
                        .frame(width: 84, height: 84)
                        .scaleEffect(pulse ? 1.08 : 0.94)
                        .animation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true), value: pulse)

                    // Track ring
                    Circle()
                        .stroke(Color.primary.opacity(0.10), lineWidth: 7)
                        .frame(width: 68, height: 68)

                    // Determinate progress arc (or full subtle ring when indeterminate)
                    Circle()
                        .trim(from: 0, to: indeterminate ? 0.35 : max(0.06, fraction))
                        .stroke(tint, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(indeterminate ? rotation : -90))
                        .frame(width: 68, height: 68)
                        .animation(indeterminate ? .linear(duration: 1.2).repeatForever(autoreverses: false) : .smooth(duration: 0.3),
                                   value: indeterminate ? rotation : fraction)

                    // Sweeping shimmer arc
                    Circle()
                        .trim(from: 0, to: 0.18)
                        .stroke(tint.opacity(0.55), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .frame(width: 52, height: 52)
                        .rotationEffect(.degrees(rotation))
                        .animation(.linear(duration: 1.0).repeatForever(autoreverses: false), value: rotation)

                    Image(systemName: "sparkles")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(tint)
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(title)
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                        Spacer()
                        if !indeterminate {
                            Text("\(Int((fraction * 100).rounded()))%")
                                .font(.system(size: 16, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(tint)
                                .contentTransition(.numericText())
                        }
                    }

                    if indeterminate {
                        ProgressView()
                            .progressViewStyle(.linear)
                            .tint(tint)
                    } else {
                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.primary.opacity(0.10))
                                Capsule()
                                    .fill(
                                        LinearGradient(colors: [tint.opacity(0.75), tint],
                                                       startPoint: .leading, endPoint: .trailing)
                                    )
                                    .frame(width: max(8, proxy.size.width * fraction))
                                    .animation(.smooth(duration: 0.25), value: fraction)
                            }
                        }
                        .frame(height: 8)
                    }

                    HStack {
                        if let currentItemName {
                            Text("Cleaning \(currentItemName)…")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        } else {
                            Text("Processing \(done) of \(total) items…")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(done) / \(total) · \(ByteFormat.string(totalBytes))")
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .onAppear {
            rotation = 360
            pulse = true
        }
    }
}

/// Animated completion card with checkmark pop and recovered bytes readout.
struct CleanupSuccessCard: View {
    let bytesRecovered: Int64
    let itemCount: Int
    let verb: String
    let subtitle: String
    let skippedCount: Int
    let historyError: String?
    let onContinue: () -> Void

    @State private var appeared = false

    var body: some View {
        Card(padding: 22) {
            HStack(alignment: .top, spacing: 18) {
                ZStack {
                    Circle()
                        .fill(Color.green.opacity(0.16))
                        .frame(width: 54, height: 54)
                        .scaleEffect(appeared ? 1.0 : 0.6)
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(.green)
                        .scaleEffect(appeared ? 1.0 : 0.4)
                        .opacity(appeared ? 1.0 : 0.0)
                }
                .animation(.spring(response: 0.45, dampingFraction: 0.62), value: appeared)

                VStack(alignment: .leading, spacing: 6) {
                    Text("\(ByteFormat.string(bytesRecovered)) \(verb)")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("\(itemCount) \(itemCount == 1 ? "item" : "items") · \(subtitle)")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                    if skippedCount > 0 {
                        Label("\(skippedCount) items were skipped or failed and were left untouched.",
                              systemImage: "exclamationmark.triangle")
                            .font(.system(size: 12))
                            .foregroundStyle(.orange)
                            .padding(.top, 2)
                    }
                    if let historyError {
                        Label(historyError, systemImage: "clock.badge.exclamationmark")
                            .font(.system(size: 12))
                            .foregroundStyle(.orange)
                    }
                    Button("Continue", action: onContinue)
                        .buttonStyle(.bordered)
                        .padding(.top, 4)
                }
                Spacer()
            }
        }
        .onAppear { appeared = true }
    }
}
