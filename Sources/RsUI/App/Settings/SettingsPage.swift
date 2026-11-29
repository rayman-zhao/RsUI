import CppWinRT
import Foundation
import RsFoundation
import WinAppSDK
import WinUI
import WindowsFoundation

private func tr(_ keyAndValue: String) -> String {
    return App.context.tr(keyAndValue, table: "SettingsPage")
}

/// 构建所用 Swift 工具链版本（与随包分发的运行时 DLL 同源）。
/// 手工维护：升级工具链后按 `swift --version` 核对更新。
private let swiftToolchainVersion = "6.4.2"

/// 设置页面类，管理主题和语言偏好设置
class SettingsPage: Page {
    static let url = URL(string: "rs://ui/settings")!

    /// 视图不缓存：每次显示都经 content 重新构建，模块分组里随偏好变化的控件状态（如按钮是否可用）
    /// 取的都是当前值，前进/后退回来也不会停在旧状态。
    var view: WinUI.UIElement? {
        get { nil }
        set {}
    }
    /// 经 windowContextDidChange 投递；框架保证首次渲染前投递过，初值是无宿主的退化实例。
    private var context = WindowContext()
    var url: URL {
        return SettingsPage.url
    }
    var title: String { tr("title") }
    var header: Any? {
        return tr("title")
    }

    var content: UIElement? {
        let mainStackPanel = WinUI.StackPanel()
        mainStackPanel.orientation = .vertical
        mainStackPanel.spacing = 30
        mainStackPanel.padding = WinUI.Thickness(left: 32, top: 28, right: 32, bottom: 28)

        // MARK: - 外观
        mainStackPanel.children.append(
            SettingsGroup(title: tr("personalizationSection"), cards: [themeCard, languageCard], isExpandable: false))

        // MARK: - 各个模块
        for module in App.context.modules {
            if let group = module.settingsGroup(in: context) {
                mainStackPanel.children.append(group)
            }
        }

        // MARK: - 关于
        let year = Calendar.current.component(.year, from: Date())
        // 应用名与版权方同窗口标题一样走宿主 app 自备的 "App" 表（键为 productName / groupName）。
        let copyright = tr("copyright").replacingOccurrences(of: "%lld", with: "\(year)")
            .replacingOccurrences(of: "%@", with: App.context.tr(App.context.groupName, table: "App"))
        let aboutCard = SettingsExpander(
            App.context.iconPath ?? "",
            App.context.tr(App.context.productName, table: "App"),
            copyright,
            Bundle.main.executableURL?.version ?? "",
            [dependenciesCard]
        )
        mainStackPanel.children.append(SettingsGroup(title: tr("AboutTitle"), cards: [aboutCard], isExpandable: false))

        // MARK: - 总装视图
        let scrollViewer = ScrollViewer()
        scrollViewer.verticalScrollBarVisibility = .auto
        scrollViewer.content = mainStackPanel
        scrollViewer.maxWidth = 1200
        return scrollViewer
    }

    private var themeCard: SettingsCard {
        let combo = WinUI.ComboBox()
        combo.minWidth = 160
        combo.maxWidth = 220
        combo.horizontalAlignment = .stretch
        combo.fontSize = 14
        combo.padding = WinUI.Thickness(left: 12, top: 6, right: 12, bottom: 6)
        combo.itemsSource = single_threaded_vector_inspectable([tr("lightMode"), tr("darkMode")])
        combo.selectedIndex = App.context.theme.isDark ? Int32(1) : Int32(0)
        // ComboBox 无可见文字标签，为 UIA 提供与卡片标题一致的自动化名称。
        try? WinUI.AutomationProperties.setName(combo, tr("theme"))
        combo.selectionChanged.addHandler { sender, _ in
            guard let sender = sender as? ComboBox else { return }
            guard sender.selectedIndex >= 0 else { return }

            let theme = sender.selectedIndex == 1 ? AppTheme.dark : AppTheme.light
            if theme != App.context.theme {
                App.context.theme = theme
            }
        }

        return SettingsCard(headerIconGlyph: "\u{E790}", header: tr("theme"), description: tr("themeDescription"), content: combo)
    }

    private var languageCard: SettingsCard {
        let combo = WinUI.ComboBox()
        combo.minWidth = 160
        combo.maxWidth = 220
        combo.horizontalAlignment = .stretch
        combo.fontSize = 14
        combo.padding = WinUI.Thickness(left: 12, top: 6, right: 12, bottom: 6)
        combo.itemsSource = single_threaded_vector_inspectable(
            AppLanguage.availableCases.map { $0.displayName })
        combo.selectedIndex = Int32(
            AppLanguage.availableCases.firstIndex(of: App.context.language) ?? 0)
        // ComboBox 无可见文字标签，为 UIA 提供与卡片标题一致的自动化名称。
        try? WinUI.AutomationProperties.setName(combo, tr("language"))
        combo.selectionChanged.addHandler { sender, _ in
            guard let sender = sender as? WinUI.ComboBox else { return }

            let index = Int(sender.selectedIndex)
            guard index >= 0, index < AppLanguage.availableCases.count else { return }
            let language = AppLanguage.availableCases[index]
            if language != App.context.language {
                App.context.language = language
            }
        }

        return SettingsCard(headerIconGlyph: "\u{E775}", header: tr("language"), description: tr("languageDescription"), content: combo)
    }

    private var dependenciesCard: SettingsCard {
        let wasdk = HyperlinkButton()
        wasdk.content = "Windows App SDK \(RuntimeInfo.sdkVersion)"
        wasdk.navigateUri = Uri("https://aka.ms/windowsappsdk")
        wasdk.padding = WinUI.Thickness(left: 0, top: 4, right: 0, bottom: 4)

        let winui = HyperlinkButton()
        winui.content = "WinUI 3"
        winui.navigateUri = Uri("https://aka.ms/winui")
        winui.padding = WinUI.Thickness(left: 0, top: 4, right: 0, bottom: 4)

        let winrt = HyperlinkButton()
        winrt.content = "Swift/WinRT"
        winrt.navigateUri = Uri("https://github.com/thebrowsercompany/swift-winrt")
        winrt.padding = WinUI.Thickness(left: 0, top: 4, right: 0, bottom: 4)

        let swift = HyperlinkButton()
        swift.content = "Swift \(swiftToolchainVersion)"
        swift.navigateUri = Uri("https://www.swift.org")
        swift.padding = WinUI.Thickness(left: 0, top: 4, right: 0, bottom: 4)

        let depends = WinUI.StackPanel()
        depends.children.append(wasdk)
        depends.children.append(winui)
        depends.children.append(winrt)
        depends.children.append(swift)

        return SettingsCard(header: tr("Dependencies & references"), description: depends)
    }

    func windowContextDidChange(to context: WindowContext) {
        self.context = context
    }
}
