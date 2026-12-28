import Foundation
import Observation
import RsFoundation
import RsUI
import UWP
import WinAppSDK
import WinUI
import WindowsFoundation

/// SampleApp 演示文案统一走专用表 `SampleApp.xcstrings`；框架字符串仍留在默认 Localizable 表。
let sampleTrTable = "SampleApp"

/// 构建所用 Swift 工具链版本（与随包分发的运行时 DLL 同源）。
/// 手工维护：升级工具链后按 `swift --version` 核对更新。
private let swiftToolchainVersion = "6.4.4"

func tr(_ keyAndValue: String) -> String {
    let text = App.context.tr(keyAndValue, table: sampleTrTable)
    return (text == keyAndValue && App.context.language == .zh_CN) ? "待翻译（\(keyAndValue)）" : text
}

func tr(xaml: String) -> String {
    App.context.tr(xaml: xaml, table: sampleTrTable)
}

/// 模块 id 的唯一来源：页面 URL 与导航项统一用它拼 `rs://` 路由。
let sampleModuleID = "sample"

@Observable
final class SampleModule: @MainActor Module {
    let id = sampleModuleID
    var state = "loading"

    init() {
        log.info("SampleModule init")
    }
    deinit {
        log.info("SampleModule deinit")
    }

    func titleBarRightHeaderItem(in context: WindowContext) -> UIElement? {
        let ring = ProgressRing()
        startObserving { [weak self] in
            self?.state
        } onChanged: { value in
            if value == "loading" {
                ring.isActive = true
                return true
            } else {
                // state 是一次性 loading（结束后不会再回 "loading"），用 in-band false 停止观察；
                // 若将来 state 会复用 loading，这里应改回 return true
                ring.isActive = false
                return false
            }
        }

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(5))
            self?.state = ""
        }

        return ring
    }

    func navigationViewMenuItems(in context: WindowContext) -> [NavigationViewItemBase] {
        let header = NavigationViewItemHeader()
        header.content = tr("Samples")

        // Action-icon demos: the glyph is hidden until the row is hovered (or focused) and
        // reveals itself like the TabView close button. Each one exercises a different
        // action surface: new window and batch tab opening.
        let newWindowActionURL = URL(string: "rs://\(id)/new-window")!
        let batchActionURLs: [URL] = [
            URL(string: "rs://\(id)")!,
            URL(string: "rs://\(id)/navigation")!,
            URL(string: "rs://\(id)/openorfocus")!,
        ]

        let items: [NavigationViewItemBase] = [
            header,
            NavigationViewItem.build(
                iconGlyph: "\u{E80F}", label: tr("Overview"), url: "rs://\(id)"),
            NavigationViewItem.build(
                iconGlyph: "\u{E740}", label: tr("Fullscreen"), url: "rs://\(id)/fullscreen"),
            NavigationViewItem.build(
                iconGlyph: "\u{ECCD}", label: tr("Navigation Modes"), url: "rs://\(id)/navigation"),
            NavigationViewItem.build(
                iconGlyph: "\u{E700}", label: tr("Navigation Style"),
                url: "rs://\(id)/navigation-style"),
            NavigationViewItem.build(
                iconGlyph: "\u{E8A7}", label: tr("Open or Focus"), url: "rs://\(id)/openorfocus"),
            NavigationViewItemWithAction(
                iconGlyph: "\u{E8FD}", label: tr("Batch Open"), url: "rs://\(id)/batch-open",
                actionGlyph: "\u{E710}",
                actionTooltip: tr("Open three sample pages as tabs"),
                actionHandler: { _, _ in
                    _ = context.open(batchActionURLs, mode: .newTab)
                }
            ),
            NavigationViewItemWithAction(
                iconGlyph: "\u{E78B}", label: tr("New Window"), url: "rs://\(id)/new-window",
                actionGlyph: "\u{E8F4}",
                actionTooltip: tr("Open this page in a new window"),
                actionHandler: { _, _ in
                    App.context.openNewWindow(with: [newWindowActionURL])
                }
            ),
            NavigationViewItem.build(
                iconGlyph: "\u{E771}", label: tr("Appearance"), url: "rs://\(id)/appearance"),
            NavigationViewItem.build(
                iconGlyph: "\u{E8B7}", label: tr("Picker"), url: "rs://\(id)/picker"),
            NavigationViewItem.build(
                iconGlyph: "\u{E838}", label: tr("Reveal in File Explorer"),
                url: "rs://\(id)/reveal"),
            NavigationViewItem.build(
                iconGlyph: "\u{E91B}", label: tr("Viewer"), url: "rs://\(id)/viewer"),
            NavigationViewItem.build(
                iconGlyph: "\u{E946}", label: tr("Range Slider"), url: "rs://\(id)/range-slider"),
            NavigationViewItem.build(
                iconGlyph: "\u{E7A1}", label: tr("Histogram"), url: "rs://\(id)/histogram"),
            NavigationViewItem.build(
                iconGlyph: "\u{E8EF}", label: tr("Spin Box"), url: "rs://\(id)/spin-box"),
            NavigationViewItem.build(
                iconGlyph: "\u{E845}", label: tr("Adaptive Button"), url: "rs://\(id)/adaptive-button"),
            NavigationViewItem.build(
                iconGlyph: "\u{E787}", label: tr("Cascade Date Picker"),
                url: "rs://\(id)/cascade-date-picker"),
            NavigationViewItem.build(
                iconGlyph: "\u{E8CB}", label: tr("Annotated ScrollBar"),
                url: "rs://\(id)/annotated-scroll-bar"),
            itemsViewNavItem(id: id),
            NavigationViewItem.build(
                iconGlyph: "\u{E73E}", label: tr("Toggle Buttons"), url: "rs://\(id)/toggle-buttons"),
            NavigationViewItem.build(
                iconGlyph: "\u{E8B9}", label: tr("Image Toggle Buttons"),
                url: "rs://\(id)/image-toggle-buttons"),
            NavigationViewItem.build(
                iconGlyph: "\u{E786}", label: tr("Image Carousel"),
                url: "rs://\(id)/image-carousel"),
        ]
        return items
    }

    /// “条目视图”导航项：交互演示页 + 文档页作为嵌套子项。
    private func itemsViewNavItem(id: String) -> NavigationViewItemBase {
        let item = NavigationViewItem.build(
            iconGlyph: "\u{E8E5}", label: tr("Items View"), url: "rs://\(id)/items-view")
        item.menuItems.append(
            NavigationViewItem.build(
                iconGlyph: "\u{E70F}", label: tr("Documentation"), url: "rs://\(id)/items-view-doc"))
        return item
    }

    func navigationViewFooterMenuItems(in context: WindowContext) -> [NavigationViewItemBase] {
        let header = NavigationViewItemHeader()
        header.content = tr("Footer")
        let pickerItem = NavigationViewItemWithAction(
            iconGlyph: "\u{E8B7}",
            label: tr("Folder Picker"),
            url: "rs://\(id)/footer-picker",
            actionGlyph: "\u{E8B7}",
            actionTooltip: tr("Pick a folder right from the nav"),
            actionHandler: { _, _ in
                context.pickFolder { path in
                    log.info("picked folder: \(String(describing: path))")
                }
            }
        )
        return [NavigationViewItemSeparator(), header, pickerItem]
    }

    func settingsGroup(in context: WindowContext) -> SettingsGroup? {
        let toggle = ToggleSwitch()
        toggle.isOn = true
        toggle.onContent = tr("On")
        toggle.offContent = tr("Off")
        let basicCard = SettingsCard(
            headerIconGlyph: "\u{E946}",
            header: tr("Basic SettingsCard"),
            description: tr(
                "Header icon + description + right-side control. The minimal Fluent-style settings row."
            ),
            content: toggle
        )

        let clickableCard = SettingsCard(
            headerIconGlyph: "\u{E710}",
            header: tr("Clickable SettingsCard"),
            description: tr(
                "Set isClickEnabled = true to turn the whole row into a button. Logs on click.")
        )
        clickableCard.isClickEnabled = true
        clickableCard.click.addHandler { _, _ in
            log.info("Clickable settings card tapped")
        }

        let childA = SettingsCard(
            headerIconGlyph: "\u{E712}",
            header: tr("Nested item A"),
            description: tr("Child rows live inside the expander's animated panel.")
        )
        let childB = SettingsCard(
            headerIconGlyph: "\u{E712}",
            header: tr("Nested item B"),
            description: tr("Use itemsHeader / itemsFooter for static content around the list.")
        )
        let expander = SettingsExpander(
            headerIconGlyph: "\u{E7C3}",
            header: tr("SettingsExpander"),
            description: tr("Click to reveal child SettingsCard items with the WCTK animation.")
        )
        expander.itemsSource = [childA, childB]

        return SettingsGroup(title: tr("Settings Controls Demo"), cards: [basicCard, clickableCard, expander])
    }

    /// About 卡的展开区完全由模块提供；这里演示两种条目：可点击跳转的行，和带链接的说明行。
    func aboutItems(in context: WindowContext) -> [SettingsCard] {
        let openPageCard = SettingsCard(
            headerIconGlyph: "\u{E71B}",
            header: tr("Open a page from About"),
            description: tr("Settings cards can navigate: this one opens the Appearance page in this window.")
        )
        openPageCard.isClickEnabled = true
        openPageCard.click.addHandler { _, _ in
            context.open(URL(string: "rs://\(sampleModuleID)/appearance")!)
        }

        let links = [
            ("Windows App SDK \(RuntimeInfo.sdkVersion)", "https://aka.ms/windowsappsdk"),
            ("WinUI 3", "https://aka.ms/winui"),
            ("Swift/WinRT", "https://github.com/thebrowsercompany/swift-winrt"),
            ("Swift \(swiftToolchainVersion)", "https://www.swift.org"),
        ]
        let depends = StackPanel()
        for (text, link) in links {
            let button = HyperlinkButton()
            button.content = text
            button.navigateUri = Uri(link)
            button.padding = Thickness(left: 0, top: 4, right: 0, bottom: 4)
            depends.children.append(button)
        }
        let dependenciesCard = SettingsCard(header: tr("Dependencies & references"), description: depends)

        return [openPageCard, dependenciesCard]
    }

    // MARK: - 搜索

    // MARK: - 搜索

    /// 搜索演示的索引：导航里各页面的标题（字符串表的 key）与路径。
    private static let searchablePages: [(title: String, path: String)] = [
        ("Overview", ""), ("Fullscreen", "/fullscreen"), ("Navigation Modes", "/navigation"),
        ("Navigation Style", "/navigation-style"), ("Open or Focus", "/openorfocus"),
        ("Appearance", "/appearance"), ("Picker", "/picker"), ("Viewer", "/viewer"),
        ("Range Slider", "/range-slider"), ("Histogram", "/histogram"), ("Spin Box", "/spin-box"),
        ("Adaptive Button", "/adaptive-button"),
        ("Cascade Date Picker", "/cascade-date-picker"),
        ("Annotated ScrollBar", "/annotated-scroll-bar"), ("Toggle Buttons", "/toggle-buttons"),
        ("Image Toggle Buttons", "/image-toggle-buttons"), ("Image Carousel", "/image-carousel"),
    ]

    func searchSuggestions(for query: String, in context: WindowContext) -> [SearchResult] {
        searchSamplePages(query).map { SearchResult(title: $0.title, url: $0.url) }
    }

    /// 示例页面作为一个分组出现在框架的结果页里。先等一会儿，模拟耗时的搜索，让"正在搜索"的状态看得见。
    func searchResults(for query: String, in context: WindowContext) async -> [SearchResultGroup] {
        try? await Task.sleep(for: .milliseconds(800))
        let results = searchSamplePages(query).map { SearchResult(title: $0.title, url: $0.url) }
        return results.isEmpty ? [] : [SearchResultGroup(title: tr("Samples"), results: results)]
    }

    func searchEmptyView(for query: String, in context: WindowContext) -> SearchEmptyView? {
        SearchEmptyView(
            title: tr("Samples"),
            content: SettingsCard(headerIconGlyph: "\u{E721}", header: App.context.tr("No results found")))
    }

    /// 标题包含搜索词（不分大小写）的页面。
    private func searchSamplePages(_ query: String) -> [(title: String, url: URL)] {
        guard !query.isEmpty else { return [] }
        return Self.searchablePages
            .map { (title: tr($0.title), url: URL(string: "rs://\(id)\($0.path)")!) }
            .filter { $0.title.localizedCaseInsensitiveContains(query) }
    }

    /// 页面经 `Page.windowContextDidChange` 获得 window context，不从工厂参数注入。
    func navigationDidRequest(for url: URL, in context: WindowContext) -> RsUI.Page? {
        guard url.host == self.id else { return nil }
        switch url.path {
        case "", "/":
            return OverviewPage()
        case "/fullscreen":
            return FullscreenPage()
        case "/navigation":
            return NavigationModesPage()
        case "/navigation-style":
            return NavigationStylePage()
        case "/openorfocus":
            return OpenOrFocusPage()
        case "/batch-open":
            return BatchOpenPage()
        case "/new-window":
            return NewWindowPage()
        case "/appearance":
            return AppearancePage()
        case "/picker":
            return PickerPage()
        case "/reveal":
            return RevealPage()
        case "/viewer":
            return ViewerPage()
        case "/range-slider":
            return RangeSliderPage()
        case "/histogram":
            return HistogramPage()
        case "/spin-box":
            return SpinBoxPage()
        case "/adaptive-button":
            return AdaptiveButtonPage()
        case "/cascade-date-picker":
            return CascadeDatePickerPage()
        case "/annotated-scroll-bar":
            return AnnotatedScrollBarPage()
        case "/items-view":
            return ItemsViewPage()
        case "/items-view-doc":
            return ItemsViewDocumentationPage()
        case "/toggle-buttons":
            return ToggleButtonsPage()
        case "/image-toggle-buttons":
            return ImageToggleButtonsPage()
        case "/image-carousel":
            return ImageCarouselPage()
        case "/footer-picker":
            return PickerPage(path: url.path)
        default:
            return nil
        }
    }
}
