import Foundation
import RsFoundation

/// 应用主题设置；没存过设置时的默认值是 auto，跟随系统。
public enum AppTheme: String, CaseIterable, Sendable, RawPreferenceValue {
    case light = "Light"
    case dark = "Dark"
    case auto = "Auto"

    public init() {
        self = .auto
    }
}
