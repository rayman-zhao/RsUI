import Foundation
import RsUI
import UWP
import WinUI
import WindowsFoundation

final class AdaptiveButtonPage: RsUI.Page {
    let url = URL(string: "rs://\(sampleModuleID)/adaptive-button")!
    var view: UIElement?
    var title: String { tr("Adaptive Button") }

    /// 一行里的三个按钮：读数要逐个读档位，而按钮自己的事件表强持闭包，闭包不能再强持它们 (成环)，所以由页面持有
    private var rowButtons: [AdaptiveButton] = []

    var header: Any? {
        featurePageHeader(
            title: tr("Adaptive Button"),
            description: tr(
                "A button that gives up parts as its width shrinks — icon + label, then label alone, then icon alone with the label as tooltip. The parent must limit its width."
            )
        )
    }

    var content: WinUI.UIElement? {
        featurePageContent([
            SettingsCard(content: makeSinglePanel()),
            SettingsCard(content: makeRowPanel()),
        ])
    }

    /// 一个按钮放进宽度可调的框里：拖滑杆依次经过三档，收到只剩图标时悬停看 tooltip
    private func makeSinglePanel() -> StackPanel {
        let panel: StackPanel = App.context.requireXaml(
            withString: """
                <StackPanel xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
                    Spacing="12">
                    <TextBlock Text="\(tr("One button in a resizable host"))" FontSize="14" />
                    <TextBlock FontSize="12" TextWrapping="Wrap" Foreground="{ThemeResource TextFillColorTertiaryBrush}"
                        Text="\(tr("Drag the slider: the button is icon + label while it fits, drops the icon next, and ends as a square icon button whose tooltip is the label."))" />
                    <!-- 最小值 50：按钮收到正方形图标按钮 (边长 32) 时正好不溢出——框自带 16 内边距与 2 边框 -->
                    <Slider x:Name="WidthSlider" Minimum="50" Maximum="360" Value="360" StepFrequency="1" IsThumbToolTipEnabled="False"
                        AutomationProperties.Name="\(tr("Host width"))" />
                    <TextBlock x:Name="WidthReadout" />
                    <Border x:Name="Host" HorizontalAlignment="Left" Padding="8" BorderThickness="1"
                        BorderBrush="{ThemeResource CardStrokeColorDefaultBrush}" CornerRadius="{ThemeResource ControlCornerRadius}" />
                    <TextBlock x:Name="ModeReadout" />
                </StackPanel>
                """)
        let slider: Slider = panel.requireElement("WidthSlider")
        let widthReadout: TextBlock = panel.requireElement("WidthReadout")
        let modeReadout: TextBlock = panel.requireElement("ModeReadout")
        let host: Border = panel.requireElement("Host")
        let button = AdaptiveButton(glyph: "\u{E845}", text: tr("Reset to default"))
        host.child = button

        let widthText = tr("Host width:")
        let modeText = tr("Mode:")
        func showWidth(_ width: Double) {
            widthReadout.text = "\(widthText) \(Int(width)) px"
        }
        func showMode(_ button: AdaptiveButton) {
            modeReadout.text = "\(modeText) \(modeName(button.contentMode))"
        }
        // host 是投影包装，出了这个函数只剩树在保活原生对象：闭包里必须强捕获，弱捕获一进来就是 nil
        slider.valueChanged.addHandler { sender, _ in
            guard let slider = sender as? Slider else { return }
            host.width = slider.value
            showWidth(slider.value)
        }
        // 宽度改了但档位没变时按钮尺寸不变，读数也就不用动；档位一变尺寸必变
        button.sizeChanged.addHandler { [weak button] _, _ in
            guard let button else { return }
            showMode(button)
        }
        showWidth(slider.value)
        showMode(button)
        host.width = slider.value
        return panel
    }

    /// 三个按钮平分一行 (Grid 的三个 * 列)：文字长的先收起图标，各按钮只看自己分到的宽度
    private func makeRowPanel() -> StackPanel {
        let panel: StackPanel = App.context.requireXaml(
            withString: """
                <StackPanel xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
                    Spacing="12">
                    <TextBlock Text="\(tr("Three buttons sharing a row"))" FontSize="14" />
                    <TextBlock FontSize="12" TextWrapping="Wrap" Foreground="{ThemeResource TextFillColorTertiaryBrush}"
                        Text="\(tr("Each star column measures its own button: the longer labels drop their icons first, while the short one keeps both the longest."))" />
                    <!-- 最小值 130：三个按钮都收到正方形图标按钮 (边长 32) 时正好不溢出——2×8 列间距，框自带 16 内边距与 2 边框 -->
                    <Slider x:Name="WidthSlider" Minimum="130" Maximum="640" Value="640" StepFrequency="1" IsThumbToolTipEnabled="False"
                        AutomationProperties.Name="\(tr("Row width"))" />
                    <TextBlock x:Name="WidthReadout" />
                    <Border x:Name="Host" HorizontalAlignment="Left" Padding="8" BorderThickness="1"
                        BorderBrush="{ThemeResource CardStrokeColorDefaultBrush}" CornerRadius="{ThemeResource ControlCornerRadius}">
                        <Grid x:Name="Row" ColumnDefinitions="*,*,*" ColumnSpacing="8" />
                    </Border>
                    <TextBlock x:Name="ModeReadout" TextWrapping="Wrap" />
                </StackPanel>
                """)
        let slider: Slider = panel.requireElement("WidthSlider")
        let widthReadout: TextBlock = panel.requireElement("WidthReadout")
        let modeReadout: TextBlock = panel.requireElement("ModeReadout")
        let host: Border = panel.requireElement("Host")
        let row: Grid = panel.requireElement("Row")
        rowButtons = [
            AdaptiveButton(glyph: "\u{E74E}", text: tr("Save")),
            AdaptiveButton(glyph: "\u{E845}", text: tr("Reset to default")),
            AdaptiveButton(glyph: "\u{E898}", text: tr("Export as PNG")),
        ]
        for (column, button) in rowButtons.enumerated() {
            try? Grid.setColumn(button, Int32(column))
            row.children.append(button)
        }

        let widthText = tr("Row width:")
        func showWidth(_ width: Double) {
            widthReadout.text = "\(widthText) \(Int(width)) px"
        }
        slider.valueChanged.addHandler { sender, _ in
            guard let slider = sender as? Slider else { return }
            host.width = slider.value
            showWidth(slider.value)
        }
        for button in rowButtons {
            button.sizeChanged.addHandler { [weak self] _, _ in self?.showRowModes(modeReadout) }
        }
        showWidth(slider.value)
        showRowModes(modeReadout)
        host.width = slider.value
        return panel
    }

    private func showRowModes(_ readout: TextBlock) {
        let modes = rowButtons.map { "\($0.text): \(modeName($0.contentMode))" }.joined(separator: " · ")
        readout.text = modes
    }

    private func modeName(_ mode: AdaptiveButton.ContentMode) -> String {
        switch mode {
        case .iconAndText: return tr("icon + label")
        case .textOnly: return tr("label only")
        case .iconOnly: return tr("icon only")
        }
    }
}
