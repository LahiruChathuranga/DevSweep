import SwiftUI
import Charts

/// Data entry for a horizontal ranked bar chart.
struct RankedBarEntry: Identifiable, Equatable {
    let id: String
    let label: String
    let bytes: Int64
    let color: Color
}

/// Native Swift Charts horizontal ranked bar chart with inline byte labels and optional click-to-filter.
struct RankedBarChart: View {
    let entries: [RankedBarEntry]
    var selectedID: String? = nil
    var onSelect: ((String) -> Void)? = nil

    var body: some View {
        Chart(entries) { entry in
            BarMark(
                x: .value("Size", entry.bytes),
                y: .value("Category", entry.label)
            )
            .foregroundStyle(entry.color.opacity(selectedID == nil || selectedID == entry.id ? 0.88 : 0.3))
            .cornerRadius(4)
            .annotation(position: .trailing, alignment: .leading, spacing: 6) {
                Text(ByteFormat.string(entry.bytes))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks { value in
                AxisValueLabel()
                    .font(.caption)
            }
        }
        .frame(height: max(84, CGFloat(entries.count) * 28))
        .chartOverlay { proxy in
            if let onSelect {
                GeometryReader { geo in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onTapGesture { location in
                            guard let plotFrame = proxy.plotFrame else { return }
                            let y = location.y - geo[plotFrame].origin.y
                            if let label: String = proxy.value(atY: y),
                               let entry = entries.first(where: { $0.label == label }) {
                                onSelect(entry.id)
                            }
                        }
                }
            }
        }
    }
}

/// Subtle inline proportional bar showing an item's share of the largest item in its group.
struct ProportionalRowBar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.12))
                Capsule()
                    .fill(color.opacity(0.75))
                    .frame(width: max(3, proxy.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(width: 64, height: 5)
    }
}

/// Live visual meter in the bottom action bar showing selected bytes vs total reclaimable bytes.
struct SelectionImpactBar: View {
    let selectedBytes: Int64
    let totalBytes: Int64
    var tint: Color = .accentColor

    private var fraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1, max(0, Double(selectedBytes) / Double(totalBytes)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.16))
                    Capsule()
                        .fill(tint)
                        .frame(width: selectedBytes > 0 ? max(4, proxy.size.width * fraction) : 0)
                        .animation(.smooth(duration: 0.25), value: fraction)
                }
            }
            .frame(width: 140, height: 6)
        }
    }
}

/// Staleness bucket for project artifacts based on last project modification date.
enum StalenessBucket: Equatable {
    case active
    case idle30Days
    case idle90Days

    static func classify(lastActivity: Date?, now: Date = Date()) -> StalenessBucket? {
        guard let lastActivity else { return nil }
        let days = now.timeIntervalSince(lastActivity) / 86_400
        if days >= 90 { return .idle90Days }
        if days >= 30 { return .idle30Days }
        return .active
    }

    var label: String {
        switch self {
        case .active: "Active"
        case .idle30Days: "30d+ idle"
        case .idle90Days: "90d+ idle"
        }
    }

    var color: Color {
        switch self {
        case .active: .green
        case .idle30Days: .orange
        case .idle90Days: .red
        }
    }
}
