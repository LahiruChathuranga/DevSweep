import SwiftUI

/// Data entry for a horizontal ranked bar chart.
struct RankedBarEntry: Identifiable, Equatable {
    let id: String
    let label: String
    let bytes: Int64
    let color: Color
    var detail: String? = nil
}

/// Zero-clipping, pixel-aligned horizontal ranked bar chart with fluid tracks and tabular byte labels.
struct RankedBarChart: View {
    let entries: [RankedBarEntry]
    var selectedID: String? = nil
    var onSelect: ((String) -> Void)? = nil

    @State private var hoveredID: String?

    private var maxBytes: Int64 {
        max(entries.map(\.bytes).max() ?? 1, 1)
    }

    var body: some View {
        VStack(spacing: 8) {
            ForEach(entries) { entry in
                let fraction = min(1, max(0, Double(entry.bytes) / Double(maxBytes)))
                let isDimmed = selectedID != nil && selectedID != entry.id
                let isHovered = hoveredID == entry.id && onSelect != nil

                HStack(spacing: 12) {
                    Text(entry.label)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(isDimmed ? .tertiary : .primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(width: 165, alignment: .trailing)

                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.primary.opacity(0.08))
                            Capsule()
                                .fill(entry.color.opacity(isDimmed ? 0.25 : 0.90))
                                .frame(width: max(8, proxy.size.width * fraction))
                                .animation(.smooth(duration: 0.25), value: fraction)
                        }
                    }
                    .frame(height: 10)

                    HStack(spacing: 5) {
                        Text(ByteFormat.string(entry.bytes))
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(isDimmed ? .tertiary : .primary)
                        if let detail = entry.detail {
                            Text(detail)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: entry.detail == nil ? 76 : 126, alignment: .trailing)
                }
                .padding(.vertical, 3)
                .padding(.horizontal, 6)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isHovered ? Color.primary.opacity(0.06) : .clear)
                )
                .contentShape(Rectangle())
                .onHover { hovering in
                    hoveredID = hovering ? entry.id : nil
                }
                .onTapGesture {
                    onSelect?(entry.id)
                }
            }
        }
    }
}

/// Inline proportional bar showing an item's share of the largest item in its group.
struct ProportionalRowBar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.10))
                Capsule()
                    .fill(color.opacity(0.85))
                    .frame(width: max(5, proxy.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(width: 88, height: 6)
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
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12))
                Capsule()
                    .fill(tint)
                    .frame(width: selectedBytes > 0 ? max(5, proxy.size.width * fraction) : 0)
                    .animation(.smooth(duration: 0.25), value: fraction)
            }
        }
        .frame(width: 160, height: 6)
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
