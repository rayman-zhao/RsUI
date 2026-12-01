import Foundation
import WinUI

/// 一条搜索结果：搜索框的建议列表里只用标题，结果页的磁贴用全部字段。
public struct SearchResult: Equatable, Sendable {
    public let title: String
    public let url: URL
    public let subtitle: String?
    /// 磁贴左边的图片。直接交给 BitmapImage，所以本地文件、ms-appx:/// 和 http(s) 地址都可以；nil 不显示图片。
    public let imageURL: URL?

    public init(title: String, url: URL, subtitle: String? = nil, imageURL: URL? = nil) {
        self.title = title
        self.url = url
        self.subtitle = subtitle
        self.imageURL = imageURL
    }
}

/// 搜索结果的一组：结果页顶上筛选标签的一格，和这一格里的条目。
public struct SearchResultGroup: Equatable, Sendable {
    public let title: String
    public let results: [SearchResult]

    public init(title: String, results: [SearchResult]) {
        self.title = title
        self.results = results
    }
}

/// 一个结果都没有时模块给的说明：多个模块都给了，就在结果页上用标签切换；只给了一个就直接显示它。
public struct SearchEmptyView {
    public let title: String
    public let content: UIElement

    public init(title: String, content: UIElement) {
        self.title = title
        self.content = content
    }
}
