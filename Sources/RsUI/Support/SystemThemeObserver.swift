import UWP

/// 系统应用主题（深色 / 浅色）及其变化通知。
final class SystemThemeObserver: @unchecked Sendable {
    /// 系统主题变化时调用，参数为新主题是否为深色。
    var themeChanged = EventHandler<Bool>()

    // 读写都在主线程：写入在 init 末尾的 Task 里，读取来自界面代码（AppTheme.isDark）。
    private(set) var isDark: Bool = false

    // UISettings 必须一直被强持有，否则事件不再触发。
    private let settings = UISettings()

    init() {
        isDark = readIsDark()

        // 回调不在界面线程上；强调色等颜色变化也会触发，所以只认主题确实变了的那次。
        settings.colorValuesChanged.addHandler { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }

                let dark = readIsDark()
                guard dark != isDark else { return }
                isDark = dark
                themeChanged.invoke(dark)
            }
        }
    }

    /// 微软文档的判定式：前景色偏亮（5G + 2R + B > 8×128）即深色模式；读不出来按浅色处理。
    private func readIsDark() -> Bool {
        guard let color = try? settings.getColorValue(.foreground) else { return false }
        return 5 * Int(color.g) + 2 * Int(color.r) + Int(color.b) > 8 * 128
    }
}
