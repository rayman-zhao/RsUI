import UWP
import WinUI

// MARK: - State

/// `SpinBox` 的纯数值状态：在 `[minimum, maximum]` 域内维护一个整数值并负责步进。
/// 视觉、事件分发与按住连打在 `SpinBox`。
struct SpinBoxState {
    var minimum: Int = .min
    var maximum: Int = .max
    /// 每按一次的步长，不小于 1。
    var step: Int = 1
    var value: Int = 0

    init(value: Int = 0, minimum: Int = .min, maximum: Int = .max, step: Int = 1) {
        self.minimum = min(minimum, maximum)
        self.maximum = max(minimum, maximum)
        self.step = max(1, step)
        self.value = value
        _ = setValue(value)
    }

    /// 设值并收进范围。
    mutating func setValue(_ raw: Int) -> Bool {
        let newValue = min(max(raw, minimum), maximum)
        guard newValue != value else { return false }
        value = newValue
        return true
    }

    /// 归位按钮要把值设回到哪里：没设归位值，或现值已经在那里，都是 nil (不需要归位)。
    /// 归位值先收进范围——落在范围外的归位值，按了只到最近的端点
    func resetTarget(_ resetValue: Int?) -> Int? {
        guard let resetValue else { return nil }
        let target = min(max(resetValue, minimum), maximum)
        return target == value ? nil : target
    }

    /// 步进。两端默认不限，所以越界只可能来自整数溢出——溢出即停在对应的一端。
    mutating func step(up: Bool) -> Bool {
        let (moved, overflow) =
            up ? value.addingReportingOverflow(step) : value.subtractingReportingOverflow(step)
        return setValue(overflow ? (up ? maximum : minimum) : moved)
    }

    /// 调整域参数后重校验：minimum/maximum 乱序自动交换，step 钳到不小于 1，
    /// 现有值收进新范围。
    mutating func setDomain(minimum: Int? = nil, maximum: Int? = nil, step: Int? = nil) -> Bool {
        if let minimum { self.minimum = minimum }
        if let maximum { self.maximum = maximum }
        if self.minimum > self.maximum {
            swap(&self.minimum, &self.maximum)
        }
        if let step { self.step = max(1, step) }
        return setValue(value)
    }
}

// MARK: - Control

/// 只能按键步进的整数微调框 (spin box)：数值只读显示 (可拖选复制)，靠右侧上下两个按钮调整，不接受
/// 键入。没有清除按钮；要"一键归位"就设 `resetValue`。外观照 WinUI `NumberBox` 内嵌箭头的
/// 形态 (文本框底、边框与箭头按钮)，箭头收窄到 24，两个框并排放得进 240 宽的表单。
///
/// 交互：点击步进，按住连打 (RepeatButton 自带)；两个按钮是各自的 Tab 停靠点，
/// 聚焦后空格/回车与上下键同样步进。
public final class SpinBox: ContentControl, @unchecked Sendable {
    /// `valueChanged` 事件的负载。
    public struct Change {
        public let old: Int
        public let new: Int
    }

    /// 值真正变化时触发 (按钮、键盘、程序赋值)。
    public let valueChanged = EventWithArgumentHandler<SpinBox, Change>()

    private var state: SpinBoxState

    /// 当前值，setter 收进范围。
    public var value: Int {
        get { state.value }
        set { commitStateChange { $0.setValue(newValue) } }
    }

    /// 允许范围，乱序自动交换；setter 把当前值收进新范围。
    public var minimum: Int {
        get { state.minimum }
        set { commitStateChange { $0.setDomain(minimum: newValue) } }
    }

    public var maximum: Int {
        get { state.maximum }
        set { commitStateChange { $0.setDomain(maximum: newValue) } }
    }

    /// 每按一次的步长，不小于 1。
    public var step: Int {
        get { state.step }
        set { commitStateChange { $0.setDomain(step: newValue) } }
    }

    /// 归位按钮把值设回的目标；nil (默认) 没有这个按钮。
    /// 按钮在框内箭头左侧，只在值不在归位值上、并且指针停在框上或键盘焦点在框里时出现，其余时候收起不占位
    public var resetValue: Int? {
        didSet { updateUI() }
    }

    // XAML 命名元素
    private var frame: Border!
    private var valueText: TextBlock!
    private var upButton: RepeatButton!
    private var downButton: RepeatButton!
    private var resetButton: Button!

    /// 指针是否停在框上 (归位按钮的出现条件之一)
    private var hoveringControl = false

    public init(value: Int = 0, minimum: Int = Int.min, maximum: Int = Int.max, step: Int = 1) {
        state = SpinBoxState(value: value, minimum: minimum, maximum: maximum, step: step)
        super.init()

        setupUI()
        bindEvents()
        updateUI()
    }

    // MARK: - UI setup

    private static let xamlUI = """
        <Border xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
            Background="{ThemeResource TextControlBackground}" BorderBrush="{ThemeResource TextControlBorderBrush}"
            BorderThickness="{ThemeResource TextControlBorderThemeThickness}" CornerRadius="{ThemeResource ControlCornerRadius}"
            MinHeight="32">
            <!-- 箭头按钮照 NumberBox 的做法只换底色 (透明 / Subtle 次级 / Subtle 三级)，不动模板；HighContrast 不写字典，回落平台定义。
                 SubtleButtonStyle 的 TargetType 是 Button，套不到 RepeatButton 上 -->
            <Border.Resources>
                <ResourceDictionary>
                    <ResourceDictionary.ThemeDictionaries>
                        <ResourceDictionary x:Key="Light">
                            <SolidColorBrush x:Key="RepeatButtonBackground" Color="{ThemeResource SubtleFillColorTransparent}" />
                            <SolidColorBrush x:Key="RepeatButtonBackgroundPointerOver" Color="{ThemeResource SubtleFillColorSecondary}" />
                            <SolidColorBrush x:Key="RepeatButtonBackgroundPressed" Color="{ThemeResource SubtleFillColorTertiary}" />
                        </ResourceDictionary>
                        <ResourceDictionary x:Key="Dark">
                            <SolidColorBrush x:Key="RepeatButtonBackground" Color="{ThemeResource SubtleFillColorTransparent}" />
                            <SolidColorBrush x:Key="RepeatButtonBackgroundPointerOver" Color="{ThemeResource SubtleFillColorSecondary}" />
                            <SolidColorBrush x:Key="RepeatButtonBackgroundPressed" Color="{ThemeResource SubtleFillColorTertiary}" />
                        </ResourceDictionary>
                    </ResourceDictionary.ThemeDictionaries>
                </ResourceDictionary>
            </Border.Resources>
            <!-- 左右内边距是 NumberBox 的文本缩进 (10) 与箭头按钮离边框的留白 (4)；上下靠对齐居中，照搬它的 5/6 会把按钮顶出 32 高 -->
            <Grid ColumnDefinitions="*,Auto" Padding="10,0,4,0">
                <TextBlock Name="ValueText" VerticalAlignment="Center" Style="{StaticResource BodyTextBlockStyle}" IsTextSelectionEnabled="True" />
                <!-- 归位按钮叠在文字区右端、紧贴箭头，不单占一列：出现与收起都不改框宽。字形与字色同 TextBox 的清除按钮 -->
                <Button Name="ResetButton" Width="24" Height="24" MinWidth="0" MinHeight="0" Padding="0" BorderThickness="0"
                    Margin="0,0,2,0" HorizontalAlignment="Right" VerticalAlignment="Center" Visibility="Collapsed"
                    Foreground="{ThemeResource TextFillColorSecondaryBrush}" AutomationProperties.Name="{x:Tr Reset value}">
                    <FontIcon Glyph="&#xE894;" FontSize="12" />
                </Button>
                <StackPanel Grid.Column="1" Orientation="Horizontal" Spacing="2" VerticalAlignment="Center">
                    <RepeatButton Name="UpButton" Width="24" Height="24" MinWidth="0" MinHeight="0" Padding="0" BorderThickness="0"
                        AutomationProperties.Name="{x:Tr Increase value}">
                        <FontIcon Glyph="&#xE70E;" FontSize="12" />
                    </RepeatButton>
                    <RepeatButton Name="DownButton" Width="24" Height="24" MinWidth="0" MinHeight="0" Padding="0" BorderThickness="0"
                        AutomationProperties.Name="{x:Tr Decrease value}">
                        <FontIcon Glyph="&#xE70D;" FontSize="12" />
                    </RepeatButton>
                </StackPanel>
            </Grid>
        </Border>
        """

    private func setupUI() {
        let loaded: Border = App.context.requireXaml(withString: Self.xamlUI)
        frame = loaded
        valueText = loaded.requireElement("ValueText")
        upButton = loaded.requireElement("UpButton")
        downButton = loaded.requireElement("DownButton")
        resetButton = loaded.requireElement("ResetButton")

        content = loaded
        isTabStop = false
        horizontalAlignment = .stretch
        horizontalContentAlignment = .stretch
    }

    private func bindEvents() {
        upButton.click.addHandler { [weak self] _, _ in self?.step(up: true) }
        downButton.click.addHandler { [weak self] _, _ in self?.step(up: false) }
        upButton.keyDown.addHandler { [weak self] _, args in self?.handleKeyDown(args) }
        downButton.keyDown.addHandler { [weak self] _, args in self?.handleKeyDown(args) }
        resetButton.click.addHandler { [weak self] _, _ in self?.reset() }
        // 焦点事件直接挂在按钮上，不挂在框上靠冒泡：控件可能做类处理把它标成 Handled，冒泡就到不了框
        let buttons: [ButtonBase] = [upButton, downButton, resetButton]
        for button in buttons {
            button.gotFocus.addHandler { [weak self] _, _ in self?.updateUI() }
            button.lostFocus.addHandler { [weak self] _, _ in self?.updateUI() }
        }
        pointerEntered.addHandler { [weak self] _, _ in
            guard let self else { return }
            hoveringControl = true
            updateUI()
        }
        pointerExited.addHandler { [weak self] _, _ in
            guard let self else { return }
            hoveringControl = false
            updateUI()
        }

        isEnabledChanged.addHandler { [weak self] _, _ in self?.updateUI() }
        // 画刷一旦由代码设过就不再跟随 {ThemeResource}，主题切换后重取
        frame.actualThemeChanged.addHandler { [weak self] _, _ in self?.updateUI() }
    }

    // MARK: - Value

    private func commitStateChange(_ mutate: (inout SpinBoxState) -> Bool) {
        let old = state.value
        let valuesChanged = mutate(&state)
        updateUI()
        if valuesChanged {
            valueChanged.invoke(self, Change(old: old, new: state.value))
        }
    }

    private func step(up: Bool) {
        commitStateChange { $0.step(up: up) }
    }

    private func reset() {
        guard let target = state.resetTarget(resetValue) else { return }

        // 按钮随新值收起，焦点别跟着掉出去：交还给还能用的箭头
        let focus = resetButton.focusState
        commitStateChange { $0.setValue(target) }
        if focus != .unfocused {
            _ = try? (upButton.isEnabled ? upButton : downButton).focus(focus)
        }
    }

    /// 归位按钮只在用得上的时候出现：设了归位值、值不在那里，并且指针停在框上或键盘焦点在框里。
    /// 鼠标点箭头留下的指针焦点不算——算了 × 就会一直挂到别处取得焦点为止
    private var showsResetButton: Bool {
        guard isEnabled, state.resetTarget(resetValue) != nil else { return false }
        return hoveringControl || hasKeyboardFocusWithin
    }

    private var hasKeyboardFocusWithin: Bool {
        [upButton, downButton, resetButton].contains { $0.focusState == .keyboard }
    }

    private func handleKeyDown(_ args: KeyRoutedEventArgs?) {
        guard let args else { return }

        switch args.key {
        case .up: step(up: true)
        case .down: step(up: false)
        default: return
        }
        args.handled = true
    }

    private func updateUI() {
        valueText.text = "\(state.value)"
        upButton.isEnabled = state.value < state.maximum
        downButton.isEnabled = state.value > state.minimum
        resetButton.visibility = showsResetButton ? .visible : .collapsed

        // 禁用态没有可视状态可走，按文本框的 Disabled 画刷换色。文字不能取文本框自己的
        // TextControlForegroundDisabled：它重定向到的是 Color，不是 Brush。
        if isEnabled {
            Self.applyBrush("TextControlBackground") { frame.background = $0 }
            Self.applyBrush("TextControlBorderBrush") { frame.borderBrush = $0 }
            Self.applyBrush("TextControlForeground") { valueText.foreground = $0 }
        } else {
            Self.applyBrush("TextControlBackgroundDisabled") { frame.background = $0 }
            Self.applyBrush("TextControlBorderBrushDisabled") { frame.borderBrush = $0 }
            Self.applyBrush("TextFillColorDisabledBrush") { valueText.foreground = $0 }
        }
    }

    /// 取不到画刷时保留现值：把 nil 赋给属性会让底色或文字直接消失。
    private static func applyBrush(_ key: String, to assign: (Brush) -> Void) {
        if let brush = Brush.fluentTheme(key) {
            assign(brush)
        }
    }
}
