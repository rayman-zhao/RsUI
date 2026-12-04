import Foundation
import WinUI

@MainActor protocol PageControl {
    var currentPage: Page? { get }
    var canGoBack: Bool { get }
    var canGoForward: Bool { get }

    var rootView: FrameworkElement { get }
    var fullscreenView: UIElement { get }

    var pageChanged: EventWithArgumentHandler<PageControl, Page?> { get }

    func goBack()
    func goForward()
    func navigate(
        to page: Page,
        mode: NavigationOpenMode,
        transitionInfoOverride: NavigationTransitionInfo
    )
    func navigate(
        to pages: [Page],
        mode: NavigationOpenMode,
        transitionInfoOverride: NavigationTransitionInfo
    ) -> Int
    func selectPage(matchingURL url: URL) -> Bool

    func updateAppearance()
    /// 重发同一 window context，供页面重查窗口维度状态 (如 isInFullscreen)。
    func updateWindowContext()
    /// 页面主动请求重读:重建视图(header/content 形态翻转)并同步 url / title;
    /// 按页路由——清其所属 model 的缓存,正在展示才重挂
    func update(_ page: Page)
    /// 页的 url / title 变了:刷新所在 tab 的标题,正在展示则重发 pageChanged
    func updateInfo(of page: Page)
}
