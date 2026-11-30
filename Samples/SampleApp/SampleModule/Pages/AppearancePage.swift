import Foundation
import Observation
import RsUI
import UWP
import WinUI

/// AppearancePage 的 ViewModel —— UI 状态的唯一事实来源。
/// 事件处理器只改 VM；控件刷新全部由 `startObserving` 观察流驱动，
/// 不在事件里直接改控件（AGENTS「UI & MVVM Conventions」的示范形态）。
@Observable
final class AppearanceViewModel {
    /// 主题设置在 RsUI 设置页，应用只能读有效深浅。
    var isThemeDark: Bool { App.context.isThemeDark }

    var isChinese: Bool {
        get { App.context.language == .zh_CN }
        set { App.context.language = newValue ? .zh_CN : .en_US }
    }
}

final class AppearancePage: RsUI.Page {
    private let viewModel = AppearanceViewModel()
    // content 每次重建（主题/语言切换）都会换一批控件：先取消上一批观察 Task，
    // 再为新一批控件挂观察，避免旧 Task 持续更新已卸载的控件。
    private var observingTasks: [Task<Void, Never>] = []

    deinit {
        // 观察闭包强引用本页控件与 ViewModel（见 startObserving 的契约），页面释放时必须终止
        observingTasks.forEach { $0.cancel() }
    }

    var view: UIElement?
    let url = URL(string: "rs://\(sampleModuleID)/appearance")!
    var title: String { tr("Appearance") }

    var header: Any? {
        featurePageHeader(
            title: tr("Theme & Language"),
            description: tr(
                "App.context.isThemeDark and App.context.language are @Observable. Any change rebuilds the chrome of every open window."
            )
        )
    }

    var content: WinUI.UIElement? {
        observingTasks.forEach { $0.cancel() }
        observingTasks.removeAll()

        let themeText = TextBlock()
        themeText.fontSize = 14
        themeText.text = viewModel.isThemeDark ? tr("Dark") : tr("Light")
        observingTasks.append(
            startObserving { [viewModel] in
                viewModel.isThemeDark
            } onChanged: { isDark in
                themeText.text = isDark ? tr("Dark") : tr("Light")
                return true
            })

        let themeCard = SettingsCard(
            headerIconGlyph: "\u{E771}",
            header: tr("Theme"),
            description: tr("Read-only; pick the theme on the Settings page."),
            content: themeText
        )

        let langToggle = ToggleSwitch()
        langToggle.isOn = viewModel.isChinese
        langToggle.onContent = "中文"
        langToggle.offContent = "EN"
        langToggle.toggled.addHandler { [weak viewModel] sender, _ in
            guard let toggle = sender as? ToggleSwitch, let viewModel else { return }
            viewModel.isChinese = toggle.isOn
        }
        observingTasks.append(
            startObserving { [viewModel] in
                viewModel.isChinese
            } onChanged: { isChinese in
                langToggle.isOn = isChinese
                return true
            })

        let langCard = SettingsCard(
            headerIconGlyph: "\u{F2B7}",
            header: tr("Language"),
            description: tr(
                "Sets App.context.language; the tr() helper flags untranslated keys when in zh_CN."),
            content: langToggle
        )

        return featurePageContent([themeCard, langCard])
    }
}
