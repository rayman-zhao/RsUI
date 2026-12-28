import Foundation
import RsUI
import UWP
import WinUI
import WindowsFoundation

final class HistogramPage: RsUI.Page {
    var view: UIElement?
    let url = URL(string: "rs://\(sampleModuleID)/histogram")!
    var title: String { tr("Histogram") }

    var header: Any? {
        featurePageHeader(
            title: tr("Histogram"),
            description: tr(
                "An image's tone histogram with two thumbs on its baseline: the selection is its black / white point, curves outside are faded and clipped. Drag a thumb, drag between the thumbs to slide both, click the chart, or press the auto button (left / centre / right / hidden; hidden by default) to auto-set."
            )
        )
    }

    var content: WinUI.UIElement? {
        featurePageContent([
            makeSingleChannelCard(), makeRGBCard(), makeLateDataCard(), makeDarkChartCard(),
        ])
    }

    // MARK: - Synthetic data

    /// 一张 512 × 512 缩略图的像素数:每个通道的计数加起来就这么多,对应 RsSlide 的 pixelCount。
    private static let pixelCount = 512 * 512

    /// 合成的 256 格灰阶直方图:若干正态峰叠加,缩放到一共 `pixelCount` 个像素后取整。
    private static func mixture(_ peaks: (center: Double, spread: Double, weight: Double)...) -> [Int] {
        let raw = (0..<256).map { level in
            peaks.reduce(0.0) { sum, peak in
                sum + peak.weight * exp(-pow(Double(level) - peak.center, 2) / (2 * peak.spread * peak.spread))
            }
        }
        let sum = raw.reduce(0.0, +)
        return raw.map { Int(($0 / sum * Double(pixelCount)).rounded()) }
    }

    private static let sources: [(title: String, data: HistogramView.Data)] = [
        ("Low contrast", .gray(counts: mixture((center: 128, spread: 26, weight: 1200)), total: pixelCount)),
        (
            "High contrast",
            .gray(
                counts: mixture((center: 46, spread: 18, weight: 800), (center: 214, spread: 20, weight: 800)),
                total: pixelCount)
        ),
        (
            "Underexposed",
            .gray(
                counts: mixture((center: 18, spread: 12, weight: 1400), (center: 74, spread: 30, weight: 260)),
                total: pixelCount)
        ),
    ]

    /// 每个通道一个主峰,外加亮场切片白底形成的共同尖峰;按 RsSlide 的形态 (分量数组 + 总数) 构造。
    private static let rgbData = HistogramView.Data(
        channelCounts: [
            mixture((center: 196, spread: 42, weight: 900), (center: 252, spread: 2.5, weight: 500)),
            mixture((center: 168, spread: 48, weight: 1000), (center: 252, spread: 2.5, weight: 500)),
            mixture((center: 150, spread: 54, weight: 800), (center: 252, spread: 2.5, weight: 500)),
        ],
        total: pixelCount)

    /// 几种有代表性的通道绘制顺序 (先画的在下):默认的 H&E 顺序、通道顺序、绿在上。
    private static let channelOrders: [(title: String, order: [HistogramView.Channel])] = [
        ("Blue → Green → Red (H&E)", [.blue, .green, .red]),
        ("Red → Green → Blue", [.red, .green, .blue]),
        ("Blue → Red → Green", [.blue, .red, .green]),
    ]

    /// 自动对比度按钮的位置选项,顺序与 RadioButtons 的下标对应。
    private static let autoButtonPlacements: [(title: String, placement: HistogramView.AutoButtonPlacement)] = [
        ("Left", .left),
        ("Centre", .center),
        ("Right", .right),
        ("Hidden", .hidden),
    ]

    // MARK: - Cards

    private func makeSingleChannelCard() -> SettingsCard {
        let histogram = HistogramView(data: Self.sources[0].data, lowerValue: 40, upperValue: 216)
        let mapping = makeMappingBar()
        let readout = TextBlock()

        // 控件自己不显示数值:读数放应用这边。
        func update(_ range: ClosedRange<Int>) {
            readout.text = "\(range.lowerBound) – \(range.upperBound)"
            mapping.update(range)
        }
        histogram.valueChanged.addHandler { _, change in update(change.new) }
        update(histogram.range)

        let sourcePicker = RadioButtons()
        sourcePicker.header = tr("Histogram source")
        for source in Self.sources {
            sourcePicker.items.append(tr(source.title))
        }
        sourcePicker.maxColumns = 3
        sourcePicker.selectedIndex = 0
        sourcePicker.selectionChanged.addHandler { sender, _ in
            let index = Int((sender as? RadioButtons)?.selectedIndex ?? 0)
            if Self.sources.indices.contains(index) {
                histogram.data = Self.sources[index].data
            }
        }

        let stylePicker = RadioButtons()
        stylePicker.header = tr("Curve style")
        stylePicker.items.append(tr("Filled area"))
        stylePicker.items.append(tr("Line"))
        stylePicker.maxColumns = 2
        stylePicker.selectedIndex = 0
        stylePicker.selectionChanged.addHandler { sender, _ in
            histogram.curveStyle = (sender as? RadioButtons)?.selectedIndex == 1 ? .line : .area
        }

        // 按钮默认隐藏,这里显式选居中;四种位置实时切换。
        let placementPicker = RadioButtons()
        placementPicker.header = tr("Auto button")
        for entry in Self.autoButtonPlacements {
            placementPicker.items.append(tr(entry.title))
        }
        placementPicker.maxColumns = 4
        placementPicker.selectedIndex = 1
        placementPicker.selectionChanged.addHandler { sender, _ in
            let index = Int((sender as? RadioButtons)?.selectedIndex ?? 0)
            if Self.autoButtonPlacements.indices.contains(index) {
                histogram.autoButtonPlacement = Self.autoButtonPlacements[index].placement
            }
        }
        histogram.autoButtonPlacement = .center

        let enableToggle = ToggleSwitch()
        enableToggle.header = tr("Enabled")
        enableToggle.isOn = histogram.isEnabled
        enableToggle.verticalAlignment = .center
        enableToggle.toggled.addHandler { _, _ in
            histogram.isEnabled = enableToggle.isOn
        }

        let pickers = StackPanel()
        pickers.orientation = .horizontal
        pickers.spacing = 32
        pickers.children.append(sourcePicker)
        pickers.children.append(stylePicker)
        pickers.children.append(placementPicker)
        pickers.children.append(enableToggle)

        let host = Grid()
        host.height = 140
        host.children.append(histogram)

        let panel = StackPanel()
        panel.orientation = .vertical
        panel.spacing = 12
        panel.children.append(pickers)
        panel.children.append(host)
        panel.children.append(mapping.element)
        panel.children.append(readout)

        let card = SettingsCard(
            headerIconGlyph: "\u{E7A1}",
            header: tr("Image contrast"),
            description: tr(
                "The bar previews the mapping: tones inside the selection stretch from black to white, tones outside are clipped. The control fills the height it is given (140 here)."
            ),
            content: panel)
        card.contentAlignment = .vertical
        return card
    }

    private func makeRGBCard() -> SettingsCard {
        // 先建控件、数据后到:init 不带 data,稍后再设。
        let histogram = HistogramView(lowerValue: 24, upperValue: 236)
        histogram.data = Self.rgbData

        let orderPicker = RadioButtons()
        orderPicker.header = tr("Channel order")
        for entry in Self.channelOrders {
            orderPicker.items.append(tr(entry.title))
        }
        orderPicker.maxColumns = 3
        orderPicker.selectedIndex = 0
        orderPicker.selectionChanged.addHandler { sender, _ in
            let index = Int((sender as? RadioButtons)?.selectedIndex ?? 0)
            if Self.channelOrders.indices.contains(index) {
                histogram.channelOrder = Self.channelOrders[index].order
            }
        }

        // 直接放进 StackPanel,没有高度可填:控件落到 96 的最小高度。
        let panel = StackPanel()
        panel.orientation = .vertical
        panel.children.append(orderPicker)
        panel.children.append(histogram)

        let card = SettingsCard(
            headerIconGlyph: "\u{E790}",
            header: tr("RGB"),
            description: tr(
                "Auto contrast sums the three channels. Overlap favours the last-drawn channel (channelOrder); the default, blue, green, red, suits H&E slides — red (nuclei vs. eosin) stays on top."
            ),
            content: panel)
        card.contentAlignment = .vertical
        return card
    }

    /// 数据晚于布局到达 (Ruslan 的用法:控件随面板先布局,切片打开后直方图才到)。选区的裁剪只挂在激活的
    /// 曲线上、激活集随数据在灰阶与 RGB 之间切换,数据变化必须一并刷新裁剪,否则新激活那组只剩淡显层。
    private func makeLateDataCard() -> SettingsCard {
        let histogram = HistogramView(lowerValue: 24, upperValue: 236)

        let rgbButton = Button()
        rgbButton.content = tr("Deliver RGB")
        rgbButton.click.addHandler { [weak histogram] _, _ in histogram?.data = Self.rgbData }
        let grayButton = Button()
        grayButton.content = tr("Deliver gray")
        grayButton.click.addHandler { [weak histogram] _, _ in histogram?.data = Self.sources[1].data }

        // 没有控件按钮的用法:直接拿数据算范围——一个按钮处理多条通道 (Ruslan 的通道页脚) 就走这条
        let autoButton = Button()
        autoButton.content = tr("Auto-set from data")
        autoButton.click.addHandler { [weak histogram] _, _ in
            guard let histogram, let range = histogram.data.autoRange(domain: 0...255) else { return }
            histogram.range = range
        }

        let buttons = StackPanel()
        buttons.orientation = .horizontal
        buttons.spacing = 8
        buttons.children.append(rgbButton)
        buttons.children.append(grayButton)
        buttons.children.append(autoButton)

        let panel = StackPanel()
        panel.orientation = .vertical
        panel.children.append(buttons)
        panel.children.append(histogram)

        let card = SettingsCard(
            headerIconGlyph: "\u{E790}",
            header: tr("Data after layout"),
            description: tr(
                "Laid out empty first, data arriving on a button: the selection clip lives on the active curves, so a data change refreshes it — solid inside the selection, faded outside."
            ),
            content: panel)
        card.contentAlignment = .vertical
        return card
    }

    /// 图像查看器的样子:黑底白线的图表框,框内按深色主题取色,与窗口主题无关。
    private func makeDarkChartCard() -> SettingsCard {
        let gray = HistogramView(data: Self.sources[1].data, lowerValue: 12, upperValue: 244)
        gray.chartStyle = .dark
        let rgb = HistogramView(data: Self.rgbData, lowerValue: 24, upperValue: 236)
        rgb.chartStyle = .dark

        let host = Grid()
        host.height = 140
        host.columnSpacing = 24
        host.columnDefinitions.append(ColumnDefinition())
        host.columnDefinitions.append(ColumnDefinition())
        host.children.append(gray)
        try? Grid.setColumn(rgb, 1)
        host.children.append(rgb)

        let card = SettingsCard(
            headerIconGlyph: "\u{E790}",
            header: tr("Dark chart"),
            description: tr(
                "chartStyle = .dark is the image-viewer look: a rounded black chart box with a white gray curve, always in the dark theme; the track and thumbs sit below the box in the app's colours."
            ),
            content: host)
        card.contentAlignment = .vertical
        return card
    }

    // MARK: - Shared factories

    /// 灰阶映射预览条:选区内黑→白线性过渡,区间外裁成纯黑 / 纯白。
    private func makeMappingBar() -> (element: Border, update: (ClosedRange<Int>) -> Void) {
        let blackAtLower = GradientStop()
        blackAtLower.color = Color(a: 255, r: 0, g: 0, b: 0)
        let whiteAtUpper = GradientStop()
        whiteAtUpper.color = Color(a: 255, r: 255, g: 255, b: 255)
        let whiteToEnd = GradientStop()
        whiteToEnd.color = Color(a: 255, r: 255, g: 255, b: 255)
        whiteToEnd.offset = 1

        let stops = GradientStopCollection()
        stops.append(blackAtLower)
        stops.append(whiteAtUpper)
        stops.append(whiteToEnd)
        let brush = LinearGradientBrush()
        brush.startPoint = Point(x: 0, y: 0)
        brush.endPoint = Point(x: 1, y: 0)
        brush.gradientStops = stops

        let bar = Border()
        bar.height = 12
        bar.cornerRadius = CornerRadius.make(uniformRadius: 2)
        bar.background = brush
        return (bar, { range in
            blackAtLower.offset = Double(range.lowerBound) / 255
            whiteAtUpper.offset = Double(range.upperBound) / 255
        })
    }
}
