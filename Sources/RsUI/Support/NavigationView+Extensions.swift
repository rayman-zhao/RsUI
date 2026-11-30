import Foundation
import WinUI
import WindowsFoundation

extension NavigationView {
    public func selectFirstItem() {
        if let firstItem = self.first(where: { _ in true }) {
            self.selectedItem = firstItem
        } else {
            selectSettingsItem()
        }
    }

    public func selectItem(with url: URL) {
        if url == SettingsPage.url {
            selectSettingsItem()
        } else if let path = self.path(to: { $0.url == url }), let item = path.last {
            if paneDisplayMode == .top {
                // 顶部窗格里子项在下拉菜单中，不在选择模型内：选中的是它的顶层项，同原生点选
                // 下拉里的子项。需要经 SelectedItem——顶层项可能还在溢出菜单里没有容器，改它的
                // IsSelected 传不到 NavigationView。WinUI 也不会因程序化选中把那一项挪出溢出菜单。
                selectedItem = path[0]
                // 取消选中的项会留着“有子项被选中”的标记继续画选中条，每次选中都把它归位。
                let topLevel: [AnyIVector<Any?>?] = [menuItems, footerMenuItems]
                for items in topLevel {
                    guard let items else { continue }
                    for case let it as NavigationViewItem in items {
                        it.isChildSelected = path.count > 1 && it === path[0]
                    }
                }
                return
            }
            if path.count > 1 {
                // WinUI 不因子项被选中而展开其父项；子项的容器要等展开并布局之后才生成，
                // 先布局再选中，选中指示条才会落到它身上。
                for ancestor in path.dropLast() {
                    ancestor.isExpanded = true
                }
                try? self.updateLayout()
            }
            if !item.isSelected {
                item.isSelected = true
            }
        } else if self.selectedItem != nil {
            self.selectedItem = nil
        }
    }

    public var firstItemURL: URL {
        if let url = self.first(where: { item in item.url != nil })?.url {
            return url
        } else {
            return SettingsPage.url
        }
    }

    private func selectSettingsItem() {
        if self.isSettingsVisible, let item = (self.settingsItem as? NavigationViewItem),
            !item.isSelected
        {
            item.isSelected = true
        }
    }

    private func first(where predicate: (NavigationViewItem) -> Bool) -> NavigationViewItem? {
        return path(to: predicate)?.last
    }

    /// 自顶层项起、到首个满足条件的项为止的路径。
    private func path(to predicate: (NavigationViewItem) -> Bool) -> [NavigationViewItem]? {
        return path(to: predicate, in: self.menuItems)
            ?? path(to: predicate, in: self.footerMenuItems)
    }

    private func path(
        to predicate: (NavigationViewItem) -> Bool, in items: AnyIVector<Any?>?,
        ancestors: [NavigationViewItem] = []
    ) -> [NavigationViewItem]? {
        guard let items else { return nil }

        for item in items {
            guard let navItem = item as? NavigationViewItem else { continue }

            let branch = ancestors + [navItem]
            if predicate(navItem) {
                return branch
            } else if let subpath = path(to: predicate, in: navItem.menuItems, ancestors: branch) {
                return subpath
            }
        }
        return nil
    }
}
