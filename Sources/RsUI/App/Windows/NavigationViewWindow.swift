import RsFoundation
import UWP
import WinAppSDK
import WinUI
import WindowsFoundation

private func tr(_ keyAndValue: String) -> String {
    return App.context.tr(keyAndValue)
}

private struct WindowLayout: PreferenceValue {
    var navigationViewMinPaneLength: Double = 100
    var navigationViewMaxPaneLength: Double = 400
    var navigationViewExpandedModeThresholdContentWidth: Double = 688  // MARK: 688 is from default size 1008 - 320

    var navigationViewPaneOpen: Bool = true
    var navigationViewOpenPaneLength: Double = 320
}

class NavigationViewWindow: AppearanceWindow, @unchecked Sendable {
    private(set) var ui:
        (
            root: Grid,
            titleBar: TitleBar,
            backButton: Button,
            forwardButton: Button,
            searchBox: AutoSuggestBox,
            titleBarRightHeader: StackPanel,
            navWrapper: Grid,
            navigationView: NavigationView,
            splitterBorder: Border,
            fullscreenOverlay: Border,
        )! = nil
    private var splitterState = (
        isDraggingSplitter: false,
        dragStartX: Double(0),
        dragStartPaneLength: Double(0),
        splitterWidth: Double(6),
    )

    let fullscreenChanged = EventWithArgumentHandler<NavigationViewWindow, Bool>()
    private(set) var isInFullscreen = false
    private var fullscreen = (
        preParent: UIElement?(nil),
        preIndex: UInt32?(nil),
        preWindowMaximized: false,
        preExtendsContentIntoTitleBar: true,
        installedEscapeAccelerator: false,
    )

    private var windowLayout = App.context.preferences.load(for: WindowLayout.self)
    private var saveWindowLayoutPreferences: Bool = true  // false → 关窗时不把本窗口的 NavPane 状态写回全局 windowLayout，避免一次性 viewer 窗口污染主窗口的下次启动状态

    init(forceMinimalMode: Bool = false) {
        super.init()

        setupUI()
        if forceMinimalMode {
            ui.navigationView.paneDisplayMode = .leftMinimal
            saveWindowLayoutPreferences = false
        }

        bindEvents()
    }

    func updateNavigationOrientation(with orientation: NavigationViewStyle.Orientation) {
        switch orientation {
        case .top:
            ui.navigationView.paneDisplayMode = .top
        case .left:
            // 已是左侧就不动：查看器窗口的 leftMinimal 也是左侧，不能被拉回自动模式。
            if ui.navigationView.paneDisplayMode == .top {
                ui.navigationView.paneDisplayMode = .auto
            }
        }
        // 同上游：顶部窗格时标题栏不再放窗格开关。
        ui.titleBar.isPaneToggleButtonVisible = orientation == .left
        updateSplitterVisibility()
    }

    private func setupUI() {
        let loaded: Grid = App.context.requireXaml(withString: xamlUI)

        self.ui = (
            root: loaded,
            titleBar: loaded.requireElement("TitleBar"),
            backButton: loaded.requireElement("BackButton"),
            forwardButton: loaded.requireElement("ForwardButton"),
            searchBox: loaded.requireElement("SearchBox"),
            titleBarRightHeader: loaded.requireElement("RightHeader"),
            navWrapper: loaded.requireElement("NavWrapper"),
            navigationView: loaded.requireElement("NavigationView"),
            splitterBorder: loaded.requireElement("SplitterBorder"),
            fullscreenOverlay: loaded.requireElement("FullscreenOverlay"),
        )

        let paneOpen = windowLayout.navigationViewPaneOpen
        ui.navigationView.isPaneOpen = paneOpen
        // Splitter 宽度唯一来源是 splitterState.splitterWidth（applyPaneLength 按
        // 它计算 margin），XAML 不再重复声明，避免双源漂移。
        ui.splitterBorder.width = splitterState.splitterWidth
        ui.splitterBorder.protectedCursor = try? InputSystemCursor.create(.sizeWestEast)
        updateSplitterVisibility()
        applyPaneLength(windowLayout.navigationViewOpenPaneLength)

        self.content = ui.root
        try? setTitleBar(ui.titleBar)
    }

    private func bindEvents() {
        ui.titleBar.paneToggleRequested.addHandler { [weak self] _, _ in
            guard let self else { return }

            // 强制最小化导航栏启动后，如果用户手工展开，即认为希望保存窗口布局。
            if self.ui.navigationView.paneDisplayMode != .auto {
                self.ui.navigationView.paneDisplayMode = .auto
                self.ui.navigationView.isPaneOpen = true
                self.saveWindowLayoutPreferences = true
            } else {
                self.ui.navigationView.isPaneOpen.toggle()
            }
        }
        ui.navigationView.paneClosed.addHandler { [weak self] _, _ in
            self?.updateSplitterVisibility()
        }
        ui.navigationView.paneOpened.addHandler { [weak self] _, _ in
            self?.updateSplitterVisibility()
        }

        bindSplitterEvents()
        bindWindowEvents()

        // 同 WinUI Gallery：Ctrl+F 聚焦搜索框。
        let ctrlF = KeyboardAccelerator()
        ctrlF.key = .f
        ctrlF.modifiers = .control
        ctrlF.invoked.addHandler { [weak self] _, args in
            _ = try? self?.ui.searchBox.focus(FocusState.programmatic)
            args?.handled = true
        }
        ui.searchBox.keyboardAccelerators.append(ctrlF)
        ui.searchBox.keyboardAcceleratorPlacementMode = .hidden
    }

    private func bindSplitterEvents() {
        ui.splitterBorder.pointerPressed.addHandler { [weak self] _, args in
            guard let self, let args else { return }
            // getCurrentPoint 失败时放弃本次拖拽起点，避免基线退化为 0 导致 pane 跳到最小宽度。
            guard let point = try? args.getCurrentPoint(nil) else { return }  // window-relative

            self.splitterState.isDraggingSplitter = true
            self.splitterState.dragStartX = Double(point.position.x)
            self.splitterState.dragStartPaneLength = self.ui.navigationView.openPaneLength
            _ = try? self.ui.splitterBorder.capturePointer(args.pointer)

            args.handled = true
        }
        ui.splitterBorder.pointerMoved.addHandler { [weak self] _, args in
            guard let self, let args else { return }
            guard self.splitterState.isDraggingSplitter else { return }
            guard let point = try? args.getCurrentPoint(nil) else { return }  // window-relative

            let currentX = Double(point.position.x)
            let delta = currentX - self.splitterState.dragStartX
            let newLength = min(
                self.windowLayout.navigationViewMaxPaneLength,
                max(
                    self.windowLayout.navigationViewMinPaneLength,
                    self.splitterState.dragStartPaneLength + delta)
            )
            self.applyPaneLength(newLength)

            args.handled = true
        }
        ui.splitterBorder.pointerReleased.addHandler { [weak self] _, args in
            guard let self, let args else { return }

            self.splitterState.isDraggingSplitter = false
            try? self.ui.splitterBorder.releasePointerCapture(args.pointer)

            args.handled = true
        }
        ui.splitterBorder.pointerCaptureLost.addHandler { [weak self] _, _ in
            self?.splitterState.isDraggingSplitter = false
        }
    }

    private func applyPaneLength(_ length: Double) {
        ui.navigationView.openPaneLength = length
        ui.navigationView.expandedModeThresholdWidth =
            length + windowLayout.navigationViewExpandedModeThresholdContentWidth
        ui.splitterBorder.margin = Thickness(
            left: length - splitterState.splitterWidth / 2,
            top: 0, right: 0, bottom: 0
        )
    }

    /// 顶部窗格没有可拖的窗格边栏。
    private func updateSplitterVisibility() {
        let shown = ui.navigationView.paneDisplayMode != .top && ui.navigationView.isPaneOpen
        ui.splitterBorder.visibility = shown ? .visible : .collapsed
    }

    private func bindWindowEvents() {
        self.appearanceChanged.addHandler { [weak self] _ in
            guard let self else { return }
            // 死窗口防御：closed handler 把 viewModel 置为 nil，此时 appWindow 也已失效（IUO → nil）
            guard let hwnd = self.appWindow else { return }

            // For min/max/close buttons. 目前不支持材质效果，但比逐个设置按钮颜色简单，并且容易由框架修正。
            hwnd.titleBar.preferredTheme = App.context.isThemeDark ? .dark : .light

            // 应用名走宿主 app 自备的 "App" 表（<productName> 键），Localizable/SettingsPage 因此可被下游整体复用。
            let str = App.context.tr(App.context.productName, table: "App")
            self.title = str
            self.ui.titleBar.title = str
            try? ToolTipService.setToolTip(self.ui.backButton, tr("Back"))
            try? ToolTipService.setToolTip(self.ui.forwardButton, tr("Forward"))
            // 图标按钮无可见文字，Tooltip 不等于 UIA 名称，需单独提供自动化名称。
            try? AutomationProperties.setName(self.ui.backButton, tr("Back"))
            try? AutomationProperties.setName(self.ui.forwardButton, tr("Forward"))
            self.ui.searchBox.placeholderText = tr("Search ...")
        }

        self.closed.addHandler { [weak self] _, _ in
            guard let self else { return }

            // 关窗时若是全屏，先退出，避免把窗口留在 .fullScreen presenter 上
            if self.isInFullscreen {
                self.exitFullscreen()
            }

            guard self.saveWindowLayoutPreferences else { return }
            // 顶部窗格时读到的窗格状态没有意义，留着原来的左侧布局下次用。
            if self.ui.navigationView.paneDisplayMode != .top {
                self.windowLayout.navigationViewPaneOpen = self.ui.navigationView.isPaneOpen
                self.windowLayout.navigationViewOpenPaneLength = self.ui.navigationView.openPaneLength
            }
            App.context.preferences.save(windowLayout)
        }
    }

    // MARK: - Generic fullscreen (any UIElement)

    /// 把任意 UIElement 临时设为窗口全屏内容。
    ///
    /// 实现方法：
    ///     OS 级: `appWindow.setPresenter(.fullScreen)`（隐藏 Windows TaskBar）。
    ///     应用级: 从该 element 的当前 visual parent 上 detach（同时记录 parent + index），
    ///     reparent 到窗口壳 XAML 中预声明的 `FullscreenOverlay`（跨行、ZIndex 100 的
    ///     Border）并把 overlay 置可见；同时 collapsed 掉 titleBar 与 navWrapper，关掉
    ///     `extendsContentIntoTitleBar`。
    /// 退出：反向。Reparent 回原 parent 的原位置，overlay 收为 collapsed，还原
    ///     titleBar/navWrapper/`extendsContentIntoTitleBar`/`.overlapped`；若进入前 window
    ///     是 maximized，退出后还原 maximize 状态。
    /// Esc 退出：内置 KeyboardAccelerator，仅 `isInFullscreen` 为真时拦截 + handled。
    /// 已在全屏、或 element 已经无 parent（如已在 overlay 上），均为 no-op。
    func enterFullscreen(for element: UIElement) {
        guard !isInFullscreen else { return }
        guard let hwnd = self.appWindow else { return }
        guard let pre = element.detachFromVisualParent() else { return }

        isInFullscreen = true
        fullscreen.preParent = pre.parent
        fullscreen.preIndex = pre.index
        // setPresenter(.overlapped) 退出时不还原 maximize 状态，需要提前记录。
        if let presenter = hwnd.presenter as? OverlappedPresenter {
            fullscreen.preWindowMaximized = (presenter.state == .maximized)
        } else {
            fullscreen.preWindowMaximized = false
        }
        installEscapeAcceleratorIfNeeded()

        ui.fullscreenOverlay.child = element
        ui.fullscreenOverlay.visibility = .visible
        ui.titleBar.visibility = .collapsed
        ui.navWrapper.visibility = .collapsed
        // setPresenter(.fullScreen) 不清除 caption 配置，顶部仍可拖动窗口，
        // 临时关掉 extendsContentIntoTitleBar，退出时恢复进入前的原值。
        fullscreen.preExtendsContentIntoTitleBar = self.extendsContentIntoTitleBar
        self.extendsContentIntoTitleBar = false

        try? hwnd.setPresenter(.fullScreen)
        fullscreenChanged.invoke(self, true)
    }

    /// 退出 element 全屏，把 element reparent 回退出前的原 parent 原位置。
    /// 未在全屏时为 no-op。
    func exitFullscreen() {
        guard isInFullscreen else { return }
        // 状态分叉兜底（overlay 已空 / preParent 丢失但 isInFullscreen 仍为 true）：
        // 强制复位本地状态，避免标题栏/导航被永久标记为全屏、Esc accelerator 悬挂。
        guard let element = ui.fullscreenOverlay.child, let parent = fullscreen.preParent else {
            log.warning("NavigationViewWindow.exitFullscreen: inconsistent fullscreen state, resetting")
            isInFullscreen = false
            fullscreen.preParent = nil
            fullscreen.preIndex = nil
            fullscreen.preWindowMaximized = false
            fullscreen.preExtendsContentIntoTitleBar = true
            fullscreenChanged.invoke(self, false)
            return
        }

        ui.fullscreenOverlay.child = nil
        element.attachToParent(parent, index: fullscreen.preIndex)
        ui.fullscreenOverlay.visibility = .collapsed
        ui.titleBar.visibility = .visible
        ui.navWrapper.visibility = .visible
        self.extendsContentIntoTitleBar = fullscreen.preExtendsContentIntoTitleBar

        // 已关窗口时 appWindow 为 nil（IUO）—— 此时只清理本地状态，跳过 setPresenter。
        if let hwnd = self.appWindow {
            try? hwnd.setPresenter(.overlapped)
            if fullscreen.preWindowMaximized, let presenter = hwnd.presenter as? OverlappedPresenter {
                try? presenter.maximize()
            }
        }

        isInFullscreen = false
        fullscreen.preParent = nil
        fullscreen.preIndex = nil
        fullscreen.preWindowMaximized = false
        fullscreen.preExtendsContentIntoTitleBar = true
        fullscreenChanged.invoke(self, false)
    }

    /// 首次进全屏时装一个 Esc accelerator；未在全屏时透传给其他处理者。
    /// 用 `installedEscapeAccelerator` 守护，每个窗口最多装一次。
    private func installEscapeAcceleratorIfNeeded() {
        guard !fullscreen.installedEscapeAccelerator else { return }

        let esc = KeyboardAccelerator()
        esc.key = .escape
        esc.invoked.addHandler { [weak self] _, args in
            guard let self, self.isInFullscreen else { return }
            self.exitFullscreen()
            args?.handled = true
        }
        ui.root.keyboardAccelerators.append(esc)

        fullscreen.installedEscapeAccelerator = true
    }
}

/// 窗口壳静态结构。对照 WinUI Gallery "End to end TitleBar sample"：
/// `Grid(Row0=Auto TitleBar, Row1=* NavigationView)`，标题栏内容 + 右标题头 +
/// 面板开关按钮都在这里声明。Splitter 仅声明透明占位 Border，几何与事件由 Swift 回填。
private var xamlUI: String {
    """
    <Grid xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
        </Grid.RowDefinitions>

        <!-- Row 0: custom TitleBar (registered as window drag region).
             自带的后退按钮只在单后退样式下由 MainWindow 打开；默认用 Content 里自定义的两个 -->
        <TitleBar Name="TitleBar" Grid.Row="0"
                  IsBackButtonVisible="False"
                  IsPaneToggleButtonVisible="True">
            <TitleBar.IconSource>
                <ImageIconSource ImageSource="{x:AppIconPath}" />
            </TitleBar.IconSource>
            <TitleBar.Content>
                <StackPanel Orientation="Horizontal" Spacing="20">
                    <StackPanel Orientation="Horizontal" Spacing="0">
                        <AppBarButton Name="BackButton" Icon="Back" Width="44" />
                        <AppBarButton Name="ForwardButton" Icon="Forward" Width="44" />
                    </StackPanel>
                    <AutoSuggestBox Name="SearchBox"
                                    Width="360"
                                    VerticalAlignment="Center"
                                    Visibility="Visible"
                                    QueryIcon="Find"/>
                </StackPanel>
            </TitleBar.Content>
            <TitleBar.RightHeader>
                <StackPanel Name="RightHeader" Orientation="Horizontal"/>
            </TitleBar.RightHeader>
        </TitleBar>

        <!-- Row 1: nav pane + splitter overlay in the same Grid cell -->
        <Grid Name="NavWrapper" Grid.Row="1">
            <NavigationView Name="NavigationView"
                            PaneDisplayMode="Auto"
                            IsSettingsVisible="True"
                            IsBackButtonVisible="Collapsed"
                            IsPaneToggleButtonVisible="False"
                            IsTitleBarAutoPaddingEnabled="False"
                            CompactModeThresholdWidth="0"/>
            <Border Name="SplitterBorder"
                    HorizontalAlignment="Left"
                    VerticalAlignment="Stretch"
                    Background="Transparent"/>
        </Grid>

        <!-- Fullscreen overlay: spans the whole window above TitleBar +
             NavWrapper. Declared collapsed; fullscreen reparents a UIElement
             into it and flips this to Visible, exit does the reverse. -->
        <Border Name="FullscreenOverlay" Grid.Row="0" Grid.RowSpan="2"
                Visibility="Collapsed"/>
    </Grid>
    """
}
