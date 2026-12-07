import SwiftUI
import DevSweepKit

/// Interactive DaisyDisk-style two-ring radial Sunburst:
/// inner ring = StorageCategory, outer ring = individual locations.
struct StorageSunburstView: View {
    let summary: StorageSummary
    var onSelectCategory: ((StorageCategory) -> Void)?

    @State private var hoveredID: String?

    private var slices: [SunburstSlice] {
        let inputs: [SunburstLayout.CategoryInput] = summary.categoryTotals.map { total in
            let children = summary.usages
                .filter { $0.location.category == total.category && $0.bytes > 0 }
                .sorted { $0.bytes > $1.bytes }
                .map { ($0.location.id, $0.location.name, $0.bytes) }
            return SunburstLayout.CategoryInput(
                id: total.category.rawValue,
                title: total.category.displayName,
                bytes: total.bytes,
                children: children
            )
        }
        return SunburstLayout.compute(categories: inputs)
    }

    private var hoveredSlice: SunburstSlice? {
        guard let hoveredID else { return nil }
        return slices.first { $0.id == hoveredID }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 28) {
            GeometryReader { proxy in
                let size = min(proxy.size.width, proxy.size.height)
                let center = CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)
                let innerR0 = size * 0.24
                let innerR1 = size * 0.38
                let outerR0 = size * 0.395
                let outerR1 = size * 0.49

                ZStack {
                    ForEach(slices) { slice in
                        let isHovered = hoveredID == slice.id
                        let isRelated = hoveredSlice?.categoryID == slice.categoryID
                        let r0 = slice.ring == 0 ? innerR0 : outerR0
                        let r1 = (slice.ring == 0 ? innerR1 : outerR1) + (isHovered ? 4 : 0)
                        let color = colorFor(slice)

                        RingWedge(startAngle: slice.startAngle, endAngle: slice.endAngle,
                                  innerRadius: r0, outerRadius: r1)
                            .fill(color.opacity(opacityFor(slice: slice, isHovered: isHovered, isRelated: isRelated)))
                            .overlay(
                                RingWedge(startAngle: slice.startAngle, endAngle: slice.endAngle,
                                          innerRadius: r0, outerRadius: r1)
                                    .stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5)
                            )
                            .animation(.easeOut(duration: 0.14), value: hoveredID)
                    }

                    // Center KPI readout
                    VStack(spacing: 3) {
                        if let slice = hoveredSlice {
                            Text(slice.title)
                                .font(.caption.weight(.semibold))
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                            Text(ByteFormat.string(slice.bytes))
                                .font(.system(.title3, design: .rounded, weight: .bold))
                                .monospacedDigit()
                            Text(String(format: "%.1f%%", slice.fraction * 100))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Dev Storage")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(ByteFormat.string(summary.developmentBytes))
                                .font(.system(.title3, design: .rounded, weight: .bold))
                                .monospacedDigit()
                            Text("Hover or click")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .frame(width: innerR0 * 1.75)
                }
                .contentShape(Circle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        hoveredID = SunburstLayout.hitTest(
                            point: location, center: center,
                            innerR0: innerR0, innerR1: innerR1,
                            outerR0: outerR0, outerR1: outerR1,
                            slices: slices
                        )?.id
                    case .ended:
                        hoveredID = nil
                    }
                }
                .onTapGesture {
                    if let slice = hoveredSlice,
                       let category = StorageCategory(rawValue: slice.categoryID) {
                        onSelectCategory?(category)
                    }
                }
            }
            .frame(width: 280, height: 280)

            // Interactive legend
            VStack(alignment: .leading, spacing: 8) {
                ForEach(summary.categoryTotals) { total in
                    let isHighlighted = hoveredSlice?.categoryID == total.category.rawValue
                    Button {
                        onSelectCategory?(total.category)
                    } label: {
                        HStack(spacing: 8) {
                            Circle().fill(total.category.color).frame(width: 10, height: 10)
                            Text(total.category.displayName)
                                .fontWeight(isHighlighted ? .semibold : .regular)
                            Spacer()
                            Text(ByteFormat.string(total.bytes))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            if let route = routeFor(total.category) {
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                    .help("Open \(route.title)")
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(isHighlighted ? total.category.color.opacity(0.12) : .clear,
                                    in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in
                        hoveredID = hovering ? "cat:\(total.category.rawValue)" : nil
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func colorFor(_ slice: SunburstSlice) -> Color {
        StorageCategory(rawValue: slice.categoryID)?.color ?? .accentColor
    }

    private func opacityFor(slice: SunburstSlice, isHovered: Bool, isRelated: Bool) -> Double {
        if isHovered { return 1.0 }
        if hoveredID != nil && !isRelated { return slice.ring == 0 ? 0.35 : 0.22 }
        return slice.ring == 0 ? 0.88 : 0.58
    }

    private func routeFor(_ category: StorageCategory) -> AppRoute? {
        switch category {
        case .xcode, .simulators: .xcode
        case .node, .mobile, .python: .developerTools
        case .largeFiles: .largeFiles
        case .docker, .aiModels: nil
        }
    }
}

private struct RingWedge: Shape {
    let startAngle: Double
    let endAngle: Double
    let innerRadius: CGFloat
    let outerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let start = Angle(radians: startAngle - Double.pi / 2)
        let end = Angle(radians: endAngle - Double.pi / 2)
        var path = Path()
        path.addArc(center: center, radius: outerRadius, startAngle: start, endAngle: end, clockwise: false)
        path.addArc(center: center, radius: innerRadius, startAngle: end, endAngle: start, clockwise: true)
        path.closeSubpath()
        return path
    }
}
