import Foundation
import RsFoundation
import WinUI

@MainActor public protocol Module {
    var id: String { get }

    func titleBarRightHeaderItem(in context: WindowContext) -> UIElement?
    func navigationViewMenuItems(in context: WindowContext) -> [NavigationViewItemBase]
    func navigationViewFooterMenuItems(in context: WindowContext) -> [NavigationViewItemBase]
    func settingsGroup(in context: WindowContext) -> SettingsGroup?
    func aboutItems(in context: WindowContext) -> [SettingsCard]

    func navigationDidRequest(for url: URL, in context: WindowContext) -> Page?
}

extension Module {
    public func titleBarRightHeaderItem(in context: WindowContext) -> UIElement? {
        return nil
    }
    public func navigationViewMenuItems(in context: WindowContext)
        -> [NavigationViewItemBase]
    {
        return []
    }
    public func navigationViewFooterMenuItems(in context: WindowContext)
        -> [NavigationViewItemBase]
    {
        return []
    }
    public func settingsGroup(in context: WindowContext) -> SettingsGroup? {
        return nil
    }
    public func aboutItems(in context: WindowContext) -> [SettingsCard] {
        return []
    }

    public func navigationDidRequest(for url: URL, in context: WindowContext) -> Page? {
        return nil
    }
}
