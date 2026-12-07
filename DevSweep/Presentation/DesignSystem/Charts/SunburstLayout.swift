import Foundation

/// Pure-math angular layout for a two-ring radial Sunburst (categories on inner ring, locations on outer ring).
struct SunburstSlice: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String?
    let bytes: Int64
    let fraction: Double
    let startAngle: Double   // radians, 0 at top (-pi/2 in screen coords)
    let endAngle: Double
    let ring: Int            // 0 = inner (category), 1 = outer (location)
    let categoryID: String

    var midAngle: Double { (startAngle + endAngle) / 2 }
    var span: Double { endAngle - startAngle }
}

enum SunburstLayout {
    struct CategoryInput {
        let id: String
        let title: String
        let bytes: Int64
        let children: [(id: String, title: String, bytes: Int64)]
    }

    /// Computes inner (category) and outer (child location) angular slices in [0, 2π].
    static func compute(categories: [CategoryInput]) -> [SunburstSlice] {
        let total = categories.reduce(Int64(0)) { $0 + max(0, $1.bytes) }
        guard total > 0 else { return [] }

        var slices: [SunburstSlice] = []
        var cursor: Double = 0
        let twoPi = Double.pi * 2

        for cat in categories where cat.bytes > 0 {
            let catFraction = Double(cat.bytes) / Double(total)
            let catSpan = catFraction * twoPi
            let catStart = cursor
            let catEnd = cursor + catSpan

            slices.append(SunburstSlice(
                id: "cat:\(cat.id)",
                title: cat.title,
                subtitle: nil,
                bytes: cat.bytes,
                fraction: catFraction,
                startAngle: catStart,
                endAngle: catEnd,
                ring: 0,
                categoryID: cat.id
            ))

            let childTotal = cat.children.reduce(Int64(0)) { $0 + max(0, $1.bytes) }
            if childTotal > 0 {
                var childCursor = catStart
                for child in cat.children where child.bytes > 0 {
                    let childShareOfCat = Double(child.bytes) / Double(childTotal)
                    let childSpan = childShareOfCat * catSpan
                    let childEnd = childCursor + childSpan
                    slices.append(SunburstSlice(
                        id: "loc:\(child.id)",
                        title: child.title,
                        subtitle: cat.title,
                        bytes: child.bytes,
                        fraction: Double(child.bytes) / Double(total),
                        startAngle: childCursor,
                        endAngle: childEnd,
                        ring: 1,
                        categoryID: cat.id
                    ))
                    childCursor = childEnd
                }
            }
            cursor = catEnd
        }
        return slices
    }

    /// Hit-tests a point relative to the sunburst center against inner/outer ring radii.
    static func hitTest(point: CGPoint, center: CGPoint, innerR0: CGFloat, innerR1: CGFloat,
                        outerR0: CGFloat, outerR1: CGFloat, slices: [SunburstSlice]) -> SunburstSlice? {
        let dx = Double(point.x - center.x)
        let dy = Double(point.y - center.y)
        let dist = hypot(dx, dy)

        let ring: Int
        if dist >= Double(innerR0) && dist <= Double(innerR1) {
            ring = 0
        } else if dist >= Double(outerR0) && dist <= Double(outerR1) {
            ring = 1
        } else {
            return nil
        }

        // Convert screen atan2(dy, dx) to clockwise angle starting at 12 o'clock (0..2π).
        var angle = atan2(dy, dx) + Double.pi / 2
        if angle < 0 { angle += Double.pi * 2 }

        return slices.first { $0.ring == ring && angle >= $0.startAngle && angle <= $0.endAngle }
    }
}
