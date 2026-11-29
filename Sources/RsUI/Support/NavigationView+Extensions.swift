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
