import Foundation
import RsUI
import UWP
import WinUI
import WindowsFoundation

final class SpinBoxPage: RsUI.Page {
    let url = URL(string: "rs://\(sampleModuleID)/spin-box")!
    var view: UIElement?
    var title: String { tr("Spin Box") }

    var header: Any? {
        featurePageHeader(
            title: tr("Spin Box"),
            description: tr(
                "An integer spin box styled after NumberBox: the value is read-only and changes only through the up/down buttons — no typing, no clear button. Click or hold a button to step; Tab to a button for keyboard: Space/Enter or ↑/↓."
            )
        )
    }

    var content: WinUI.UIElement? {
        let valueCard = SettingsCard(content: makeValuePanel())
        let boundedCard = SettingsCard(content: makeBoundedPanel())

        return featurePageContent([valueCard, boundedCard])
    }

    private func makeValuePanel() -> WinUI.StackPanel {
        let box = SpinBox()
        box.width = 240

        let valueReadout = TextBlock()
        let changeReadout = TextBlock()

        let setButton = Button()
        setButton.content = tr("Set to 100")
        setButton.click.addHandler { _, _ in
            box.value = 100
        }

        let enableToggle = ToggleSwitch()
        enableToggle.header = tr("Enabled")
        enableToggle.isOn = box.isEnabled
        enableToggle.toggled.addHandler { _, _ in
            box.isEnabled = enableToggle.isOn
        }

        let row = StackPanel()
        row.orientation = .horizontal
        row.spacing = 12
        row.children.append(setButton)
        row.children.append(enableToggle)

        let panel = StackPanel()
        panel.orientation = .vertical
        panel.spacing = 12
        panel.children.append(makeSectionTitle(tr("Value and events")))
        panel.children.append(
            makeSectionSubtitle(
                tr(
                    "valueChanged fires only on real changes (programmatic too) and carries old and new; the value text can be selected and copied. The switch shows the disabled look."
                )))
        panel.children.append(box)
        panel.children.append(valueReadout)
        panel.children.append(changeReadout)
        panel.children.append(row)

        func update(_ value: Int) {
            valueReadout.text = "\(tr("Value:")) \(value)"
        }
        // 事件先行挂接，初始值经同一处回显。
        box.valueChanged.addHandler { _, change in
            update(change.new)
            changeReadout.text = "\(tr("Last change:")) \(change.old) → \(change.new)"
        }
        update(box.value)
        changeReadout.text = "\(tr("Last change:")) —"

        return panel
    }

    /// 控件最初的使用场景：两个通道偏移框并排放进 240 宽的一行；偏移要能一键回 0，两框都开了归位按钮。
    private func makeBoundedPanel() -> WinUI.StackPanel {
        let xBox = SpinBox(minimum: -999, maximum: 999)
        let yBox = SpinBox(minimum: -999, maximum: 999, step: 10)
        xBox.resetValue = 0
        yBox.resetValue = 0
        let readout = TextBlock()

        let leftColumn = ColumnDefinition()
        leftColumn.width = GridLength(value: 1, gridUnitType: .star)
        let rightColumn = ColumnDefinition()
        rightColumn.width = GridLength(value: 1, gridUnitType: .star)
        let row = Grid()
        row.columnDefinitions.append(leftColumn)
        row.columnDefinitions.append(rightColumn)
        row.columnSpacing = 8
        row.width = 240
        row.children.append(xBox)
        try? Grid.setColumn(yBox, 1)
        row.children.append(yBox)

        let panel = StackPanel()
        panel.orientation = .vertical
        panel.spacing = 12
        panel.children.append(makeSectionTitle(tr("Bounded range and step")))
        panel.children.append(
            makeSectionSubtitle(
                tr(
                    "minimum / maximum clamp the value and disable the button at the bound; step is the increment per press (right box: 10). Two boxes fit a 240-wide row."
                )))
        panel.children.append(
            makeSectionSubtitle(
                tr(
                    "Hover a box or Tab into it: while the value is not 0 a × appears beside the arrows and resets it (resetValue); it is collapsed otherwise, so the box width never changes."
                )))
        panel.children.append(row)
        panel.children.append(readout)

        func update() {
            readout.text = "X \(xBox.value)   Y \(yBox.value)"
        }
        xBox.valueChanged.addHandler { _, _ in update() }
        yBox.valueChanged.addHandler { _, _ in update() }
        update()

        return panel
    }
}
