import UWP
import WinUI
import WindowsFoundation

/// 图标加文字的按钮，按可用宽度分三档：放得下就图标加文字；放不下先收起图标只剩文字；再放不下收成正方形的图标按钮，
/// 这时 tooltip 补上文字。`Button` 的子类，外观、点击、Command、禁用态都是原生 `Button` 的。
/// 档位在布局时按父容器给的宽度决定：父容器要给它有限的宽度 (Grid 的 * 列、固定宽度)，放进 StackPanel 永远是图标加文字。
/// 正方形是最小形态，可用宽度比它还窄时按钮被裁到可用宽度 (WinUI 把排放槽小于期望尺寸的元素裁到槽内，不会溢出来)，不再收窄；
/// 父容器要给它至少这么宽。`padding` 设了之后不要再改：只剩图标的那一档控件会把左右两边
/// 改成正方形所需的值，离开那一档时还原。
public final class AdaptiveButton: Button, @unchecked Sendable {
    /// 当前显示的是哪一档
    public enum ContentMode {
        case iconAndText
        case textOnly
        case iconOnly
    }

    /// 图标的字形 (Segoe Fluent Icons 码点)。与 `text` 一样不能为空，空了的那一档什么都不显示
    public var glyph: String {
        didSet { icon.glyph = glyph }
    }

    /// 文字。辅助功能名称与 tooltip 由控件据它管理，使用方不要再设
    public var text: String {
        didSet {
            label.text = text
            try? AutomationProperties.setName(self, text)
            updateToolTip()
        }
    }

    /// 当前档位，布局时更新
    public private(set) var contentMode: ContentMode = .iconAndText

    /// 只剩图标那一档把左右内边距改成了正方形所需的值；这里是使用方设的原值，nil 表示 `padding` 就是使用方设的
    private var squaredPadding: WinUI.Thickness?

    private let icon: FontIcon
    private let label: TextBlock

    public init(glyph: String, text: String) {
        self.glyph = glyph
        self.text = text
        let row: StackPanel = App.context.requireXaml(withString: Self.xamlUI)
        icon = row.requireElement("Icon")
        label = row.requireElement("Label")
        icon.glyph = glyph
        label.text = text
        super.init()
        content = row
        try? AutomationProperties.setName(self, text)
    }

    // MARK: - Layout

    public override func measureOverride(_ availableSize: WindowsFoundation.Size) throws -> WindowsFoundation.Size {
        // 各档都按不限宽度量出自然宽度再与可用宽度比：拿可用宽度去量，内容会被压进这个宽度，比不出放不放得下
        let natural = WindowsFoundation.Size(width: .infinity, height: availableSize.height)
        let available = availableSize.width
        // 上一轮改过内边距 (见下) 的话，这一轮量出的各档宽度先换算回使用方设的内边距再比，
        // 不在量取里先还原再改：量取中每改一次属性布局就来一轮，每轮都改就成了布局循环
        let base = squaredPadding ?? padding
        let extra = Float((base.left + base.right) - (padding.left + padding.right))

        icon.visibility = .visible
        label.visibility = .visible
        let iconAndText = try super.measureOverride(natural)
        if available.isInfinite || iconAndText.width + extra <= available {
            return show(.iconAndText, unsquared(iconAndText, by: extra))
        }

        icon.visibility = .collapsed
        let textOnly = try super.measureOverride(natural)
        if textOnly.width + extra <= available {
            return show(.textOnly, unsquared(textOnly, by: extra))
        }

        // 量上一档时收起了图标，这一档要放回来：两样都收着量出来是零内容
        icon.visibility = .visible
        label.visibility = .collapsed
        let iconOnly = try super.measureOverride(natural)
        // 正方形的图标按钮：边长取这一档的高度，图标居中
        let contentWidth = iconOnly.width - Float(padding.left + padding.right)
        let inset = Double(iconOnly.height - contentWidth) / 2
        setPadding(WinUI.Thickness(left: inset, top: base.top, right: inset, bottom: base.bottom), base: base)
        return show(.iconOnly, try super.measureOverride(natural))
    }

    /// 放得下使用方设的内边距：上一轮改过就还原，宽度也换算回去
    private func unsquared(_ desired: WindowsFoundation.Size, by extra: Float) -> WindowsFoundation.Size {
        if let base = squaredPadding {
            setPadding(base, base: base)
        }
        return WindowsFoundation.Size(width: desired.width + extra, height: desired.height)
    }

    /// 只在值真变时写 `padding`。差不到 0.01 像素算没变：改过之后量回的宽度带着浮点误差，逐位比较会让每一轮都改一点点
    private func setPadding(_ target: WinUI.Thickness, base: WinUI.Thickness) {
        let current = padding
        func differs(_ a: Double, _ b: Double) -> Bool { abs(a - b) >= 0.01 }
        guard
            differs(current.left, target.left) || differs(current.top, target.top)
                || differs(current.right, target.right) || differs(current.bottom, target.bottom)
        else { return }
        padding = target
        squaredPadding = differs(target.left, base.left) || differs(target.right, base.right) ? base : nil
    }

    private func show(_ mode: ContentMode, _ desired: WindowsFoundation.Size) -> WindowsFoundation.Size {
        if contentMode != mode {
            contentMode = mode
            updateToolTip()
        }
        return desired
    }

    /// 只剩图标时文字看不见，tooltip 补上文字；其余档位清空
    private func updateToolTip() {
        try? ToolTipService.setToolTip(self, contentMode == .iconOnly ? text : nil)
    }

    // MARK: - XAML

    /// 图标与文字的间距 8：同 AppBarButton 标签在右侧的形态 (AppBarButtonTextLabelOnRightMargin 的左 8)。
    /// FontIcon 不继承按钮的字号 (默认 20，2026-12-28 实机量过)，与 14 的文字并排时定成 16；
    /// MinHeight 20 是 14 号文字的行高：只剩图标时行高不塌，按钮在三档之间高度不变
    private static let xamlUI = """
        <StackPanel xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
            Orientation="Horizontal" Spacing="8" MinHeight="20">
            <FontIcon Name="Icon" FontSize="16" VerticalAlignment="Center" />
            <TextBlock Name="Label" />
        </StackPanel>
        """
}
