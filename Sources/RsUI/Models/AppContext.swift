import Foundation
import Observation
import RsFoundation
import UWP
import WinUI
import WindowsFoundation

// 进程级单例（App.context）：读写全部发生在主线程。@unchecked Sendable 仅为满足
// App 的 nonisolated 构造器链——App.context 是 nonisolated static let（类型须 Sendable），
// 构造只能留在 nonisolated 上下文完成；模块实例不经过 bootstrap，见 loadModules(_:)。
@Observable
public final class AppContext: @unchecked Sendable {
    @ObservationIgnored
    public private(set) var groupName: String
    @ObservationIgnored
    public private(set) var productName: String
    @ObservationIgnored
    public private(set) var resourceBundle: Bundle
    // 身份派生值：lazy 按首访时的身份永久缓存，首访必须晚于 bootstrap（真实流程
    // 首次触达在 onLaunched 的 bootstrapGUI）；bootstrap 前访问会以框架默认身份
    // 冻结并建出 stray 目录。
    @ObservationIgnored
    public private(set) lazy var supportDirectory: URL = {
        guard
            let support = URL.applicationSupportDirectory.ensuringChild(
                named: "\(groupName)/\(productName)/")
        else {
            fatalError("AppContext: failed to ensure support directory for \(groupName)/\(productName)")
        }
        return support
    }()
    @ObservationIgnored
    public private(set) lazy var preferences = JSONPreferences.makeStandard(group: groupName, product: productName)
    @ObservationIgnored
    public private(set) lazy var iconPath: String? = resourceBundle.path(forResource: productName, ofType: "ico")
    @ObservationIgnored
    public private(set) lazy var iconAppxUri: Uri? = {
        guard let path = iconPath else { return nil }
        // ms-appx:// URI 必须是包根（exe 目录）相对路径。icon 不在包根下时无法
        // 推导，返回 nil 让调用方走无 logo 回退，而不是拼出畸形 URI 静默失败。
        guard path.hasPrefix(Bundle.main.bundlePath) else {
            log.warning(
                "iconAppxUri: icon path \(path) is not under the package root \(Bundle.main.bundlePath)"
            )
            return nil
        }
        let relativePath = path.trimmingPrefix(Bundle.main.bundlePath)
        return Uri("ms-appx://\(relativePath)")
    }()

    /// 主题设置，持久化的是它：auto 跟随系统，light / dark 固定。
    /// 只给 RsUI 设置页改，也不参与观察；应用代码观察 `isThemeDark`。
    @ObservationIgnored
    var theme: AppTheme = .auto {
        didSet {
            guard oldValue != theme else { return }
            applyTheme()
            preferences.save(theme)
        }
    }
    /// 有效深浅：界面、Application.RequestedTheme 与窗口重建都看它。
    public private(set) var isThemeDark = false
    public var language: AppLanguage = .undefined {
        didSet {
            guard oldValue != language else { return }
            preferences.save(language)
        }
    }
    public var route = AppRoute()

    @ObservationIgnored
    internal private(set) lazy var systemThemeObserver = SystemThemeObserver()
    @ObservationIgnored
    internal private(set) var modules: [any Module] = []

    init() {
        groupName = "SwiftWorks"
        productName = "RsUI"
        resourceBundle = .main
    }

    func bootstrap(group: String, product: String, resourceBundle: Bundle) {
        groupName = group
        productName = product
        self.resourceBundle = resourceBundle
    }

    @MainActor func bootstrapGUI() {
        theme = preferences.load(for: AppTheme.self)
        applyTheme()
        language = preferences.load(for: AppLanguage.self)
        if case .undefined = language {
            language = (ApplicationLanguages.languages.first == "zh-Hans-CN") ? .zh_CN : .en_US
        }
        route = preferences.load(for: AppRoute.self)
        if route.maxHistoryPages < 1 { route.maxHistoryPages = 1 }

        systemThemeObserver.themeChanged.addHandler { [weak self] _ in
            guard let self else { return }
            applyTheme()
        }
    }

    /// 主题设置与系统主题任一变化都经这里；系统主题只在设置为 auto 时生效。
    /// RequestedTheme 每次都写：启动时有效深浅可能恰好等于初始值，靠值变化触发会漏掉它，
    /// 应用就停在 WinUI 默认的跟随系统。
    private func applyTheme() {
        isThemeDark = theme == .dark || (theme == .auto && systemThemeObserver.isDark)
        // mutations happen on the UI thread; the WinRT side is main-actor projected
        MainActor.assumeIsolated {
            Application.current.requestedTheme = isThemeDark ? .dark : .light
        }
    }

    /// 模块实例由 App 子类在主 actor 上构造后传入（App.modules）——模块
    /// 构造可依赖 context 就绪；@MainActor Module 实例不经 nonisolated 的
    /// bootstrap 传递。
    @MainActor func loadModules(_ modules: [any Module]) {
        self.modules = modules
    }

    @MainActor func releaseModules() {
        modules = []

        preferences.save(route)
    }

    public func tr(_ keyAndValue: String, table: String? = nil) -> String {
        return String(
            localized: keyAndValue, table: table, bundle: resourceBundle, locale: language.locale)
    }

    public func tr(xaml: String, table: String? = nil) -> String {
        let pattern = /{x:Tr ([^}]+)}/
        let matches = xaml.matches(of: pattern).map { $0.1 }

        var result = xaml
        for match in matches {
            result = result.replacingOccurrences(
                of: "{x:Tr \(match)}", with: tr(String(match), table: table).xmlEscaped())
        }

        if let iconPath {
            result = result.replacingOccurrences(of: "{x:AppIconPath}", with: iconPath.xmlEscaped())
        }

        return result
    }

    @MainActor public func requireXaml<T>(withString xaml: String, trTable: String? = nil) -> T {
        let trXaml = tr(xaml: xaml, table: trTable)
        do {
            guard let root = try XamlReader.load(trXaml) as? T else {
                fatalError("The root element of \(trXaml) is not \(T.self)")
            }
            return root
        } catch {
            fatalError("XamlReader \(trXaml) failed with error: \(error)")
        }
    }

    @MainActor public func requireXaml<T>(withResource name: String, trTable: String? = nil) -> T {
        guard let path = resourceBundle.path(forResource: name, ofType: "xaml") else {
            fatalError("Can't find \(name).xaml in bundle \(resourceBundle)")
        }

        do {
            let xaml = try String(contentsOfFile: path, encoding: .utf8)
            return requireXaml(withString: xaml, trTable: trTable)
        } catch {
            fatalError("Load \(name).xaml failed with error: \(error)")
        }
    }

    /// `requireXamlView` 的 DataTemplate 缓存。键 = 语言 + 原文/资源名；
    /// trTable 不入键——一个 XAML 的 `{x:Tr}` 键逻辑上归属单一表，不存在
    /// 同串配多表的调用方；ThemeResource 在 loadContent 实例化时按当前主题
    /// 解析，无需失效。
    @ObservationIgnored
    private var viewTemplateCache: [String: WinUI.DataTemplate] = [:]

    /// 与 `requireXaml(withString:)` 同契约，但 XAML 只解析一次（包成
    /// DataTemplate 缓存），每次调用经 `loadContent()` 实例化新根。用于重复
    /// 构造同一 XAML 的热路径（列表条目等）：`requireXaml` 每次调用都读盘 +
    /// XamlReader 全量解析（毫秒级，列表重置一次可累积数百毫秒），本方法摊销
    /// 为纯实例化。x:Name 作用域由 `loadContent` 随实例注册，
    /// `requireElement` 照常可用；失败与 `requireXaml` 同样致命。
    @MainActor public func requireXamlView<T>(withString xaml: String, trTable: String? = nil) -> T {
        let template = cachedViewTemplate(key: xaml, trTable: trTable) { xaml }
        return loadViewRoot(from: template)
    }

    /// `requireXamlView(withString:)` 的资源形态：按资源名缓存，未命中才读盘。
    @MainActor public func requireXamlView<T>(withResource name: String, trTable: String? = nil) -> T {
        let template = cachedViewTemplate(key: name, trTable: trTable) {
            guard let path = resourceBundle.path(forResource: name, ofType: "xaml") else {
                fatalError("Can't find \(name).xaml in bundle \(resourceBundle)")
            }
            do {
                return try String(contentsOfFile: path, encoding: .utf8)
            } catch {
                fatalError("Load \(name).xaml failed with error: \(error)")
            }
        }
        return loadViewRoot(from: template)
    }

    @MainActor private func cachedViewTemplate(
        key: String, trTable: String?, readXaml: () -> String
    ) -> WinUI.DataTemplate {
        let cacheKey = "\(language.rawValue)|\(key)"
        if let cached = viewTemplateCache[cacheKey] {
            return cached
        }
        let dictionary: ResourceDictionary = requireXaml(
            withString: """
                <ResourceDictionary
                    xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
                    xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
                    <DataTemplate x:Key="RequireViewTemplate">
                \(readXaml())
                    </DataTemplate>
                </ResourceDictionary>
                """,
            trTable: trTable)
        guard let template = dictionary.lookup("RequireViewTemplate") as? WinUI.DataTemplate else {
            fatalError("requireXamlView: template not found in loaded ResourceDictionary")
        }
        viewTemplateCache[cacheKey] = template
        return template
    }

    @MainActor private func loadViewRoot<T>(from template: WinUI.DataTemplate) -> T {
        let content: WinUI.DependencyObject
        do {
            content = try template.loadContent()
        } catch {
            fatalError("requireXamlView: loadContent failed with error: \(error)")
        }
        guard let root = content as? T else {
            fatalError("requireXamlView: template content is not \(T.self)")
        }
        return root
    }

    /// Opens a brand-new `MainWindow` and navigates it to the given URL.
    ///
    /// - Parameters:
    ///   - urls: The route URL to resolve in the new window.
    ///   - forceMinimalMode: When `true`, the new window starts with
    ///     the NavigationView pane minimized and its closing handler skips
    ///     persisting the layout unless user expended it. Use for viewer-style
    ///     windows (e.g. slide presenters) where chrome would distract from content.
    @MainActor public func openNewWindow(
        with urls: [URL],
        forceMinimalMode: Bool = false
    ) {
        do {
            let window = MainWindow(urls: urls, forceMinimalMode: forceMinimalMode)
            try window.activate()
            window.bringToForeground()
        } catch {
            log.warning("openNewWindow: failed to activate new window: \(error)")
        }
    }

    /// Reveals a file or directory in File Explorer with the item selected in its parent folder.
    @MainActor public func revealInFileExplorer(_ url: URL) {
        Task {
            let options = FolderLauncherOptions()
            let folder: URL

            if url.hasDirectoryPath {
                folder = url
            } else {
                folder = url.deletingLastPathComponent()

                let filePath = url.filePath.replacingOccurrences(of: "/", with: "\\")
                if let fileItem = try? await StorageFile.getFileFromPathAsync(filePath).get() {
                    options.itemsToSelect?.append(fileItem)
                }
            }

            // The WinRT path APIs and explorer.exe /select both take native separators.
            let folderPath = folder.filePath.replacingOccurrences(of: "/", with: "\\")
            _ = try? await Launcher.launchFolderPathAsync(folderPath, options).get()
        }
    }
}
