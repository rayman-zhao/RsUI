import Foundation
import RsFoundation
import WinAppSDK
import WinUI

/// 应用主题设置；没存过设置时的默认值是 auto，跟随系统。
public enum AppTheme: String, CaseIterable, Sendable, RawPreferenceValue {
    case light = "Light"
    case dark = "Dark"
    case auto = "Auto"

    public var isDark: Bool {
        switch self {
        case .dark: return true
        case .light: return false
        case .auto: return App.context.systemThemeObserver.isDark
        }
    }
    var applicationTheme: WinUI.ApplicationTheme {
        return isDark ? .dark : .light
    }
    public var elementTheme: WinUI.ElementTheme {
        return isDark ? .dark : .light
    }
    var titleBarTheme: WinAppSDK.TitleBarTheme {
        return isDark ? .dark : .light
    }

    public init() {
        self = .auto
    }

    mutating func toggle() {
        self = isDark ? .light : .dark
    }
}
