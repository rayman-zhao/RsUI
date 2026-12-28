import Testing

@testable import RsUI

@Suite struct HistogramDataTests {
    private let counts = [10, 20, 30, 40]

    @Test func channelCountsInitPicksTheCase() {
        #expect(HistogramView.Data(channelCounts: [counts], total: 100) == .gray(counts: counts, total: 100))
        #expect(
            HistogramView.Data(channelCounts: [counts, counts, counts], total: 100)
                == .rgb(red: counts, green: counts, blue: counts, total: 100))
    }

    @Test func totalReadsBackFromEitherCase() {
        #expect(HistogramView.Data(channelCounts: [counts], total: 100).total == 100)
        #expect(HistogramView.Data(channelCounts: [counts, counts, counts], total: 60).total == 60)
    }

    @Test func hasCountsNeedsANonZeroBin() {
        #expect(!HistogramView.Data.empty.hasCounts)
        #expect(!HistogramView.Data(channelCounts: [[0, 0, 0, 0]], total: 100).hasCounts)
        #expect(HistogramView.Data(channelCounts: [counts], total: 100).hasCounts)
    }

    /// 没有控件、只要算法的用法:RGB 按三通道计数之和算,总数乘通道数
    @Test func autoRangeIsTheAlgorithmOnTheChannelSum() {
        let saturation = HistogramAutoContrast.defaultSaturation
        let gray = HistogramView.Data(channelCounts: [counts], total: 100)
        #expect(
            gray.autoRange(domain: 0...255)
                == HistogramAutoContrast.range(counts: counts, total: 100, domain: 0...255, saturation: saturation))

        let green = [40, 30, 20, 10]
        let blue = [0, 0, 100, 0]
        let summed = zip(counts, zip(green, blue)).map { $0 + $1.0 + $1.1 }
        let rgb = HistogramView.Data(channelCounts: [counts, green, blue], total: 100)
        #expect(
            rgb.autoRange(domain: 0...255)
                == HistogramAutoContrast.range(counts: summed, total: 300, domain: 0...255, saturation: saturation))
    }

    @Test func autoRangeIsNilWithoutCounts() {
        #expect(HistogramView.Data.empty.autoRange(domain: 0...255) == nil)
        #expect(HistogramView.Data(channelCounts: [[0, 0]], total: 100).autoRange(domain: 0...255) == nil)
    }
}
