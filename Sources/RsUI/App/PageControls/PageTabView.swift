import Foundation
import UWP
import WinAppSDK
import WinUI
import WindowsFoundation

/// 组合 `WinUI.TabView`（仅作 tab strip）与一个共享 `PageFrame`（一个 frame，
/// 切 tab 时通过 `PageFrame.rebind(to:)` 复用）的可复用控件，等同 AGENTS.md
/// "Core UI Composition Model" §4 所述的 `RsUI.TabView`。
///
/// 与 `MainWindow` 现有 frame-per-tab 实现、以及 `TabViewPageFrameTestWindow`
/// 的 frame-into-`TabViewItem.content` 实现的两点关键差异：
///
/// 1. **单 `PageFrame`** —— 全部 tab 共享同一个 frame + 它内部的
///    `PageTransitionHost`。切 tab 时调 `PageFrame.rebind(to:)`，把 frame 的
///    model 重设到目标 tab 的 `PageModel` 并即时渲染（Suppress 转场）。每个
///    tab 的导航栈仍由各自的 `PageModel` 独立持有，只是渲染管线复用同一份。
/// 2. **TabStrip ≤1 page 自动隐藏** —— page 内容位于共享 frame（Grid 的 Row1），
///    而非 `TabViewItem.content`，故隐藏整个 `TabView` 时内容仍显示。单 tab 窗
///    口看起来就是一个普通的 `PageFrame`，没有 strip 痕迹。
///
/// 本类自身为 `Grid`（2 行：strip / 内容），可直接 `window.content = pageTabView`
/// 或塞进任意 WinUI 容器。
class PageTabView: Grid, PageControl, @unchecked Sendable {
    var tabCount: Int { return tabView.tabItems.count }

    // WinUI.TabView 自身：只作 strip（行内不可见性的隐藏区 + 各 TabViewItem）。
    private let tabView: TabView
    private let closeOthersButton: Button
    // 全部 tab 共享的单 PageFrame，strip 隐藏后内容仍由它显示。
    private let pageFrame: PageFrame

    // MARK: - Init

    init(windowContext: WindowContext) {
        tabView = App.context.requireXaml(withString: xamlUI)
        closeOthersButton = tabView.requireElement("closeOthersButton")
        pageFrame = PageFrame(windowContext: windowContext)

        super.init()
        let autoRow = RowDefinition()
        autoRow.height = GridLength(value: 0, gridUnitType: .auto)
        let starRow = RowDefinition()
        starRow.height = GridLength(value: 1, gridUnitType: .star)
        rowDefinitions.append(autoRow)
        rowDefinitions.append(starRow)

        children.append(tabView)
        try? Grid.setRow(tabView, 0)
        children.append(pageFrame)
        try? Grid.setRow(pageFrame, 1)

        bindEvents()
    }

    private func bindEvents() {
        tabView.selectionChanged.addHandler { [weak self] _, _ in
            guard let self else { return }
            guard let item = self.tabView.selectedItem as? TabViewItem else { return }
            guard let model = item.tag as? PageModel else { return }

            self.pageFrame.rebind(to: model)
        }
        tabView.tabCloseRequested.addHandler { [weak self] sender, args in
            guard let self, let sender, let args else { return }
            guard let closingTab = args.tab, let tabs = sender.tabItems else { return }

            var idx: UInt32 = 0
            if tabs.indexOf(closingTab, &idx) {
                tabs.removeAt(idx)
            }

            // 关掉当前选中 tab 且 WinUI 未自动选中邻居（典型：关最后一个 tab）时，
            // selectionChanged 不会触发 rebind —— 主动 rebind 到空 model，让共享
            // frame 清掉残留内容并触发 pageChanged(nil)（宿主可借此 fallback 重开首页）。
            if sender.selectedItem == nil {
                self.pageFrame.rebind(to: PageModel())
            }

            self.updateStripVisibility()
        }
        tabView.addTabButtonClick.addHandler { [weak self] _, _ in
            guard let self else { return }
            if let item = self.addTabItems(with: [nil]) {
                self.tabView.selectedItem = item
            }
        }
        closeOthersButton.click.addHandler { [weak self] _, _ in
            guard let self else { return }
            guard let item = self.tabView.selectedItem else { return }
            guard let index = self.tabView.tabItems.index(of: item) else { return }

            for i in stride(from: self.tabView.tabItems.count - 1, through: 0, by: -1) where i != index {
                self.tabView.tabItems.removeAt(UInt32(i))
            }
            self.updateStripVisibility()
        }
        pageFrame.pageChanged.addHandler { [weak self] _, page in
            guard let self, let item = self.tabView.selectedItem as? TabViewItem else { return }

            item.header = page?.title
        }
    }

    // MARK: - PageControl conformance

    var currentPage: Page? { pageFrame.currentPage }
    var canGoBack: Bool { pageFrame.canGoBack }
    var canGoForward: Bool { pageFrame.canGoForward }

    var rootView: FrameworkElement { self }
    var fullscreenView: UIElement { pageFrame.fullscreenView }

    var pageChanged: EventWithArgumentHandler<PageControl, Page?> { pageFrame.pageChanged }

    func goBack() { pageFrame.goBack() }
    func goForward() { pageFrame.goForward() }

    func navigate(
        to page: Page,
        mode: NavigationOpenMode = .inplace,
        transitionInfoOverride: NavigationTransitionInfo = SuppressNavigationTransitionInfo()
    ) {
        if self.tabView.tabItems.count == 0 {
            // The very first item will not fire selection changed event, have to do it manually.
            if let item = addTabItems(with: [page]), let model = item.tag as? PageModel {
                pageFrame.rebind(to: model)
            }
        } else if case .inplace = mode {
            pageFrame.navigate(to: page, mode: mode, transitionInfoOverride: transitionInfoOverride)
        } else {
            if let item = addTabItems(with: [page]), case .newTab = mode {
                tabView.selectedItem = item
            }
        }
    }

    func navigate(
        to pages: [Page],
        mode: NavigationOpenMode = .newTab,
        transitionInfoOverride: NavigationTransitionInfo = SuppressNavigationTransitionInfo()
    ) -> Int {
        // 返回「实际打开的 pages 数」，与 PageFrame.navigate(to pages:) 语义一致。
        guard !pages.isEmpty else { return 0 }
        if case .inplace = mode {
            if self.tabView.tabItems.count == 0 {
                _ = addTabItems(with: [nil])
            }
            return pageFrame.navigate(
                to: pages, mode: mode, transitionInfoOverride: transitionInfoOverride)
        } else {
            if let item = addTabItems(with: pages), case .newTab = mode {
                tabView.selectedItem = item
            }
            return pages.count
        }
    }

    func selectPage(matchingURL url: URL) -> Bool {
        for item in tabView.tabItems {
            if let tabViewItem = item as? TabViewItem, let tag = tabViewItem.tag,
                let model = tag as? PageModel, model.currentPage?.url == url
            {
                tabView.selectedItem = item
                return true
            }
        }
        return false
    }

    func updateAppearance() {
        try? ToolTipService.setToolTip(closeOthersButton, App.context.tr("CloseOthers"))
        // 图标按钮无可见文字，Tooltip 不等于 UIA 名称，需单独提供自动化名称。
        try? AutomationProperties.setName(closeOthersButton, App.context.tr("CloseOthers"))

        for item in tabView.tabItems {
            if let tabViewItem = item as? TabViewItem, let tag = tabViewItem.tag,
                let model = tag as? PageModel
            {
                if let page = model.currentPage {
                    tabViewItem.header = page.title
                }
                // 各 tab 的页视图缓存统一清空,懒重建——否则切回旧 tab
                // 会看到旧主题/旧语言的缓存视图
                model.invalidateAllViews()
            }
        }

        pageFrame.updateAppearance()
    }

    func update(_ page: Page) {
        pageFrame.update(page)
        refreshHeader(of: page)
    }

    func updateInfo(of page: Page) {
        // 后台 tab 的页不经过 pageChanged,标题只能在这里刷
        refreshHeader(of: page)
        pageFrame.updateInfo(of: page)
    }

    private func refreshHeader(of page: Page) {
        for item in tabView.tabItems {
            if let tabViewItem = item as? TabViewItem, let tag = tabViewItem.tag,
                let model = tag as? PageModel, model.currentPage === page
            {
                tabViewItem.header = page.title
            }
        }
    }

    func updateWindowContext() {
        let context = pageFrame.windowContext
        for item in tabView.tabItems {
            if let tabViewItem = item as? TabViewItem, let tag = tabViewItem.tag,
                let model = tag as? PageModel
            {
                for page in model.allPages {
                    page.windowContextDidChange(to: context)
                }
            }
        }
    }

    private func addTabItems(with pages: [Page?]) -> TabViewItem? {
        guard !pages.isEmpty else { return nil }
        for page in pages {
            let item = TabViewItem()
            item.minWidth = 120
            if let page {
                item.header = page.title
                item.tag = PageModel(page: page)
                page.windowContextDidChange(to: pageFrame.windowContext)
            } else {
                item.tag = PageModel()
            }

            tabView.tabItems.append(item)
        }

        tabView.closeButtonOverlayMode = .onPointerOver  // Have to reset the mode, otherwise item become display close button.
        updateStripVisibility()
        let lastItem = tabView.tabItems[tabView.tabItems.count - 1] as? TabViewItem
        if let lastItem, tabView.selectedItem == nil {
            tabView.selectedItem = lastItem
        }
        return lastItem
    }

    /// strip 仅在多于 1 个 tab 时可见；单一 tab 窗口看起来就是一个普通 PageFrame。
    private func updateStripVisibility() {
        tabView.visibility = tabView.tabItems.count > 1 ? .visible : .collapsed
    }
}

private var xamlUI: String {
    """
    <!-- Keep native TabView tear-out disabled for now. CanTearOutTabs currently
        has two blocking issues for this shell:
        - TabTearOutWindowRequested can make the receiver window visible briefly,
        causing flicker and taskbar animation.
        https://github.com/microsoft/microsoft-ui-xaml/issues/10155
        - With a custom title bar, switching tabs can corrupt the drag region so
        dragging the title bar tears out a tab instead of moving the window.
        https://github.com/microsoft/microsoft-ui-xaml/issues/11170
        Self-hosts the single place controlling `canTearOutTabs` of the inner strip.
        The actual cross-window tear-out handlers / pending state still live in
        `MainWindow` (`configureTabTearOutEvents`), gated on this same flag — the
        flow is inherently cross-window (creates a receiver window, moves the model
        between windows), so a windowless control can't own it yet. When the WinUI
        bugs are fixed, flip this flag in one place. -->
    <TabView
        xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:primitives="using:Microsoft.UI.Xaml.Controls.Primitives"
        Name="tabView"
        IsAddTabButtonVisible="True"
        TabWidthMode="SizeToContent"
        CloseButtonOverlayMode="OnPointerOver"
        CanDragTabs="True"
        CanReorderTabs="True"
        CanTearOutTabs="False"
        Padding="0,0,0,0" Margin="0,-1,0,0"
        Visibility="Collapsed" >
        <!-- 禁用Tab新增删除动画。TransitionCollection 空集合，禁用所有项容器动画 -->
        <TabView.Resources>
            <Style TargetType="primitives:TabViewListView">
                <Setter Property="ItemContainerTransitions">
                    <Setter.Value>
                        <TransitionCollection />
                    </Setter.Value>
                </Setter>
            </Style>
        </TabView.Resources>
        <TabView.TabStripHeader>
            <Button Name="closeOthersButton"
                CornerRadius="{StaticResource ControlCornerRadius}"
                Padding="8,4,8,4" Margin="4,0,0,0">
                <FontIcon Glyph="&#xF166;" FontSize="14" />
            </Button>
        </TabView.TabStripHeader>
    </TabView>
    """
}
