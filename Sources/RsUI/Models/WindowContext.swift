import Foundation
import WinAppSDK
import WinUI

/// Destination when opening a URL or Page.
///
/// - inplace: Open in the current page control.
/// - newTab: Open in a new tab and switch to it.
/// - newTabNoFocus: Open in a new tab without switching to it.
public enum NavigationOpenMode: Sendable {
    case inplace
    case newTab
    case newTabNoFocus
}

/// Window-scoped services exposed to RsUI modules and pages.
///
/// A `WindowContext` lets module works with main windows without knowing `MainWindow` specific type.
@MainActor public struct WindowContext {
    // Modules may keep this context from a Page, so the underlying window owner is weak.
    private weak var host: WindowContextHost?

    init(host: WindowContextHost) {
        self.host = host
    }

    /// 无宿主退化实例，窗口服务全部早退；仅供无窗口宿主的装配 (GUI 测试宿主)。
    init() {
        host = nil
    }

    /// The `WindowId` of the owning window — `nil` for the windowless stand-in
    /// or after the window closed. Pass to system APIs that parent UI to this
    /// window (e.g. `OAuth2Manager.requestAuthWithParamsAsync`).
    public var windowId: WindowId? { host?.hwnd }

    /// Opens the system folder picker owned by this window.
    ///
    /// Use this when module UI needs a folder path selected by the user. The picker is
    /// associated with the current `MainWindow`, so the dialog is parented to the right
    /// WinUI window.
    ///
    /// - Parameter handler: Called on the main actor with the selected folder path.
    ///
    /// Example:
    /// ```swift
    /// context.pickFolder { path in
    ///     print("Selected folder: \(path)")
    /// }
    /// ```
    public func pickFolder(_ handler: @escaping @MainActor (String?) -> Void) {
        guard let host, let hwnd = host.hwnd else { return }

        let picker = FolderPicker(hwnd)
        Task {
            let result = try? await picker.pickSingleFolderAsync().get()
            handler(result?.path)
        }
    }

    public func pickSaveFile(
        suggestedStartLocation: PickerLocationId = .documentsLibrary,
        fileTypeChoices: [String: [String]] = [:],
        suggestedFileName: String? = nil,
        defaultFileExtension: String? = nil,
        handler: @escaping @MainActor (String?) -> Void
    ) {
        guard let host, let hwnd = host.hwnd else { return }

        let picker = FileSavePicker(hwnd)
        picker.suggestedStartLocation = suggestedStartLocation
        for (fileTypeDescription, extensions) in fileTypeChoices {
            _ = picker.fileTypeChoices.insert(fileTypeDescription, extensions.toVector())
        }
        if let suggestedFileName {
            picker.suggestedFileName = suggestedFileName
        }
        if let defaultFileExtension {
            picker.defaultFileExtension = defaultFileExtension
        }

        Task {
            let result = try? await picker.pickSaveFileAsync().get()
            handler(result?.path)
        }
    }

    /// Shows a modal message dialog parented to the owning `MainWindow`.
    ///
    /// The `ContentDialog` is built here so every dialog in the app shares one
    /// style. Provide the texts of the buttons you need (`nil` hides the button);
    /// the pressed one is reported to `handler` as a `ContentDialogResult`
    /// (`.none` means dismissed). When no button text is given at all, a single
    /// localized "OK" close button is used.
    ///
    /// - Parameters:
    ///   - title: The dialog title.
    ///   - message: The dialog body text.
    ///   - primaryButtonText: Text of the primary button; `nil` hides it.
    ///   - secondaryButtonText: Text of the secondary button; `nil` hides it.
    ///   - closeButtonText: Text of the close (Esc) button; `nil` hides it.
    ///   - handler: Called on the main actor with the pressed button's result.
    ///
    /// Example:
    /// ```swift
    /// context.showDialog(
    ///     title: "Delete item",
    ///     message: "This cannot be undone.",
    ///     primaryButtonText: "Delete",
    ///     closeButtonText: "Cancel"
    /// ) { result in
    ///     if result == .primary { /* perform deletion */ }
    /// }
    /// ```
    public func showDialog(
        title: String,
        message: String,
        primaryButtonText: String? = nil,
        secondaryButtonText: String? = nil,
        closeButtonText: String? = nil,
        handler: @escaping @MainActor (ContentDialogResult) -> Void = { _ in }
    ) {
        guard let host else { return }

        let dialog = ContentDialog()
        dialog.title = title
        dialog.content = message
        if let primaryButtonText { dialog.primaryButtonText = primaryButtonText }
        if let secondaryButtonText { dialog.secondaryButtonText = secondaryButtonText }
        if let closeButtonText {
            dialog.closeButtonText = closeButtonText
        } else if primaryButtonText == nil && secondaryButtonText == nil {
            dialog.closeButtonText = App.context.tr("OK")
        }

        dialog.xamlRoot = host.xamlRoot
        // ContentDialog is hosted in the XamlRoot popup layer, which does not follow
        // theme propagation of the window content tree — after a system theme switch
        // it still resolves the stale theme. Pin the dialog to the host window's
        // current actual theme on every show.
        dialog.requestedTheme = App.context.isThemeDark ? .dark : .light

        Task {
            guard let result = try? await dialog.showAsync().get() else { return }
            handler(result)
        }
    }

    public func open(
        _ page: Page,
        mode: NavigationOpenMode = .inplace,
        transitionInfoOverride: NavigationTransitionInfo = SuppressNavigationTransitionInfo()
    ) {
        host?.open(page, mode: mode, transitionInfoOverride: transitionInfoOverride)
    }

    @discardableResult public func open(
        _ pages: [Page],
        mode: NavigationOpenMode = .newTab,
        transitionInfoOverride: NavigationTransitionInfo = SuppressNavigationTransitionInfo()
    ) -> Int {
        guard !pages.isEmpty else { return 0 }
        return host?.open(pages, mode: mode, transitionInfoOverride: transitionInfoOverride) ?? 0
    }

    @discardableResult
    public func open(
        _ url: URL,
        mode: NavigationOpenMode = .inplace,
        transitionInfoOverride: NavigationTransitionInfo = SuppressNavigationTransitionInfo()
    ) -> Bool {
        guard let page = resolvePage(from: url) else { return false }
        open(page, mode: mode, transitionInfoOverride: transitionInfoOverride)
        return true
    }

    /// 页面主动请求重读:重建该页视图,并重读 url / title(同 updateInfo(of:))。
    /// header/content 形态翻转后调用(如可选 content 的 nil 切换——getter 只在
    /// 视图构建时被读,翻转发生在其后须主动触发)。重建不便宜:只变了 url / title
    /// 用 updateInfo(of:)。按页路由:清其所属 model 缓存,该页正在展示才重挂,
    /// 非当前页无视觉动作
    public func update(_ page: Page) {
        host?.update(page)
    }

    /// 页的 url 或 title 变了(含异步才到的初值)时调用:框架重读——刷新所在 tab 的
    /// 标题,正在展示则同步导航选中项与 route.lastPageURL。不重建视图。尚未挂到
    /// 窗口的页不必通知:显示时框架现读
    public func updateInfo(of page: Page) {
        host?.updateInfo(of: page)
    }

    @discardableResult
    public func open(
        _ urls: [URL],
        mode: NavigationOpenMode = .newTab,
        transitionInfoOverride: NavigationTransitionInfo = SuppressNavigationTransitionInfo()
    ) -> Int {
        guard !urls.isEmpty else { return 0 }
        guard urls.count > 1 else {
            return open(urls[0], mode: mode, transitionInfoOverride: transitionInfoOverride)
                ? 1 : 0
        }
        let pages = urls.compactMap { resolvePage(from: $0) }
        return open(pages, mode: mode, transitionInfoOverride: transitionInfoOverride)
    }

    /// Opens a URL in a new tab, or focuses the existing tab if one is already
    /// displaying that URL.
    ///
    /// This is the primary "navigate-to-content" method for module code that
    /// wants deduplication: slides, documents, detail views, etc. When a tab
    /// with `url` already exists, it is selected and `true` is returned without
    /// creating a duplicate. Otherwise a new tab is opened.
    ///
    /// - Parameters:
    ///   - url: The route URL to resolve.
    /// - Returns: `true` if an existing tab was focused or a new navigation
    ///   was accepted.
    @discardableResult
    public func openOrFocus(_ url: URL) -> Bool {
        if host?.selectPage(matchingURL: url) == true {
            return true
        } else {
            return open(url, mode: .newTab)
        }
    }

    public var isInFullscreen: Bool {
        host?.isInFullscreenPage ?? false
    }

    public func enterFullscreen() {
        host?.enterFullscreenPage()
    }

    public func exitFullscreen() {
        host?.exitFullscreenPage()
    }

    /// 这个窗口的导航样式。赋值立即生效，只作用于这一个窗口；框架不持久化，
    /// 新窗口也不会继承——需要时在 `navigationViewMenuItems(in:)` 里赋一次。
    public var navigationStyle: NavigationViewStyle {
        get { host?.navigationStyle ?? NavigationViewStyle() }
        nonmutating set { host?.navigationStyle = newValue }
    }

    func resolvePage(from url: URL) -> Page? {
        if url == SettingsPage.url {
            return SettingsPage()
        }
        if SearchResultsPage.matches(url) {
            return SearchResultsPage(url: url)
        }

        for module in App.context.modules {
            if let page = module.navigationDidRequest(for: url, in: self) {
                return page
            }
        }

        return nil
    }
}
