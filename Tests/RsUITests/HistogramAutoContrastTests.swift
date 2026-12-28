import Testing

@testable import RsUI

@Suite struct HistogramAutoContrastTests {
    /// `total` 默认取计数之和,即完整的直方图。
    private func range(
        _ counts: [Int], total: Int? = nil, domain: ClosedRange<Int>, saturation: Double
    ) -> ClosedRange<Int> {
        HistogramAutoContrast.range(
            counts: counts, total: total ?? counts.reduce(0, +), domain: domain, saturation: saturation)
    }

    @Test func interpolatesInsideTheCrossingBin() {
        // domain 0...4000 → bin width 1000; total 2020, budget 10% = 202
        let range = range([10, 1000, 1000, 10], domain: 0...4000, saturation: 0.1)
        // min walk: 202 - 10 = 192 left, 192/1000 into bin 1
        #expect(range.lowerBound == 1192)
        // max walk: 192/1000 back from the right edge of bin 2
        #expect(range.upperBound == 2808)
    }

    @Test func usesTheGivenTotalInsteadOfSumming() {
        // twice the counted pixels double the budget: 10% of 4040 = 404 → 394 left after bin 0
        let range = range([10, 1000, 1000, 10], total: 4040, domain: 0...4000, saturation: 0.1)
        #expect(range == 1394...2606)
        // a non-positive total covers nothing
        #expect(self.range([10, 1000], total: 0, domain: 0...2, saturation: 0.1) == 0...2)
    }

    @Test func saturationOutsideUnitRangeGivesWholeDomain() {
        let counts = [1, 2, 3]
        for saturation in [0.0, 1.0, -0.1, 1.5] {
            #expect(range(counts, domain: 0...255, saturation: saturation) == 0...255)
        }
    }

    @Test func emptyOrZeroCountsGiveWholeDomain() {
        #expect(range([], domain: 0...255, saturation: 0.001) == 0...255)
        #expect(range([0, 0, 0, 0], domain: 0...4095, saturation: 0.001) == 0...4095)
    }

    @Test func trimsEdgeSpikesOnlyWhenStrictlyLarger() {
        // domain 0...4000 → bin width 1000
        // both edges spike: total becomes 200 (budget 20); the low spike is skipped,
        // the high spike is still visited (QuPath behaviour) so max stays just inside it
        #expect(range([5000, 100, 100, 5000], domain: 0...4000, saturation: 0.1) == 1200...3996)

        // equal edges are not spikes: total 300, budget 30
        #expect(range([100, 100, 100], domain: 0...3000, saturation: 0.1) == 300...2700)

        // a low spike alone shrinks the budget and is skipped: total 300, budget 30
        #expect(range([5000, 100, 100, 100], domain: 0...4000, saturation: 0.1) == 1300...3700)
    }

    @Test func twoBinsOrFewerSkipTrimming() {
        // domain 0...2000 → bin width 1000; total 55, budget 5.5 → 0.5 left after bin 0, 0.5/50 into bin 1
        #expect(range([5, 50], domain: 0...2000, saturation: 0.1) == 1010...1890)

        // one bin spans the whole domain (width 10): 10% in from each edge
        #expect(range([10], domain: 0...10, saturation: 0.1) == 1...9)
    }

    @Test func swapsWhenTheBudgetOutlastsTheRange() {
        // uniform counts with a 90% budget: both walks cross the 90% mark, lower > upper → swapped
        #expect(range(Array(repeating: 10, count: 10), domain: 0...10, saturation: 0.9) == 1...9)
    }

    @Test func mapsBinsOntoAWiderDomain() {
        // total 100, budget 1 → 1/50 into bin 8, 1/50 back from the right edge of bin 40;
        // each bound rounds to the nearest integer (513.15 → 513, 2621.9 → 2622)
        let binWidth = 4095.0 / 64.0
        var counts = Array(repeating: 0, count: 64)
        counts[8] = 50
        counts[40] = 50
        let range = range(counts, domain: 0...4095, saturation: 0.01)
        #expect(range.lowerBound == Int((8.02 * binWidth).rounded()))
        #expect(range.upperBound == Int((40.98 * binWidth).rounded()))
        #expect(range == 513...2622)
    }
}
