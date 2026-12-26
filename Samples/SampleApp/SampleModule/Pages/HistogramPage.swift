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
                "An image's tone histogram with two thumbs on its baseline: the selection is its black / white point, curves outside are faded and clipped. Drag a thumb, drag between the thumbs to slide both, click the chart, or press the corner button to auto-set."
            )
        )
    }

    var content: WinUI.UIElement? {
        featurePageContent([makeSingleChannelCard(), makeRGBCard()])
    }

    // MARK: - Synthetic data

    /// 合成的 256 格灰阶直方图:若干正态峰叠加后取整。
    private static func mixture(_ peaks: (center: Double, spread: Double, weight: Double)...) -> [Double] {
        (0..<256).map { level in
            peaks.reduce(0.0) { sum, peak in
                sum + peak.weight * exp(-pow(Double(level) - peak.center, 2) / (2 * peak.spread * peak.spread))
            }.rounded()
        }
    }

    private static let sources: [(title: String, bins: [Double])] = [
        ("Low contrast", mixture((center: 128, spread: 26, weight: 1200))),
        ("High contrast", mixture((center: 46, spread: 18, weight: 800), (center: 214, spread: 20, weight: 800))),
        ("Underexposed", mixture((center: 18, spread: 12, weight: 1400), (center: 74, spread: 30, weight: 260))),
    ]

    /// 每个通道一个主峰,外加亮场切片白底形成的共同尖峰。
    private static let rgbData = Histogram.Data.rgb(
        red: mixture((center: 196, spread: 42, weight: 900), (center: 252, spread: 2.5, weight: 500)),
        green: mixture((center: 168, spread: 48, weight: 1000), (center: 252, spread: 2.5, weight: 500)),
        blue: mixture((center: 150, spread: 54, weight: 800), (center: 252, spread: 2.5, weight: 500)))

    // MARK: - Cards

    private func makeSingleChannelCard() -> SettingsCard {
        let histogram = Histogram(data: .single(Self.sources[0].bins), lowerValue: 40, upperValue: 216)
        let mapping = makeMappingBar()
        let readout = TextBlock()

        func update(_ range: ClosedRange<Double>) {
            readout.text = String(format: "%d – %d", Int(range.lowerBound), Int(range.upperBound))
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
                histogram.data = .single(Self.sources[index].bins)
            }
        }

        let stylePicker = RadioButtons()
        stylePicker.header = tr("Curve style")
        stylePicker.items.append(tr("Filled area"))
        stylePicker.items.append(tr("Line"))
        stylePicker.maxColumns = 2
        stylePicker.selectionChanged.addHandler { sender, _ in
            histogram.curveStyle = (sender as? RadioButtons)?.selectedIndex == 1 ? .line : .area
        }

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
        let histogram = Histogram(data: Self.rgbData, lowerValue: 24, upperValue: 236)
        histogram.showsValues = true

        // 直接放进 StackPanel,没有高度可填:控件落到 96 的最小高度。
        let panel = StackPanel()
        panel.orientation = .vertical
        panel.children.append(histogram)

        let card = SettingsCard(
            headerIconGlyph: "\u{E790}",
            header: tr("RGB"),
            description: tr(
                "Three channels overlaid in their own colours on one vertical scale; auto contrast uses the sum of the three. showsValues puts the current range in the corner; in a StackPanel the control falls back to its 96 minimum."
            ),
            content: panel)
        card.contentAlignment = .vertical
        return card
    }

    // MARK: - Shared factories

    /// 灰阶映射预览条:选区内黑→白线性过渡,区间外裁成纯黑 / 纯白。
    private func makeMappingBar() -> (element: Border, update: (ClosedRange<Double>) -> Void) {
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
            blackAtLower.offset = range.lowerBound / 255
            whiteAtUpper.offset = range.upperBound / 255
        })
    }
}
