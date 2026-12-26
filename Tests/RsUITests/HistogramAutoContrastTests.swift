import Foundation
import Testing

@testable import RsUI

@Suite struct HistogramAutoContrastTests {
    @Test func interpolatesInsideTheCrossingBin() {
        // domain 0...4 → bin width 1; total 2020, budget 10% = 202
        let range = HistogramAutoContrast.range(counts: [10, 1000, 1000, 10], domain: 0...4, saturation: 0.1)
        // min walk: 202 - 10 = 192 left, 192/1000 into bin 1
        #expect(abs(range.lowerBound - 1.192) < 1e-9)
        // max walk: 192/1000 back from the right edge of bin 2
        #expect(abs(range.upperBound - 2.808) < 1e-9)
    }

    @Test func saturationOutsideUnitRangeGivesWholeDomain() {
        let counts = [1.0, 2, 3]
        for saturation in [0.0, 1.0, -0.1, 1.5] {
            let range = HistogramAutoContrast.range(counts: counts, domain: 0...255, saturation: saturation)
            #expect(range == 0...255)
        }
    }

    @Test func emptyOrZeroCountsGiveWholeDomain() {
        let empty = HistogramAutoContrast.range(counts: [], domain: 0...255, saturation: 0.001)
        #expect(empty == 0...255)
        let zero = HistogramAutoContrast.range(counts: [0, 0, 0, 0], domain: 0...4095, saturation: 0.001)
        #expect(zero == 0...4095)
    }

    @Test func trimsEdgeSpikesOnlyWhenStrictlyLarger() {
        // both edges spike: total becomes 200 (budget 20); the low spike is skipped,
        // the high spike is still visited (QuPath behaviour) so max stays just inside it
        let both = HistogramAutoContrast.range(counts: [5000, 100, 100, 5000], domain: 0...4, saturation: 0.1)
        #expect(abs(both.lowerBound - 1.2) < 1e-9)
        #expect(abs(both.upperBound - 3.996) < 1e-9)

        // equal edges are not spikes: total 300, budget 30
        let equal = HistogramAutoContrast.range(counts: [100, 100, 100], domain: 0...3, saturation: 0.1)
        #expect(abs(equal.lowerBound - 0.3) < 1e-9)
        #expect(abs(equal.upperBound - 2.7) < 1e-9)

        // a low spike alone shrinks the budget and is skipped: total 300, budget 30
        let low = HistogramAutoContrast.range(counts: [5000, 100, 100, 100], domain: 0...4, saturation: 0.1)
        #expect(abs(low.lowerBound - 1.3) < 1e-9)
        #expect(abs(low.upperBound - 3.7) < 1e-9)
    }

    @Test func twoBinsOrFewerSkipTrimming() {
        // total 55, budget 5.5 → 0.5 left after bin 0, 0.5/50 into bin 1
        let two = HistogramAutoContrast.range(counts: [5, 50], domain: 0...2, saturation: 0.1)
        #expect(abs(two.lowerBound - 1.01) < 1e-9)
        #expect(abs(two.upperBound - 1.89) < 1e-9)

        // one bin spans the whole domain (width 10): 10% in from each edge
        let one = HistogramAutoContrast.range(counts: [10], domain: 0...10, saturation: 0.1)
        #expect(abs(one.lowerBound - 1) < 1e-9)
        #expect(abs(one.upperBound - 9) < 1e-9)
    }

    @Test func swapsWhenTheBudgetOutlastsTheRange() {
        // uniform counts with a 90% budget: both walks cross the 90% mark, lower > upper → swapped
        let range = HistogramAutoContrast.range(counts: Array(repeating: 10, count: 10), domain: 0...10, saturation: 0.9)
        #expect(range == 1...9)
    }

    @Test func mapsBinsOntoAWiderDomain() {
        let binWidth = 4095.0 / 64.0
        var counts = Array(repeating: 0.0, count: 64)
        counts[8] = 50
        counts[40] = 50
        // total 100, budget 1 → 1/50 into bin 8, 1/50 back from the right edge of bin 40
        let range = HistogramAutoContrast.range(counts: counts, domain: 0...4095, saturation: 0.01)
        #expect(abs(range.lowerBound - 8.02 * binWidth) < 1e-9)
        #expect(abs(range.upperBound - 40.98 * binWidth) < 1e-9)
    }
}
