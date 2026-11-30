import Foundation

/// 窗口壳的导航样式：导航窗格的方向，和标题栏里的导航按钮。
/// 框架不保存它——应用要持久化就自己存（它是 `PreferenceValue`），再经 `WindowContext.navigationStyle` 套用。
public struct NavigationViewStyle: Equatable, Sendable, Codable {
    public enum Orientation: Sendable, Equatable, Codable {
        /// 窗格在左侧；窗口变窄时由 NavigationView 自己收成紧凑条。
        case left
        /// 窗格横排在内容上方，带子项的菜单点开是下拉。
        case top
    }

    public enum Buttons: Sendable, Equatable, Codable {
        /// TitleBar 自带的后退按钮，能后退才显示（同 WinUI Gallery）。
        case back
        /// 窗口壳自定义的后退、前进两个按钮，始终显示。
        case backAndForward
    }

    public var orientation: Orientation
    public var buttons: Buttons

    public init(
        orientation: Orientation = .left, buttons: Buttons = .backAndForward
    ) {
        self.orientation = orientation
        self.buttons = buttons
    }
}
