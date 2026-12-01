import Foundation
import Observation
import RsFoundation
import WinUI
import WindowsFoundation

private func tr(_ key: String) -> String {
    App.context.tr(key)
}

/// 标题栏搜索框回车后打开的结果页（rs://ui/search?q=…）。骨架同 WinUI Gallery 的结果页：顶栏模式的
/// NavigationView 做筛选，内容是一个 GridView。上游是同步的单模块，这里各模块并发搜索、谁先返回谁先显示，
/// 所以多了等待视图和进行中的进度条；全部返回且一个分组都没有时，改为各模块的 empty 说明——
/// 多个模块都给了就同样用筛选栏切换，只有一个就直接显示它。
class SearchResultsPage: Page {
    var view: WinUI.UIElement?

    private let query: String
    private let model = SearchResultsModel()
    /// 经 windowContextDidChange 投递；框架保证首次渲染前投递过，初值是无宿主的退化实例。
    private var context = WindowContext()
    /// 当前这一轮搜索；重新搜和页面销毁时取消。
    private var searchTask: Task<Void, Never>?

    /// 当前视图里的命名元素，按名字从 view 根上现取，不另存一份：框架清了视图缓存（外观变化）它就是 nil，
    /// render 什么都不做，旧视图也不会被拖着不释放。
    private var views: Views? {
        (view as? Grid).map(Views.init)
    }
    /// 筛选栏当前各项，按标题索引；选中项要经 NavigationViewItem 对象设置。
    private var tabItems: [String: NavigationViewItem] = [:]
    /// 筛选栏此刻摆着什么：有分组时是"All"加各模块的分组，全空时是各模块的 empty 说明。
    private var filters: [SearchResultGroup] = []
    private var empties: [SearchEmptyView] = []
    /// 选中的那一格的标题，同上游记住 Filter.Name：模块陆续返回时"All (n)"的数字会变、分组也会增多，
    /// 按标题而不是显示文字或下标找回，才停得住。
    private var selectedTitle: String?
    private var restoringSelection = false

    init(url: URL) {
        query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "q" }?.value ?? ""

        // 观察的是 model，不是视图，init 里起一次就够。页面销毁时 model 跟着释放，Observations 会再发一次
        // 通知，回调里 self 已没了、返回 false，任务就地结束，所以不用留着 Task 去 cancel。
        startObserving { [weak self] in
            self?.model.version
        } onChanged: { [weak self] _ in
            guard let self else { return false }
            // 视图缓存被清、还没重建时没有可渲染的对象，跳过但继续观察。
            if let views = self.views {
                self.render(views)
            }
            return true
        }
    }

    static func url(for query: String) -> URL {
        var components = URLComponents()
        components.scheme = "rs"
        components.host = "ui"
        components.path = "/search"
        components.queryItems = [URLQueryItem(name: "q", value: query)]
        return components.url!
    }

    static func matches(_ url: URL) -> Bool {
        url.scheme == "rs" && url.host == "ui" && url.path == "/search"
    }

    deinit {
        searchTask?.cancel()
    }

    var url: URL {
        SearchResultsPage.url(for: query)
    }

    var title: String { tr("Search Results") }

    /// 同 WinUI Gallery：这一页没有页头，筛选标签直接顶在内容区最上面。
    var header: Any? { nil }

    var content: UIElement? {
        let root: Grid = App.context.requireXamlView(withString: pageXAML)
        let views = Views(root)
        let searchingText: TextBlock = root.requireElement("searchingText")
        searchingText.text = tr("Searching…")
        bind(views)
        restartSearch()
        // view 槽位要等 content 返回后框架才回填，这第一次渲染得用局部变量。
        render(views)
        return root
    }

    func windowContextDidChange(to context: WindowContext) {
        self.context = context
    }

    /// 结果的标题、分组名都随语言变，所以每次重建视图都重新搜，不用上一轮留下的数据。
    /// 一轮搜索是一个任务带一组子任务（每个模块一个），取消外层子任务一并取消。
    private func restartSearch() {
        searchTask?.cancel()
        model.begin(moduleCount: App.context.modules.count)

        let query = query
        searchTask = Task { [weak self] in
            await withTaskGroup(of: (Int, [SearchResultGroup]).self) { group in
                // 子任务的闭包是 sending 的，只带得走 Sendable 的东西（下标、查询词、弱引用的 self）；
                // 模块和 WindowContext 在 searchModule 里到了主线程再取。
                for index in App.context.modules.indices {
                    group.addTask { [weak self] in
                        let groups = await self?.searchModule(at: index, query: query) ?? []
                        return (index, groups)
                    }
                }
                for await (index, groups) in group {
                    // 取消只是标记：已经跑起来的模块调用照样返回，结果不能混进新一轮。
                    guard !Task.isCancelled, let self else { return }
                    self.model.receive(index: index, groups: groups)
                }
            }
        }
    }

    private func searchModule(at index: Int, query: String) async -> [SearchResultGroup] {
        await App.context.modules[index].searchResults(for: query, in: context)
    }

    private func bind(_ views: Views) {
        views.nav.selectionChanged.addHandler { [weak self] _, args in
            guard let self, !self.restoringSelection, let views = self.views,
                let item = args?.selectedItem as? NavigationViewItem,
                let tag = item.tag as? HString
            else { return }
            self.selectedTitle = String(hString: tag)
            self.refreshSelection(views)
        }
        views.grid.itemClick.addHandler { [weak self] _, args in
            guard let self, let tag = (args?.clickedItem as? FrameworkElement)?.tag as? HString,
                let url = URL(string: String(hString: tag))
            else { return }
            self.context.open(url)
        }
        // 同上游：视图加载后把焦点交给筛选栏；它是收起的时候 focus 不起作用，不会抢走搜索框的焦点。
        let nav = views.nav
        nav.loaded.addHandler { [weak nav] _, _ in
            _ = try? nav?.focus(FocusState.programmatic)
        }
    }

    /// 按状态摆布骨架：有分组 → 筛选栏 + 磁贴，还有模块没返回时顶上一条进度条；都在等 → 等待视图；
    /// 全空 → 各模块的 empty 说明。
    private func render(_ views: Views) {
        views.pendingBar.visibility = .collapsed
        views.searchingPanel.visibility = .collapsed
        views.singleHost.visibility = .collapsed
        let groups = model.groups
        if groups.isEmpty {
            if !model.pending.isEmpty {
                views.nav.visibility = .collapsed
                views.searchingPanel.visibility = .visible
                return
            }
            filters = []
            empties = App.context.modules.compactMap { $0.searchEmptyView(for: query, in: context) }
            views.grid.visibility = .collapsed
            if empties.count > 1 {
                views.nav.visibility = .visible
                views.emptyHost.visibility = .visible
                rebuildTabs(in: views)
            } else {
                views.nav.visibility = .collapsed
                views.emptyHost.visibility = .collapsed
                views.singleHost.content = empties.first?.content ?? noResultsText
                views.singleHost.visibility = .visible
            }
            return
        }
        filters = [SearchResultGroup(title: tr("All"), results: groups.flatMap(\.results))] + groups
        empties = []
        views.grid.visibility = .visible
        views.emptyHost.visibility = .collapsed
        views.nav.visibility = .visible
        rebuildTabs(in: views)
        views.pendingBar.visibility = model.pending.isEmpty ? .collapsed : .visible
    }

    /// 筛选栏的项整体重建（"All (n)" 的数字随结果变），再按记住的标题选回去。
    private func rebuildTabs(in views: Views) {
        views.nav.menuItems.clear()
        tabItems = [:]
        let tabs =
            filters.map { FilterTab(title: $0.title, label: "\($0.title) (\($0.results.count))") }
            + empties.map { FilterTab(title: $0.title, label: $0.title) }
        for tab in tabs {
            let item = NavigationViewItem()
            item.content = tab.label
            // 投影包装没有身份可比，选中的项靠 tag 里的标题对回分组。
            item.tag = try? HString(tab.title)
            tabItems[tab.title] = item
            views.nav.menuItems.append(item)
        }
        if !tabs.contains(where: { $0.title == selectedTitle }) {
            selectedTitle = tabs.first?.title
        }
        // 设 selectedItem 会同步触发 selectionChanged，那一次的刷新由这里代替。
        restoringSelection = true
        views.nav.selectedItem = tabItems[selectedTitle ?? ""]
        restoringSelection = false
        refreshSelection(views)
    }

    /// 筛选栏选中项对应的内容：分组 → 磁贴；empty → 模块给的说明。
    private func refreshSelection(_ views: Views) {
        if let filter = filters.first(where: { $0.title == selectedTitle }) {
            views.grid.items.clear()
            for result in filter.results {
                views.grid.items.append(makeTile(result))
            }
        } else if let empty = empties.first(where: { $0.title == selectedTitle }) {
            views.emptyHost.content = empty.content
        }
    }

    private var noResultsText: UIElement {
        let text = TextBlock()
        text.text = String(format: tr("No results found for “%@”"), query)
        text.margin = WinUI.Thickness(left: 36, top: 24, right: 36, bottom: 0)
        return text
    }

    /// 磁贴的 tag 放条目的地址，点击时直接取。用 HString 而不是装箱的字符串：后者经投影取不回来。
    private func makeTile(_ result: SearchResult) -> Grid {
        let tile: Grid = App.context.requireXamlView(withString: tileXAML)
        tile.tag = try? HString(result.url.absoluteString)
        let title: TextBlock = tile.requireElement("Title")
        title.text = result.title
        let subtitle: TextBlock = tile.requireElement("Subtitle")
        subtitle.text = result.subtitle ?? ""
        let icon: Image = tile.requireElement("Icon")
        if let imageURL = result.imageURL {
            let bitmap = BitmapImage()
            bitmap.uriSource = Uri(imageURL.absoluteString)
            icon.source = bitmap
        } else {
            icon.visibility = .collapsed
        }
        return tile
    }
}

/// 结果页的状态：谁先返回谁先显示；收到的分组按模块下标存放，所以顺序始终是模块顺序。
/// 每次变化 version 加一，页面观察它来重新渲染。
@MainActor @Observable
private final class SearchResultsModel {
    private(set) var responses: [Int: [SearchResultGroup]] = [:]
    private(set) var pending: Set<Int> = []
    private(set) var version = 0

    var groups: [SearchResultGroup] {
        responses.keys.sorted().flatMap { responses[$0] ?? [] }
    }

    func begin(moduleCount: Int) {
        responses = [:]
        pending = Set(0..<moduleCount)
    }

    func receive(index: Int, groups: [SearchResultGroup]) {
        responses[index] = groups
        pending.remove(index)
        version += 1
    }
}

/// 页面骨架里的命名元素。
@MainActor
private struct Views {
    let nav: NavigationView
    let grid: GridView
    let pendingBar: ProgressBar
    let searchingPanel: StackPanel
    let emptyHost: ContentPresenter
    let singleHost: ContentPresenter

    init(_ root: Grid) {
        nav = root.requireElement("resultsNavView")
        grid = root.requireElement("resultsGridView")
        pendingBar = root.requireElement("pendingBar")
        searchingPanel = root.requireElement("searchingPanel")
        emptyHost = root.requireElement("emptyHost")
        singleHost = root.requireElement("singleHost")
    }
}

/// 筛选栏的一项：title 是找回选中项用的标题，label 是显示的文字（带个数）。
private struct FilterTab {
    let title: String
    let label: String
}

/// 骨架同 WinUI Gallery 的 SearchResultsPage：NavigationView 顶栏做筛选，它的内容区里并排放着 GridView（边距
/// 36,24,36,36，磁贴间距沿用条目网格的 12）和多模块 empty 说明的宿主，二者按显隐切换——不换 NavigationView.Content，
/// 元素离开视觉树后按名字就找不到了。单个 empty 时 nav 整个收起，说明放在根上的 singleHost。等待视图和进度条
/// 是上游没有的，叠在同一个根上，按状态显隐。
private let pageXAML = """
    <Grid xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
          xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml/presentation">
        <NavigationView x:Name="resultsNavView" IsBackButtonVisible="Collapsed" IsSettingsVisible="False"
                        IsPaneToggleButtonVisible="False" PaneDisplayMode="Top">
            <Grid>
                <GridView x:Name="resultsGridView" Padding="36,24,36,36" TabIndex="1"
                          IsItemClickEnabled="True" IsSwipeEnabled="False" SelectionMode="None">
                    <GridView.Resources>
                        <CornerRadius x:Key="GridViewItemCornerRadius">8</CornerRadius>
                    </GridView.Resources>
                    <GridView.ItemContainerStyle>
                        <Style TargetType="GridViewItem" BasedOn="{StaticResource DefaultGridViewItemStyle}">
                            <Setter Property="Margin" Value="12,0,0,12"/>
                        </Style>
                    </GridView.ItemContainerStyle>
                </GridView>
                <ContentPresenter x:Name="emptyHost" Visibility="Collapsed"/>
            </Grid>
        </NavigationView>
        <ProgressBar x:Name="pendingBar" IsIndeterminate="True" VerticalAlignment="Top" Visibility="Collapsed"/>
        <StackPanel x:Name="searchingPanel" HorizontalAlignment="Center" VerticalAlignment="Center"
                    Orientation="Horizontal" Spacing="12" Visibility="Collapsed">
            <ProgressRing IsActive="True" Width="24" Height="24"/>
            <TextBlock x:Name="searchingText" VerticalAlignment="Center" Style="{StaticResource BodyTextBlockStyle}"/>
        </StackPanel>
        <ContentPresenter x:Name="singleHost" Visibility="Collapsed"/>
    </Grid>
    """

/// 磁贴同 WinUI Gallery 的 ControlItemTemplate（宽布局）：左边图片，右边标题在上、副标题在下。
private let tileXAML = """
    <Grid xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
          Width="300" Height="96" Padding="8" ColumnSpacing="16"
          Background="{ThemeResource ControlFillColorDefaultBrush}"
          BorderBrush="{ThemeResource CardStrokeColorDefaultBrush}" BorderThickness="1" CornerRadius="8">
        <Grid ColumnDefinitions="Auto,*" RowDefinitions="Auto,*">
            <Image Name="Icon" Grid.RowSpan="2" Width="32" Margin="8,12,16,0"
                   VerticalAlignment="Top" Stretch="Uniform"/>
            <TextBlock Name="Title" Grid.Column="1" Margin="0,12,0,0" VerticalAlignment="Bottom"
                       TextLineBounds="TrimToCapHeight" Style="{StaticResource BodyStrongTextBlockStyle}"
                       TextWrapping="NoWrap" TextTrimming="CharacterEllipsis"/>
            <TextBlock Name="Subtitle" Grid.Row="1" Grid.Column="1" Style="{StaticResource CaptionTextBlockStyle}"
                       Foreground="{ThemeResource TextFillColorSecondaryBrush}" TextTrimming="WordEllipsis"/>
        </Grid>
    </Grid>
    """
