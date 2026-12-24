import Foundation
import RsFoundation
import RsUI
import UWP
import WinUI

final class ViewerPage: RsUI.Page {
    var view: UIElement?
    var context: WindowContext?

    func windowContextDidChange(to context: WindowContext) {
        self.context = context
    }

    let url = URL(string: "rs://\(sampleModuleID)/viewer")!
    var title: String { tr("Viewer") }

    var content: WinUI.UIElement? {
        let viewer = Viewer()

        let border = Border()
        border.background = WinUI.SolidColorBrush(UWP.Color(a: 0xff, r: 0xff, g: 0x00, b: 0x00))
        let centerText = TextBlock()
        centerText.text = tr("Viewer center content")

        centerText.horizontalAlignment = .center
        centerText.verticalAlignment = .center
        border.child = centerText
        viewer.centerContent = border

        guard let loaded = (try? XamlReader.load(tr(xaml: xamlUI))) as? Grid else {
            log.warning("ViewerPage: failed to load viewer chrome XAML")
            return viewer
        }
        let fsbtn = (try? loaded.findName("FullscreenButton")) as? Button
        fsbtn?.click.addHandler { [weak self] _, _ in
            guard let context = self?.context else { return }
            if context.isInFullscreen {
                context.exitFullscreen()
            } else {
                context.enterFullscreen()
            }
        }
        let overlayPanel = (try? XamlReader.load(tr(xaml: overlayXAML))) as? Grid
        if overlayPanel == nil {
            log.warning("ViewerPage: failed to load viewer overlay XAML")
        }
        let initButton = (try? loaded.findName("SimulateInitButton")) as? Button
        initButton?.click.addHandler { [weak viewer] _, _ in
            guard let viewer, let overlayPanel else { return }
            viewer.overlayContent = overlayPanel
            Task { @MainActor [weak viewer] in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                // 连点保护：只清除仍是本次设置的覆盖层。
                guard let viewer, viewer.overlayContent === overlayPanel else { return }
                viewer.overlayContent = nil
            }
        }
        viewer.topContent = loaded

        let leftText = TextBlock()
        leftText.text = tr("Viewer left pane")
        leftText.horizontalAlignment = .center
        leftText.verticalAlignment = .center
        viewer.leftContent = leftText

        let rightPane = SettingsPanel()
        var groups: [SettingsGroup] = []
        for i in 0..<8 {
            let title = String(format: tr("Group %d"), Int32(i))
            let card = SettingsCard(header: title)
            card.isClickEnabled = true
            card.click.addHandler { _, _ in
                let l = TextBlock()
                l.verticalAlignment = .center
                l.text = title
                // 演示 navigateBack：由页面自己回到主面板，等同点击返回键
                let programmaticBackButton = Button()
                programmaticBackButton.verticalAlignment = .center
                programmaticBackButton.content = tr("Programmatic back")
                let header = StackPanel()
                header.orientation = .horizontal
                header.spacing = 8
                header.children.append(l)
                header.children.append(programmaticBackButton)

                // 二级页不提供滚动，显示与滚动方式由 client 决定：
                // 首组演示自滚动控件（ItemsView 自带内部 ScrollView）直接传入，
                // 其余组演示普通内容自行包 ScrollView。
                let content: UIElement
                if i == 0 {
                    let itemsView = RsUI.ItemsView { id in
                        let tile = TextBlock()
                        tile.text = id
                        tile.textWrapping = .wrap
                        tile.padding = Thickness(left: 12, top: 10, right: 12, bottom: 10)
                        return tile
                    }
                    let gridLayout = UniformGridLayout()
                    gridLayout.minItemWidth = 160
                    gridLayout.minItemHeight = 56
                    gridLayout.minRowSpacing = 4
                    gridLayout.minColumnSpacing = 4
                    itemsView.layout = gridLayout
                    itemsView.setIds((0..<60).map { String(format: tr("Snapshot %d"), Int32($0)) })
                    content = itemsView
                } else {
                    let scroller = ScrollView()
                    let listPanel = StackPanel()
                    listPanel.spacing = 16
                    for j in 0..<20 {
                        listPanel.children.append(
                            SettingsCard(header: String(format: tr("Second Item %d"), Int32(j))))
                    }
                    scroller.content = listPanel
                    content = scroller
                }

                // 共用面板的调用方靠 secondPageContent 辨认：面板上正是这页时才返回
                programmaticBackButton.click.addHandler { [weak rightPane] _, _ in
                    guard rightPane?.secondPageContent === content else { return }
                    rightPane?.navigateBack()
                }
                rightPane.navigateTo(label: header, content: content)
            }
            let card2 = SettingsCard(header: String(format: tr("Group %d Not Clickable"), Int32(i)))
            groups.append(rightPane.append(glyph: "\u{F0E3}", title: title, cards: [card, card2]))
        }

        // 演示 setGroup：切换第 4 个组的显隐（组体动画 + 头部按钮随之消失）。
        let demoGroup = groups[3]
        var demoGroupVisible = true
        let toggleButton = (try? loaded.findName("ToggleGroupButton")) as? AppBarButton
        toggleButton?.click.addHandler { [weak rightPane] _, _ in
            guard let rightPane else { return }

            demoGroupVisible.toggle()
            rightPane.setGroup(demoGroup, visible: demoGroupVisible)
        }

        viewer.rightContent = rightPane

        let bottomText = TextBlock()
        bottomText.text = tr("Viewer bottom pane")
        bottomText.horizontalAlignment = .center
        bottomText.verticalAlignment = .center
        viewer.bottomContent = bottomText

        return viewer
    }

    /// 模拟「初始化中」状态的全控件覆盖层：实心底色 + 居中 ProgressRing。
    private var overlayXAML: String {
        """
        <Grid xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
            xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
            Background="{ThemeResource SolidBackgroundFillColorBaseBrush}">
            <StackPanel Spacing="12" HorizontalAlignment="Center" VerticalAlignment="Center">
                <ProgressRing Width="40" Height="40"/>
                <TextBlock Text="{x:Tr Initializing…}" HorizontalAlignment="Center"/>
            </StackPanel>
        </Grid>
        """
    }

    private var xamlUI: String {
        """
        <Grid xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
            xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Background="Blue">
            <Grid.Resources>
                <ResourceDictionary>
                    <Style x:Key="ViewerChromeAppBarButtonStyle" TargetType="AppBarButton">
                        <Setter Property="Width" Value="48"/>
                        <Setter Property="LabelPosition" Value="Collapsed" />
                    </Style>
                </ResourceDictionary>
            </Grid.Resources>
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*" />
                <ColumnDefinition Width="Auto" />
                <ColumnDefinition Width="Auto" />
                <ColumnDefinition Width="Auto" />
            </Grid.ColumnDefinitions>
            <TextBlock x:Name="TopHost" Grid.Column="0" Text="{x:Tr The Viewer Toolbar}" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            <AppBarButton x:Name="SimulateInitButton" Icon="Sync" Grid.Column="1" Style="{StaticResource ViewerChromeAppBarButtonStyle}" ToolTipService.ToolTip="{x:Tr Simulate initialization}">
            </AppBarButton>
            <AppBarButton x:Name="ToggleGroupButton" Grid.Column="2" Style="{StaticResource ViewerChromeAppBarButtonStyle}" ToolTipService.ToolTip="{x:Tr Toggle group visibility}">
                <FontIcon Glyph="&#xE890;"/>
            </AppBarButton>
            <AppBarButton x:Name="FullscreenButton" Icon="Fullscreen" Grid.Column="3" Style="{StaticResource ViewerChromeAppBarButtonStyle}">
            </AppBarButton>
        </Grid>
        """
    }
}
