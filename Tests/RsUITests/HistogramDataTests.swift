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
}
