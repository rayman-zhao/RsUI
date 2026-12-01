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

    func searchSuggestions(for query: String, in context: WindowContext) -> [SearchResult]
    func searchResults(for query: String, in context: WindowContext) async -> [SearchResultGroup]
    func searchEmptyView(for query: String, in context: WindowContext) -> SearchEmptyView?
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

    /// 标题栏搜索框每输入一次调用，`query` 是原文。各模块的建议按模块顺序拼成下拉列表，
    /// 只显示标题，同名的只留靠前的一条；选中一条由框架直接打开它的地址，一条都没有时列表里显示 "No results found"。
    public func searchSuggestions(for query: String, in context: WindowContext) -> [SearchResult] {
        return []
    }

    /// 搜索结果页向每个模块要分组，各模块并发调用，谁先返回谁先显示，最终顺序仍是模块顺序；
    /// 空数组表示没有结果。耗时的搜索在这里 await，不要阻塞界面。
    public func searchResults(for query: String, in context: WindowContext) async -> [SearchResultGroup] {
        return []
    }

    /// 所有模块都返回了一个分组都没有时，结果页改为显示各模块的说明：多个模块都给了就用标签切换，
    /// 只有一个就直接显示它、不显示标签栏；模块都没给时是框架的一行 No results found。
    public func searchEmptyView(for query: String, in context: WindowContext) -> SearchEmptyView? {
        return nil
    }
}
