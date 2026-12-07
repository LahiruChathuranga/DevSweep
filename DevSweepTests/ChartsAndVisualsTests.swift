import Testing
import Foundation
import DevSweepKit
@testable import DevSweep

@Suite("SunburstLayout")
struct SunburstLayoutTests {
    @Test func computesFullCircleInnerAndOuterSlicesAndHitTests() {
        let inputs: [SunburstLayout.CategoryInput] = [
            .init(id: "xcode", title: "Xcode", bytes: 600, children: [
                ("xcode.derivedData", "DerivedData", 400),
                ("xcode.archives", "Archives", 200)
            ]),
            .init(id: "node", title: "Node.js", bytes: 400, children: [
                ("node.npm", "npm Cache", 400)
            ])
        ]

        let slices = SunburstLayout.compute(categories: inputs)
        let inner = slices.filter { $0.ring == 0 }
        let outer = slices.filter { $0.ring == 1 }

        #expect(inner.count == 2)
        #expect(outer.count == 3)
        #expect(abs(inner[0].fraction - 0.6) < 0.0001)
        #expect(abs(inner[1].fraction - 0.4) < 0.0001)
        #expect(abs(inner[1].endAngle - Double.pi * 2) < 0.0001)

        // Hit-test inner ring at 3 o'clock (angle = π/2 -> inside first 60% slice)
        let center = CGPoint(x: 100, y: 100)
        let hitInner = SunburstLayout.hitTest(point: CGPoint(x: 135, y: 100), center: center,
                                              innerR0: 25, innerR1: 45, outerR0: 47, outerR1: 65, slices: slices)
        #expect(hitInner?.id == "cat:xcode")

        // Hit-test outer ring at 9 o'clock (angle = 3π/2 -> inside node slice)
        let hitOuter = SunburstLayout.hitTest(point: CGPoint(x: 45, y: 100), center: center,
                                              innerR0: 25, innerR1: 45, outerR0: 47, outerR1: 65, slices: slices)
        #expect(hitOuter?.id == "loc:node.npm")

        // Center hole misses
        let hitCenter = SunburstLayout.hitTest(point: center, center: center,
                                               innerR0: 25, innerR1: 45, outerR0: 47, outerR1: 65, slices: slices)
        #expect(hitCenter == nil)
    }

    @Test func emptyInputProducesNoSlices() {
        #expect(SunburstLayout.compute(categories: []).isEmpty)
    }
}

@Suite("StalenessBucket and HistoryChartData")
struct VisualHelpersTests {
    @Test func stalenessBucketsClassifyByAge() {
        let now = Date(timeIntervalSince1970: 1_000_000_000)
        #expect(StalenessBucket.classify(lastActivity: nil, now: now) == nil)
        #expect(StalenessBucket.classify(lastActivity: now.addingTimeInterval(-5 * 86_400), now: now) == .active)
        #expect(StalenessBucket.classify(lastActivity: now.addingTimeInterval(-45 * 86_400), now: now) == .idle30Days)
        #expect(StalenessBucket.classify(lastActivity: now.addingTimeInterval(-120 * 86_400), now: now) == .idle90Days)
    }

    @Test func historyChartDataComputesCumulativeAndCategoryTotals() {
        let t1 = Date(timeIntervalSince1970: 100)
        let t2 = Date(timeIntervalSince1970: 200)
        let r1 = CleanupRecord(date: t2, categoryNames: ["Xcode", "Node.js"], itemCount: 2,
                               bytesRecovered: 400, failedCount: 0, paths: [])
        let r2 = CleanupRecord(date: t1, categoryNames: ["Xcode"], itemCount: 1,
                               bytesRecovered: 100, failedCount: 0, paths: [])

        let points = HistoryChartData.timelinePoints(from: [r1, r2])
        #expect(points.map(\.date) == [t1, t2])
        #expect(points.map(\.bytes) == [100, 400])
        #expect(points.map(\.cumulativeBytes) == [100, 500])

        let cats = HistoryChartData.categoryTotals(from: [r1, r2])
        #expect(cats == [
            CategoryRecoveryTotal(name: "Xcode", bytes: 300),
            CategoryRecoveryTotal(name: "Node.js", bytes: 200)
        ])
        #expect(HistoryChartData.largestCleanupBytes(from: [r1, r2]) == 400)
    }
}
