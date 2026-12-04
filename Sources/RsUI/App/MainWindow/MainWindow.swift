import CppWinRT
import Foundation
import UWP
import WinAppSDK
import WinUI
import WindowsFoundation

/// 主窗口壳：`NavigationViewWindow` + 一个 `PageControl (PageTabView)` 作为内容容器。
///
/// 本类主要功能在于处理导航URL与Page对象的映射，并协调UI元素的显示。
///
/// 提供context接口用于隔离窗口具体类型。
class MainWindow: NavigationViewWindow, WindowContextHost, @unchecked Sendable {
    private lazy var context = WindowContext(host: self)
    private lazy var pageControl: PageControl = PageTabView(windowContext: context)
    /// 搜索框下拉里当前的建议，与 `searchBox.itemsSource` 的文字一一对应，选中时按文字找回地址。
    private var searchSuggestions: [SearchResult] = []

    // MARK: - Init

    init(urls: [URL] = [], forceMinimalMode: Bool = false) {
        super.init(forceMinimalMode: forceMinimalMode)
        useMicaBackdrop()
        useRestoration()

        setupUI()
        bindEvents()

        _ = self.context.open(urls)
    }

    private func setupUI() {
        ui.navigationView.header = nil
        ui.navigationView.content = pageControl.rootView
        ui.backButton.isEnabled = false
        ui.forwardButton.isEnabled = false
    }

    private func bindEvents() {
        self.appearanceChanged.addHandler { [weak self] _ in
            guard let self else { return }

            ui.titleBarRightHeader.children.clear()
            ui.navigationView.menuItems.clear()
            ui.navigationView.footerMenuItems.clear()
            let context = self.context
            for module in App.context.modules {
                if let item = module.titleBarRightHeaderItem(in: context) {
                    ui.titleBarRightHeader.children.append(item)
                }
                for item in module.navigationViewMenuItems(in: context) {
                    ui.navigationView.menuItems.append(item)
                }
                for item in module.navigationViewFooterMenuItems(in: context) {
                    ui.navigationView.footerMenuItems.append(item)
                }
            }
            self.pageControl.updateAppearance()

            if let url = pageControl.currentPage?.url {
                ui.navigationView.selectItem(with: url)
            }
        }
        fullscreenChanged.addHandler { [weak self] _, _ in
            guard let self else { return }

            self.pageControl.updateWindowContext()
        }

        ui.navigationView.itemInvoked.addHandler { [weak self] _, arg in
            guard let self, let arg,
                let url = arg.isSettingsInvoked ? SettingsPage.url : arg.invokedItemContainer?.url
            else {
                return
            }

            let ctrlState =
                (try? InputKeyboardSource.getKeyStateForCurrentThread(VirtualKey.control)) ?? .none
            let ctrlDown =
                ctrlState.rawValue & CoreVirtualKeyStates.down.rawValue
                == CoreVirtualKeyStates.down.rawValue
            guard ctrlDown || url != pageControl.currentPage?.url else { return }

            Task { @MainActor [weak self] in
                self?.context.open(
                    url, mode: ctrlDown ? .newTabNoFocus : .inplace,
                    transitionInfoOverride: arg.recommendedNavigationTransitionInfo)
            }
        }
        ui.backButton.click.addHandler { [weak self] _, _ in
            self?.pageControl.goBack()
        }
        ui.forwardButton.click.addHandler { [weak self] _, _ in
            self?.pageControl.goForward()
        }
        bindSearchBox()
        ui.titleBar.backRequested.addHandler { [weak self] _, _ in
            self?.pageControl.goBack()
        }
        // TODO: 鼠标侧键后退 / 前进没做（上游在 RootGrid.PointerPressed 里处理 XButton1 / XButton2）；
        // 仅后退样式下标题栏没有前进入口。
        pageControl.pageChanged.addHandler { [weak self] _, page in
            guard let self else { return }

            self.updateNavigationButtons()

            if let page {
                self.ui.navigationView.selectItem(with: page.url)
                App.context.route.lastPageURL = page.url
            } else {
                self.context.open(self.ui.navigationView.firstItemURL)
            }
        }
    }

    /// 标题栏搜索框：每输入一次向各模块要建议；选中建议直接打开它的地址，
    /// 不选建议回车则打开框架的结果页，由它向各模块要分组。
    private func bindSearchBox() {
        ui.searchBox.textChanged.addHandler { [weak self] sender, args in
            guard let self, let sender, args?.reason == .userInput else { return }
            // 同名的建议只留靠前的一条：选中是按标题找回建议的，重名会打开错的那个。
            var seen: Set<String> = []
            self.searchSuggestions = App.context.modules.flatMap {
                $0.searchSuggestions(for: sender.text, in: self.context)
            }.filter { seen.insert($0.title).inserted }
            let titles = self.searchSuggestions.map(\.title)
            ui.searchBox.itemsSource = single_threaded_vector_inspectable(
                titles.isEmpty ? [App.context.tr("No results found")] : titles)
        }
        ui.searchBox.querySubmitted.addHandler { [weak self] _, args in
            guard let self, let args else { return }
            // 装箱的字符串投影拆不回来（裸 IInspectable），经 CppWinRT 的原生解箱取标题。
            if let chosen = args.chosenSuggestion as? WindowsFoundation.IInspectable,
                let title = chosen.boxedString,
                let suggestion = self.searchSuggestions.first(where: { $0.title == title })
            {
                self.context.open(suggestion.url)
            } else if !args.queryText.isEmpty {
                self.context.open(SearchResultsPage.url(for: args.queryText))
            }
        }
    }

    /// 导航按钮随页面栈更新：自定义的两个只改可用状态；单后退样式用 TitleBar 自带的后退按钮，
    /// 同上游，能后退才显示。
    private func updateNavigationButtons() {
        ui.backButton.isEnabled = pageControl.canGoBack
        ui.forwardButton.isEnabled = pageControl.canGoForward
        ui.titleBar.isBackButtonVisible =
            navigationStyle.buttons == .back && pageControl.canGoBack
    }

    private func applyNavigationStyle() {
        updateNavigationOrientation(with: navigationStyle.orientation)

        let customButtons = navigationStyle.buttons == .backAndForward
        ui.backButton.visibility = customButtons ? .visible : .collapsed
        ui.forwardButton.visibility = customButtons ? .visible : .collapsed

        updateNavigationButtons()
    }

    // MARK: - WindowContextHost protocol

    // appWindow 是 IUO：窗口 closed 之后为 nil，此时不再提供句柄，
    // 让 WindowContext 的 picker/dialog 路径提前返回而不是 trap。
    var hwnd: WindowId? { self.appWindow?.id }
    var xamlRoot: XamlRoot { ui.root.xamlRoot }

    var isInFullscreenPage: Bool {
        return isInFullscreen
    }
    func enterFullscreenPage() {
        enterFullscreen(for: pageControl.fullscreenView)
    }
    func exitFullscreenPage() {
        exitFullscreen()
    }

    var navigationStyle = NavigationViewStyle() {
        didSet {
            guard navigationStyle != oldValue else { return }
            applyNavigationStyle()
        }
    }

    func open(
        _ page: Page,
        mode: NavigationOpenMode = .inplace,
        transitionInfoOverride: NavigationTransitionInfo
    ) {
        pageControl.navigate(
            to: page, mode: mode, transitionInfoOverride: transitionInfoOverride)
    }

    @discardableResult
    func open(
        _ pages: [Page],
        mode: NavigationOpenMode = .newTab,
        transitionInfoOverride: NavigationTransitionInfo
    ) -> Int {
        return pageControl.navigate(
            to: pages, mode: mode, transitionInfoOverride: transitionInfoOverride)
    }

    func selectPage(matchingURL url: URL) -> Bool {
        return pageControl.selectPage(matchingURL: url)
    }

    func update(_ page: Page) {
        pageControl.update(page)
    }

    func updateInfo(of page: Page) {
        pageControl.updateInfo(of: page)
    }
}
