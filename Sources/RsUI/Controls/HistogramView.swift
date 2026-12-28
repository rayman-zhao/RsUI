import UWP
import WinUI
import WindowsFoundation

// MARK: - Auto contrast

/// 自动对比度,照搬 QuPath `ImageDisplay.autoSetDisplayRange`:两端各允许裁掉 `saturation` 比例的像素。
/// 边缘 bin 比相邻 bin 大时视为尖峰 (未扫描区、已裁剪的像素),不计入总数;自两端向内累计,
/// 在越过预算的 bin 内按比例插值。低端尖峰同时被跳过;高端尖峰只剔出总数、走访仍会经过它
/// (同 QuPath,亮场切片的白底因此留在显示范围内)。总数 `total` 由调用方给 (直方图数据自带的像素数),
/// 不再对计数求和。
///
/// 直方图控件的按钮与 `autoAdjustContrast()` 用的就是它;没有控件、只要算法时 (如一个按钮处理所有通道)
/// 直接调 `HistogramView.Data.autoRange(domain:saturation:)` 或下面的 `range`。
public enum HistogramAutoContrast {
    /// 默认每端允许裁掉的像素比例 (QuPath 默认 0.1%)。
    public static let defaultSaturation: Double = 0.001

    /// 由各 bin 的计数算出显示范围 (两端取整到最近的整数);`saturation` 不在 (0, 1) 内或 `total` 不为正时
    /// 取整个 `domain`。
    public static func range(counts: [Int], total: Int, domain: ClosedRange<Int>, saturation: Double) -> ClosedRange<Int> {
        let binCount = counts.count
        guard binCount > 0, total > 0, saturation > 0, saturation < 1 else { return domain }

        let counts = counts.map(Double.init)
        let domain = Double(domain.lowerBound)...Double(domain.upperBound)
        let binWidth = (domain.upperBound - domain.lowerBound) / Double(binCount)
        var total = Double(total)
        var first = 0
        if binCount > 2 {
            if counts[0] > counts[1] {
                total -= counts[0]
                first = 1
            }
            if counts[binCount - 1] > counts[binCount - 2] {
                total -= counts[binCount - 1]
            }
        }
        let budget = total * saturation

        var lower = domain.lowerBound
        var remaining = budget
        for index in first..<binCount {
            if remaining < counts[index] {
                lower = domain.lowerBound + (Double(index) + remaining / counts[index]) * binWidth
                break
            }
            remaining -= counts[index]
        }

        var upper = domain.upperBound
        remaining = budget
        for index in stride(from: binCount - 1, through: 0, by: -1) {
            if remaining < counts[index] {
                upper = domain.lowerBound + (Double(index + 1) - remaining / counts[index]) * binWidth
                break
            }
            remaining -= counts[index]
        }
        if lower > upper { swap(&lower, &upper) }
        return Int(lower.rounded())...Int(upper.rounded())
    }
}

// MARK: - Control

/// 直方图控件:在图像的灰阶直方图上拖黑场 / 白场调对比度。滑块是原生 Slider 的外观,骑在图表底边上;
/// 选区内的曲线正常显示,选区外的淡显。自动对比度按钮的位置可选 (左 / 中 / 右 / 隐藏,见 `autoButtonPlacement`,默认隐藏);
/// 控件自己不显示数值,要读数的应用取 `range` 自己画。
///
/// 控件没有固定尺寸,充满宿主给的空间 (最小 96 高:80 图表 + 16 滑块下半)。
/// 交互:拖动滑块、拖动两滑块之间 (带着宽度整体平移)、点击图表 (就近滑块跳到点击处)、
/// 键盘 (聚焦滑块后 ←/→ 步进,PageUp/PageDown 大步进,Home/End 到边界)。
public final class HistogramView: ContentControl, @unchecked Sendable {

    /// 直方图数据。每个通道的 bin 沿 `[minimum, maximum]` 等分,计数是各 bin 的数量 (如像素数),
    /// 非负、尺度不限 (控件按最大值归一化)。`total` 是一个通道的计数所覆盖的总数 (RsSlide 的 `pixelCount`),
    /// 带着它是为了免得使用方再对计数求和;计数之和可以小于它 (掩膜、子采样),不应大于它。
    public enum Data: Equatable, Sendable {
        case gray(counts: [Int], total: Int)
        case rgb(red: [Int], green: [Int], blue: [Int], total: Int)

        /// 按分量数组构造 (RsSlide `SlideHistogram.counts` 的形态):一个数组是灰阶,三个是 RGB。
        public init(channelCounts: [[Int]], total: Int) {
            switch channelCounts.count {
            case 1:
                self = .gray(counts: channelCounts[0], total: total)
            case 3:
                self = .rgb(red: channelCounts[0], green: channelCounts[1], blue: channelCounts[2], total: total)
            default:
                preconditionFailure("A histogram takes one (gray) or three (RGB) count arrays, got \(channelCounts.count)")
            }
        }

        /// 各通道的计数数组,暗到亮。
        var channels: [[Int]] {
            switch self {
            case .gray(let counts, _): [counts]
            case .rgb(let red, let green, let blue, _): [red, green, blue]
            }
        }

        /// 还没有数据:没有曲线,自动对比度按钮禁用。`init` 的默认值,控件可以先建、数据后到。
        public static let empty = Data.gray(counts: [], total: 0)

        /// 一个通道的计数所覆盖的总数。
        public var total: Int {
            switch self {
            case .gray(_, let total), .rgb(_, _, _, let total): total
            }
        }

        /// 有非零计数:才有曲线,自动对比度才可用。
        public var hasCounts: Bool {
            channels.contains { $0.contains { $0 > 0 } }
        }

        /// 按这份计数自动设定显示范围,算法同 `HistogramAutoContrast.range`:RGB 取三通道计数之和,总数相应乘通道数;
        /// 没有计数时为 nil。
        public func autoRange(
            domain: ClosedRange<Int>, saturation: Double = HistogramAutoContrast.defaultSaturation
        ) -> ClosedRange<Int>? {
            let channels = self.channels
            let binCount = channels.map(\.count).min() ?? 0
            guard binCount > 0, hasCounts else { return nil }

            let counts = (0..<binCount).map { index in channels.reduce(0) { $0 + $1[index] } }
            return HistogramAutoContrast.range(counts: counts, total: total * channels.count, domain: domain, saturation: saturation)
        }
    }

    /// 曲线画法:填充区域,或 1px 折线。
    public enum CurveStyle {
        case area
        case line
    }

    /// 图表的配色:`.theme` 跟随应用主题,图表不带底板;`.dark` 是图像查看器的样子 —— 图表带黑底底板 (只圆顶角,
    /// 底边直角接轨道)、白色灰阶曲线,框内的数值与按钮按深色主题取色,与应用主题无关。
    /// 轨道与滑块在框外,两种样式下都跟随应用主题。
    public enum ChartStyle {
        case theme
        case dark
    }

    /// RGB 的一个通道;`rawValue` 是它在 `Data(channelCounts:total:)` 里的数组下标。
    public enum Channel: Int, CaseIterable, Sendable {
        case red = 0
        case green = 1
        case blue = 2
    }

    /// 自动对比度按钮的位置:图表顶部靠左 / 居中 / 靠右,或隐藏 (隐藏时 `autoAdjustContrast()` 照常可用)。
    public enum AutoButtonPlacement {
        case left
        case center
        case right
        case hidden
    }

    /// `valueChanged` 事件的负载。
    public struct Change {
        public let old: ClosedRange<Int>
        public let new: ClosedRange<Int>
    }

    /// 选区变化时触发 (拖动、点击图表、键盘、程序赋值、自动对比度)。
    public let valueChanged = EventWithArgumentHandler<HistogramView, Change>()

    /// 直方图数据,可以先建控件再设置;没有数据 (`Data.empty`) 时没有曲线、自动对比度按钮禁用。
    public var data: Data {
        didSet {
            guard oldValue != data else { return }
            // 选区的裁剪矩形只挂在激活的曲线上,激活集 (灰阶 / RGB) 由数据决定:数据晚于布局到达时,
            // 新激活那组的裁剪还停在初始的空矩形,选区内那层整层被裁掉,只剩淡显层。
            updateSelectionLayout()
            updateCurves()
            updateAutoButton()
        }
    }

    public var curveStyle: CurveStyle = .area {
        didSet { applyCurveStyle() }
    }

    public var chartStyle: ChartStyle = .theme {
        didSet {
            guard oldValue != chartStyle else { return }
            applyChartStyle()
        }
    }

    /// RGB 三通道的绘制顺序,靠后的画在上面:曲线是半透明的,重叠处偏向靠后的通道。三个通道各列一次。
    /// 默认蓝、绿、红,适合 H&E 切片:红通道最能区分细胞核与伊红,画在最上面不被盖住。
    public var channelOrder: [Channel] = [.blue, .green, .red] {
        didSet {
            precondition(
                channelOrder.count == Channel.allCases.count && Set(channelOrder).count == Channel.allCases.count,
                "channelOrder must list each RGB channel exactly once")
            guard oldValue != channelOrder else { return }
            applyChannelOrder()
        }
    }

    /// 自动对比度按钮放哪。默认隐藏:直方图两端常有尖峰 (亮场切片的白底堆在最亮端),按钮会压住数据,
    /// 要不要、放哪由使用方按场景决定。
    public var autoButtonPlacement: AutoButtonPlacement = .hidden {
        didSet {
            guard oldValue != autoButtonPlacement else { return }
            applyAutoButtonPlacement()
        }
    }

    /// 自动对比度时每端允许裁掉的像素比例 (QuPath 默认 0.1%)。
    public var autoContrastSaturation: Double = HistogramAutoContrast.defaultSaturation

    private var state: RangeSliderState

    /// 状态沿用 Double 的 `RangeSliderState`:域、步长都是整数,值始终落在网格上,取整只防浮点尾差。
    private static func intValue(_ value: Double) -> Int {
        Int(value.rounded())
    }

    /// 当前选区。setter 乱序自动交换、间距不足自动补齐。
    public var range: ClosedRange<Int> {
        get { lowerValue...upperValue }
        set { commitStateChange { $0.setRange(lower: Double(newValue.lowerBound), upper: Double(newValue.upperBound)) } }
    }

    public var lowerValue: Int {
        get { Self.intValue(state.lowerValue) }
        set { commitStateChange { $0.setLower(Double(newValue)) } }
    }

    public var upperValue: Int {
        get { Self.intValue(state.upperValue) }
        set { commitStateChange { $0.setUpper(Double(newValue)) } }
    }

    public var minimum: Int {
        get { Self.intValue(state.minimum) }
        set { commitStateChange { $0.setDomain(minimum: Double(newValue)) } }
    }

    public var maximum: Int {
        get { Self.intValue(state.maximum) }
        set { commitStateChange { $0.setDomain(maximum: Double(newValue)) } }
    }

    /// 步长,小于 1 按 1 计 (整数取值没有更细的步长)。
    public var stepFrequency: Int {
        get { Self.intValue(state.stepFrequency) }
        set { commitStateChange { $0.setDomain(stepFrequency: Double(max(newValue, 1))) } }
    }

    /// lower 与 upper 允许的最小间距 (超出域宽时钳制到域宽);`0` 表示两端可以重合。
    public var minGap: Int {
        get { Self.intValue(state.minGap) }
        set { commitStateChange { $0.setDomain(minGap: Double(newValue)) } }
    }

    private enum Handle {
        case lower
        case upper

        var isLower: Bool {
            if case .lower = self { return true }
            return false
        }
    }

    private enum Metrics {
        /// 图表底边以下的滑块下半与留白,与模板第二行等高。
        static let bandHeight = SliderThumb.size / 2 + 7
        static let trackHeight: Double = 4
        /// 选区窄于该宽度时停用整体拖动的命中面,回落到就近滑块。
        static let fillDragMinWidth: Double = 8
    }

    /// 一个通道的四条曲线:选区外的填充 / 折线,和裁到选区内的填充 / 折线;连同装它们的整层。
    private struct Curves {
        let layer: Grid
        let area: Polygon
        let areaInRange: Polygon
        let line: Polyline
        let lineInRange: Polyline
        let areaClip: RectangleGeometry
        let lineClip: RectangleGeometry
    }

    // XAML 命名元素
    private var root: Grid!
    private var singleGroup: Grid!
    private var rgbGroup: Grid!
    private var singleCurves: Curves!
    private var rgbCurves: [Curves] = []
    private var activeRectangle: Rectangle!
    private var trackBackground: Border!
    private var chartBackdrop: Border!
    private var lowerThumb: Thumb!
    private var upperThumb: Thumb!
    private var autoButton: Button!
    /// 两滑块之间的透明 Thumb 命中面:拖动它 = 同步平移 (保持宽度)。
    private var fillDrag: Thumb!
    /// 滑块、选区命中面与自动对比度按钮原生对象的 IUnknown 身份,见 `pressedOnChrome`。
    private var chromeIdentities: [WindowsFoundation.IUnknown] = []

    /// 图表点击发起的拖拽 (滑块抓取、选区平移由 Thumb 的 drag* 事件驱动,三路并存)。
    private var trackDraggingHandle: Handle?
    private var thumbDragHandle: Handle?
    private var fillDragging = false
    /// 拖拽期间指针位置与值的抓取偏移 (值域单位),首个 pointerMoved 时初始化。
    private var thumbGrabOffset: Double?
    private var fillGrabOffset: Double?

    public init(
        data: Data = .empty,
        minimum: Int = 0,
        maximum: Int = 255,
        lowerValue: Int = 0,
        upperValue: Int = 255,
        stepFrequency: Int = 1,
        minGap: Int = 0
    ) {
        self.data = data
        state = RangeSliderState(
            minimum: Double(minimum),
            maximum: Double(maximum),
            stepFrequency: Double(max(stepFrequency, 1)),
            minGap: Double(minGap),
            lowerValue: Double(lowerValue),
            upperValue: Double(upperValue))
        super.init()

        setupUI()
        bindEvents()
        applyCurveStyle()
        updateSelectionLayout()
        updateCurves()
        updateAutoButton()
    }

    // MARK: - Auto contrast

    /// 按直方图自动设定选区 (自动对比度按钮调用的就是它,按钮隐藏时也可直接调)。RGB 取三通道计数之和,总数相应乘通道数;
    /// 没有计数时什么都不做。
    public func autoAdjustContrast() {
        guard let auto = data.autoRange(domain: minimum...maximum, saturation: autoContrastSaturation) else { return }
        range = auto
    }

    // MARK: - UI setup

    private func setupUI() {
        let loaded: Grid = App.context.requireXaml(withString: HistogramView.xamlUI)
        root = loaded
        singleGroup = loaded.requireElement("SingleCurves")
        rgbGroup = loaded.requireElement("RgbCurves")
        singleCurves = makeCurves(in: loaded, name: "Single")
        rgbCurves = (0..<3).map { makeCurves(in: loaded, name: "Rgb\($0)") }
        applyChannelOrder()
        activeRectangle = loaded.requireElement("ActiveRectangle")
        trackBackground = loaded.requireElement("TrackBackground")
        chartBackdrop = loaded.requireElement("ChartBackdrop")
        lowerThumb = loaded.requireElement("LowerThumb")
        upperThumb = loaded.requireElement("UpperThumb")
        fillDrag = loaded.requireElement("FillDrag")
        autoButton = loaded.requireElement("AutoButton")
        chromeIdentities =
            ([lowerThumb, upperThumb, fillDrag, autoButton] as [UIElement]).compactMap(Self.identity(of:))

        content = loaded
        isTabStop = false
        minWidth = 96
        minHeight = 96
        horizontalAlignment = .stretch
        verticalAlignment = .stretch
        horizontalContentAlignment = .stretch
        verticalContentAlignment = .stretch
        applyChartStyle()
        applyAutoButtonPlacement()
    }

    private func makeCurves(in root: Grid, name: String) -> Curves {
        let areaClip = RectangleGeometry()
        let lineClip = RectangleGeometry()
        let areaInRange: Polygon = root.requireElement("\(name)AreaInRange")
        let lineInRange: Polyline = root.requireElement("\(name)LineInRange")
        areaInRange.clip = areaClip
        lineInRange.clip = lineClip
        return Curves(
            layer: root.requireElement(name),
            area: root.requireElement("\(name)Area"),
            areaInRange: areaInRange,
            line: root.requireElement("\(name)Line"),
            lineInRange: lineInRange,
            areaClip: areaClip,
            lineClip: lineClip)
    }

    private func bindEvents() {
        // 指针事件必须注册在控件自身:capturePointer 捕获在 self 上,捕获期间的事件只在捕获元素上触发并向上冒泡。
        pointerPressed.addHandler { [weak self] _, args in self?.handlePointerPressed(args) }
        pointerMoved.addHandler { [weak self] _, args in self?.handlePointerMoved(args) }
        pointerReleased.addHandler { [weak self] _, args in self?.handlePointerReleased(args) }
        pointerCanceled.addHandler { [weak self] _, _ in self?.trackDraggingHandle = nil }
        pointerCaptureLost.addHandler { [weak self] _, _ in self?.trackDraggingHandle = nil }

        // 滑块:Thumb 原生拖拽只借用按压 / 释放生命周期,值更新由 self 的 pointerMoved 以绝对位置驱动 ——
        // Thumb.DragDelta 的增量在拖拽起点的旧坐标系里度量,滑块自身被移动后会形成正反馈,不可用。
        lowerThumb.dragStarted.addHandler { [weak self] _, _ in self?.handleThumbDragStarted(.lower) }
        upperThumb.dragStarted.addHandler { [weak self] _, _ in self?.handleThumbDragStarted(.upper) }
        lowerThumb.dragCompleted.addHandler { [weak self] _, _ in self?.handleThumbDragCompleted() }
        upperThumb.dragCompleted.addHandler { [weak self] _, _ in self?.handleThumbDragCompleted() }

        // 选区命中面:拖动 = 整体平移 (同样只借生命周期,值走 pointerMoved)。
        fillDrag.dragStarted.addHandler { [weak self] _, _ in self?.handleFillDragStarted() }
        fillDrag.dragCompleted.addHandler { [weak self] _, _ in self?.handleFillDragCompleted() }

        lowerThumb.keyDown.addHandler { [weak self] _, args in self?.handleKeyDown(.lower, args) }
        upperThumb.keyDown.addHandler { [weak self] _, args in self?.handleKeyDown(.upper, args) }

        autoButton.click.addHandler { [weak self] _, _ in self?.autoAdjustContrast() }
        isEnabledChanged.addHandler { [weak self] _, _ in self?.updateEnabledAppearance() }
        root.sizeChanged.addHandler { [weak self] _, _ in self?.layoutDidResize() }
        root.loaded.addHandler { [weak self] _, _ in self?.layoutDidResize() }
    }

    // MARK: - Value

    /// 统一的改值入口:改 state → 重排视觉 → 值变化时广播。
    private func commitStateChange(_ mutate: (inout RangeSliderState) -> Bool) {
        let old = range
        let valuesChanged = mutate(&state)
        updateSelectionLayout()
        if valuesChanged {
            valueChanged.invoke(self, Change(old: old, new: range))
        }
    }

    private var activeCurves: [Curves] {
        if case .gray = data { return [singleCurves] }
        return rgbCurves
    }

    private var allCurves: [Curves] {
        [singleCurves] + rgbCurves
    }

    // MARK: - Layout

    /// 图表底边以下的滑块跟着图表走,曲线按像素重画。
    private func layoutDidResize() {
        updateSelectionLayout()
        updateCurves()
    }

    private var chartWidth: Double {
        max(0, Double(root.actualWidth) - SliderThumb.size)
    }

    private var chartHeight: Double {
        max(0, Double(root.actualHeight) - Metrics.bandHeight)
    }

    /// 滑块左缘的像素 x。
    private func thumbX(ofValue value: Double) -> Double {
        state.fraction(of: value) * chartWidth
    }

    /// 像素 x (相对 root) → 未钳制的行程比例;滑块中心可触达行程全长。
    private func fraction(atX x: Double) -> Double {
        chartWidth > 0 ? (x - SliderThumb.size / 2) / chartWidth : 0
    }

    private func thumbCenterX(of handle: Handle) -> Double {
        thumbX(ofValue: handle.isLower ? state.lowerValue : state.upperValue) + SliderThumb.size / 2
    }

    /// 重排滑块、选区与各通道的裁剪矩形。
    private func updateSelectionLayout() {
        let lowerX = thumbX(ofValue: state.lowerValue)
        let upperX = thumbX(ofValue: state.upperValue)
        // 图表底边即轨道顶边:轨道不压曲线 (轨道半透明,叠在曲线上会透出一条亮边)。
        let baseline = chartHeight
        let trackCenter = baseline + Metrics.trackHeight / 2

        try? Canvas.setLeft(lowerThumb, lowerX)
        try? Canvas.setTop(lowerThumb, trackCenter - SliderThumb.size / 2)
        try? Canvas.setLeft(upperThumb, upperX)
        try? Canvas.setTop(upperThumb, trackCenter - SliderThumb.size / 2)

        try? Canvas.setLeft(activeRectangle, lowerX + SliderThumb.size / 2)
        try? Canvas.setTop(activeRectangle, baseline)
        activeRectangle.width = max(0, upperX - lowerX)

        // 图表的原点在自身 Margin 内侧,即滑块行程的起点,与滑块左缘同一坐标系。
        let clip = Rect(
            x: Float(lowerX), y: 0, width: Float(max(0, upperX - lowerX)), height: Float(baseline))
        for curves in activeCurves {
            curves.areaClip.rect = clip
            curves.lineClip.rect = clip
        }

        // 选区命中面覆盖 [lower 中心, upper 中心],以轨道为中心上下各 16;过窄 (两滑块接近重合) 时停用命中。
        try? Canvas.setLeft(fillDrag, lowerX + SliderThumb.size / 2)
        try? Canvas.setTop(fillDrag, trackCenter - Metrics.bandHeight)
        fillDrag.width = max(0, upperX - lowerX)
        fillDrag.isHitTestVisible = (upperX - lowerX) >= Metrics.fillDragMinWidth
    }

    // MARK: - Curves

    /// 按当前尺寸重画曲线。各通道共用一个纵向刻度 (取各通道的最大计数);折线连过各格的中心,
    /// 格宽时是曲线而不是阶梯,格窄时与阶梯无异。
    private func updateCurves() {
        let channels = data.channels
        let isSingle = channels.count == 1
        singleGroup.visibility = isSingle ? .visible : .collapsed
        rgbGroup.visibility = isSingle ? .collapsed : .visible

        let peak = channels.flatMap { $0 }.max() ?? 0
        let hasData = peak > 0
        let width = chartWidth
        let height = chartHeight
        for (index, curves) in activeCurves.enumerated() {
            let counts = hasData ? channels[index] : []
            var points: [WindowsFoundation.Point] = []
            points.reserveCapacity(counts.count + 2)
            for (bin, count) in counts.enumerated() {
                points.append(WindowsFoundation.Point(
                    x: Float(width * (Double(bin) + 0.5) / Double(counts.count)),
                    y: Float(height * (1 - Double(max(count, 0)) / Double(peak)))))
            }
            // 每条曲线各建一份集合:同一个 PointCollection 挂到两个元素上,setter (try!) 直接崩。
            curves.line.points = makePointCollection(points)
            curves.lineInRange.points = makePointCollection(points)

            if let last = points.last, let first = points.first {
                points.append(WindowsFoundation.Point(x: last.x, y: Float(height)))
                points.append(WindowsFoundation.Point(x: first.x, y: Float(height)))
            }
            curves.area.points = makePointCollection(points)
            curves.areaInRange.points = makePointCollection(points)
        }
    }

    private func makePointCollection(_ points: [WindowsFoundation.Point]) -> PointCollection {
        let collection = PointCollection()
        collection.replaceAll(points)
        return collection
    }

    /// 按 `channelOrder` 重排 RGB 各层 (先清空再依次追加,靠后的在上)。
    private func applyChannelOrder() {
        rgbGroup.children.clear()
        for channel in channelOrder {
            rgbGroup.children.append(rgbCurves[channel.rawValue].layer)
        }
    }

    private func applyCurveStyle() {
        for curves in allCurves {
            curves.area.visibility = curveStyle == .area ? .visible : .collapsed
            curves.areaInRange.visibility = curves.area.visibility
            curves.line.visibility = curveStyle == .line ? .visible : .collapsed
            curves.lineInRange.visibility = curves.line.visibility
        }
    }

    private func updateAutoButton() {
        autoButton.isEnabled = data.hasCounts
    }

    /// 左右边距在 XAML 里对称 (4,4,4,0),三种对齐只改对齐方式,隐藏只改可见性。
    private func applyAutoButtonPlacement() {
        switch autoButtonPlacement {
        case .left:
            autoButton.horizontalAlignment = .left
            autoButton.visibility = .visible
        case .center:
            autoButton.horizontalAlignment = .center
            autoButton.visibility = .visible
        case .right:
            autoButton.horizontalAlignment = .right
            autoButton.visibility = .visible
        case .hidden:
            autoButton.visibility = .collapsed
        }
    }

    /// 模板里没有可视状态,禁用态的画刷在这里换 (滑块模板自己的 Disabled 状态只改缩放不变色)。
    /// 轨道与滑块在图表框之外、落在宿主表面上,一律取应用主题 (`.dark` 只强制框内取深色)。
    private func updateEnabledAppearance() {
        let suffix = isEnabled ? "" : "Disabled"
        guard
            let thumb = Brush.fluentTheme("SliderThumbBackground" + suffix),
            let track = Brush.fluentTheme("SliderTrackFill" + suffix),
            let selection = Brush.fluentTheme("SliderTrackValueFill" + suffix)
        else { return }

        lowerThumb.background = thumb
        upperThumb.background = thumb
        trackBackground.background = track
        activeRectangle.fill = selection
    }

    /// `.dark` 把整棵子树切到深色主题字典:框内的曲线、数值、自动对比度按钮随之取深色变体 (设置后立即重解析);
    /// 框外的轨道与滑块落在宿主表面上,由代码改回应用主题的画刷。
    private func applyChartStyle() {
        let isDark = chartStyle == .dark
        root.requestedTheme = isDark ? .dark : .default
        chartBackdrop.visibility = isDark ? .visible : .collapsed
        updateEnabledAppearance()
        updateThumbOuters()
    }

    /// 滑块模板的根就是外圈。`.dark` 下外圈换成白色 (上半压在黑底框上,官方深色主题的深灰外圈看不清);
    /// 外圈与边框的官方画刷都取应用主题 —— 滑块在框外,落在宿主表面上 (浅色宿主上白圈靠边框显形)。
    private func updateThumbOuters() {
        let white = SolidColorBrush()
        white.color = Color.make(rgb: 0xFFFFFF)
        let ring = Brush.fluentTheme("SliderThumbBorderBrush")
        for thumb: Thumb in [lowerThumb, upperThumb] {
            _ = try? thumb.applyTemplate()
            guard let outer = try? VisualTreeHelper.getChild(thumb, 0) as? Border else { continue }
            outer.background = chartStyle == .dark ? white : Brush.fluentTheme("SliderOuterThumbBackground")
            outer.borderBrush = ring
        }
    }

    // MARK: - Pointer interaction

    private func handlePointerPressed(_ args: PointerRoutedEventArgs?) {
        guard isEnabled, let args, let point = try? args.getCurrentPoint(root) else { return }
        guard thumbDragHandle == nil, !fillDragging, !pressedOnChrome(args) else { return }

        let x = Double(point.position.x)
        let handle = nearestHandle(toX: x)
        raiseThumb(of: handle)
        _ = try? thumbControl(of: handle).focus(.pointer)

        trackDraggingHandle = handle
        _ = try? capturePointer(args.pointer)
        applyValue(atX: x)
        args.handled = true
    }

    private func handlePointerMoved(_ args: PointerRoutedEventArgs?) {
        guard let args, let point = try? args.getCurrentPoint(root) else { return }
        let x = Double(point.position.x)

        // 三种拖拽共用绝对位置驱动。Thumb 原生捕获期间事件在 Thumb 上触发并冒泡到 self。
        if trackDraggingHandle != nil {
            applyValue(atX: x)
            args.handled = true
        } else if let handle = thumbDragHandle {
            applyThumbDrag(handle, pointerX: x)
            args.handled = true
        } else if fillDragging {
            applyFillDrag(pointerX: x)
            args.handled = true
        }
    }

    private func handlePointerReleased(_ args: PointerRoutedEventArgs?) {
        guard trackDraggingHandle != nil, let args else { return }
        trackDraggingHandle = nil
        try? releasePointerCapture(args.pointer)
        args.handled = true
    }

    /// 按压是否落在滑块、选区命中面或自动对比度按钮上 (沿 visual tree 上溯):这几样自己处理指针,
    /// 图表点击不介入 (滑块原生拖拽不从点击处跳值)。
    /// 包装没有身份表 —— 同一个原生对象每次取回都是新包装,`===` 认不出;接口指针又随来源不同而错位,
    /// 只有 IUnknown 身份可比。
    private func pressedOnChrome(_ args: PointerRoutedEventArgs) -> Bool {
        var element = args.originalSource as? UIElement
        while let current = element {
            if let identity = Self.identity(of: current),
                chromeIdentities.contains(where: { $0.pUnk.borrow == identity.pUnk.borrow }) {
                return true
            }
            element = (try? VisualTreeHelper.getParent(current)) as? UIElement
        }
        return false
    }

    private static func identity(of element: UIElement) -> WindowsFoundation.IUnknown? {
        try? element.thisPtr.QueryInterface()
    }

    private func applyValue(atX x: Double) {
        let target = state.value(atFraction: fraction(atX: x))
        guard let handle = trackDraggingHandle else { return }
        commitStateChange { state in
            handle.isLower ? state.setLower(target) : state.setUpper(target)
        }
    }

    private func handleThumbDragStarted(_ handle: Handle) {
        raiseThumb(of: handle)
        thumbGrabOffset = nil
        thumbDragHandle = handle
        _ = try? thumbControl(of: handle).focus(.pointer)
    }

    /// 保持"抓在滑块哪里就跟到哪里"、起步不跳值。
    private func applyThumbDrag(_ handle: Handle, pointerX: Double) {
        let rawFraction = fraction(atX: pointerX)
        // 指针甩出行程两端时不再保持抓取偏移,值直接钉到边界。
        if rawFraction < 0 || rawFraction > 1 {
            let bound = rawFraction < 0 ? state.minimum : state.maximum
            commitStateChange { state in
                handle.isLower ? state.setLower(bound) : state.setUpper(bound)
            }
            return
        }

        let target = state.value(atFraction: rawFraction)
        if thumbGrabOffset == nil {
            thumbGrabOffset = (handle.isLower ? state.lowerValue : state.upperValue) - target
        }
        let adjusted = target + (thumbGrabOffset ?? 0)
        commitStateChange { state in
            handle.isLower ? state.setLower(adjusted) : state.setUpper(adjusted)
        }
    }

    private func handleThumbDragCompleted() {
        thumbDragHandle = nil
        thumbGrabOffset = nil
    }

    // MARK: - Fill (window) drag interaction

    private func handleFillDragStarted() {
        fillGrabOffset = nil
        fillDragging = true
    }

    /// 以首个 pointerMoved 的指针值为锚保持宽度不变,整体平移并钳制在域内。
    private func applyFillDrag(pointerX: Double) {
        let pointerValue = state.value(atFraction: fraction(atX: pointerX))
        // state 的读取都在 inout 闭包之外完成:闭包内再读会触发 Swift 独占性检查而崩溃。
        if fillGrabOffset == nil {
            fillGrabOffset = state.lowerValue - pointerValue
        }
        let delta = pointerValue + (fillGrabOffset ?? 0) - state.lowerValue
        // 按整步平移,值始终落在网格上 (整数取值)。
        commitStateChange { $0.shift(by: delta) }
    }

    private func handleFillDragCompleted() {
        fillDragging = false
        fillGrabOffset = nil
    }

    private func nearestHandle(toX x: Double) -> Handle {
        // 平手时偏向 lower。
        let lowerDiff = abs(x - thumbCenterX(of: .lower))
        let upperDiff = abs(x - thumbCenterX(of: .upper))
        return upperDiff < lowerDiff ? .upper : .lower
    }

    private func thumbControl(of handle: Handle) -> Thumb {
        handle.isLower ? lowerThumb : upperThumb
    }

    /// 拖拽中的滑块提升 z-order。
    private func raiseThumb(of handle: Handle) {
        try? Canvas.setZIndex(thumbControl(of: handle), 10)
        try? Canvas.setZIndex(thumbControl(of: handle.isLower ? Handle.upper : Handle.lower), 0)
    }

    // MARK: - Keyboard interaction

    private func handleKeyDown(_ handle: Handle, _ args: KeyRoutedEventArgs?) {
        guard isEnabled, let args else { return }
        let step = state.stepFrequency

        switch args.key {
        case VirtualKey.left, VirtualKey.right:
            moveHandle(handle, by: (args.key == VirtualKey.left ? -1 : 1) * step)
        case VirtualKey.pageUp, VirtualKey.pageDown:
            moveHandle(handle, by: (args.key == VirtualKey.pageUp ? 1 : -1) * step * 10)
        case VirtualKey.home:
            let target = handle.isLower ? state.minimum : state.lowerValue + state.minGap
            commitStateChange { state in
                handle.isLower ? state.setLower(target) : state.setUpper(target)
            }
        case VirtualKey.end:
            let target = handle.isLower ? state.upperValue - state.minGap : state.maximum
            commitStateChange { state in
                handle.isLower ? state.setLower(target) : state.setUpper(target)
            }
        default:
            return
        }
        args.handled = true
    }

    private func moveHandle(_ handle: Handle, by delta: Double) {
        guard delta != 0 else { return }
        let target = (handle.isLower ? state.lowerValue : state.upperValue) + delta
        commitStateChange { state in
            handle.isLower ? state.setLower(target) : state.setUpper(target)
        }
    }

    // MARK: - XAML

    private static let xamlUI = """
        <Grid
            xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
            xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
            Name="Root"
            MinHeight="96"
            Background="Transparent">
            <Grid.Resources>
                <ResourceDictionary>
                    <!-- 灰阶曲线画刷跟着 root 的主题字典走:.theme 取应用主题,.dark 强制深色后是白色 -->
                    <ResourceDictionary.ThemeDictionaries>
                        <ResourceDictionary x:Key="Light">
                            <SolidColorBrush x:Key="ChartCurveFill" Color="{ThemeResource TextFillColorSecondary}" />
                        </ResourceDictionary>
                        <ResourceDictionary x:Key="Dark">
                            <SolidColorBrush x:Key="ChartCurveFill" Color="{ThemeResource TextFillColorPrimary}" />
                        </ResourceDictionary>
                    </ResourceDictionary.ThemeDictionaries>
                    \(SliderThumb.xamlStyle)
                </ResourceDictionary>
            </Grid.Resources>
            <Grid.RowDefinitions>
                <RowDefinition Height="*" />
                <RowDefinition Height="16" />
            </Grid.RowDefinitions>
            <!-- 图表底板:.dark 样式下显示 (黑底),只覆盖图表行,到轨道顶边为止;只圆顶角,取 ControlCornerRadius 的 4 -->
            <Border Name="ChartBackdrop" CornerRadius="4,4,0,0" Background="Black" Visibility="Collapsed" />
            <!-- 图表左右各留半个滑块宽,曲线的横向行程与滑块一致 -->
            <Grid Name="ChartHost" Margin="9,0">
                <Grid Name="SingleCurves">
                    \(HistogramView.curveXAML(name: "Single", color: "{ThemeResource ChartCurveFill}", opacity: 1))
                </Grid>
                <!-- RGB 用固定的纯三原色:系统状态色里没有"蓝",SystemFillColorAttentionBrush 其实是系统强调色。
                     这里的先后只是默认值:叠放次序由代码按 channelOrder 整层重排 -->
                <Grid Name="RgbCurves">
                    \(HistogramView.curveXAML(name: "Rgb2", color: "#0000FF", opacity: 0.6))
                    \(HistogramView.curveXAML(name: "Rgb1", color: "#00FF00", opacity: 0.6))
                    \(HistogramView.curveXAML(name: "Rgb0", color: "#FF0000", opacity: 0.6))
                </Grid>
            </Grid>
            <!-- 轨道贴在图表底边之下,不压曲线 -->
            <Border Name="TrackBackground" Height="4" VerticalAlignment="Bottom" Margin="0,0,0,-4"
                    CornerRadius="2" Background="{ThemeResource SliderTrackFill}" />
            <Canvas Name="ContainerCanvas" Grid.RowSpan="2" Background="Transparent">
                <Rectangle Name="ActiveRectangle" Height="4" Fill="{ThemeResource SliderTrackValueFill}" />
                <!-- 透明 Thumb 命中面:拖动选区 = 两个滑块带着宽度整体平移 (原生拖拽管线);位置由代码更新 -->
                <Thumb Name="FillDrag" Height="32" IsTabStop="False" AutomationProperties.Name="Range">
                    <Thumb.Template>
                        <ControlTemplate TargetType="Thumb">
                            <Border Background="Transparent" />
                        </ControlTemplate>
                    </Thumb.Template>
                </Thumb>
                <Thumb Name="LowerThumb"
                       Style="{StaticResource SliderThumbStyle}"
                       IsTabStop="True" TabIndex="0"
                       AutomationProperties.Name="Lower thumb" />
                <Thumb Name="UpperThumb"
                       Style="{StaticResource SliderThumbStyle}"
                       IsTabStop="True" TabIndex="1"
                       AutomationProperties.Name="Upper thumb" />
            </Canvas>
            <!-- 自动对比度按钮:位置 (左 / 中 / 右 / 隐藏) 由代码按 autoButtonPlacement 设,默认隐藏;透明底,悬停 / 按下才显底色 (Subtle* 家族);
                 HighContrast 不写字典,回落平台定义 -->
            <Button Name="AutoButton" VerticalAlignment="Top" HorizontalAlignment="Center" Margin="4,4,4,0" Visibility="Collapsed"
                    Width="32" Height="32" MinWidth="0" MinHeight="0" Padding="0" BorderThickness="0"
                    Foreground="{ThemeResource TextFillColorSecondaryBrush}"
                    ToolTipService.ToolTip="{x:Tr Auto contrast}"
                    AutomationProperties.Name="{x:Tr Auto contrast}">
                <Button.Resources>
                    <ResourceDictionary>
                        <ResourceDictionary.ThemeDictionaries>
                            <ResourceDictionary x:Key="Light">
                                <SolidColorBrush x:Key="ButtonBackground" Color="{ThemeResource SubtleFillColorTransparent}" />
                                <SolidColorBrush x:Key="ButtonBackgroundPointerOver" Color="{ThemeResource SubtleFillColorSecondary}" />
                                <SolidColorBrush x:Key="ButtonBackgroundPressed" Color="{ThemeResource SubtleFillColorTertiary}" />
                                <SolidColorBrush x:Key="ButtonBackgroundDisabled" Color="Transparent" />
                            </ResourceDictionary>
                            <ResourceDictionary x:Key="Dark">
                                <SolidColorBrush x:Key="ButtonBackground" Color="{ThemeResource SubtleFillColorTransparent}" />
                                <SolidColorBrush x:Key="ButtonBackgroundPointerOver" Color="{ThemeResource SubtleFillColorSecondary}" />
                                <SolidColorBrush x:Key="ButtonBackgroundPressed" Color="{ThemeResource SubtleFillColorTertiary}" />
                                <SolidColorBrush x:Key="ButtonBackgroundDisabled" Color="Transparent" />
                            </ResourceDictionary>
                        </ResourceDictionary.ThemeDictionaries>
                    </ResourceDictionary>
                </Button.Resources>
                <FontIcon Glyph="&#xF4A5;" FontSize="16" />
            </Button>
        </Grid>
        """

    /// 一个通道的四条曲线,连同装它们的 Grid;`color` 是 Fill / Stroke 的属性值,`opacity` 是选区内的不透明度,选区外再打四折。
    private static func curveXAML(name: String, color: String, opacity: Double) -> String {
        """
                <Grid Name="\(name)">
                    <Polygon Name="\(name)Area" Fill="\(color)" Opacity="\(opacity * 0.4)" />
                    <Polygon Name="\(name)AreaInRange" Fill="\(color)" Opacity="\(opacity)" />
                    <Polyline Name="\(name)Line" Stroke="\(color)" StrokeThickness="1" Opacity="\(opacity * 0.4)" />
                    <Polyline Name="\(name)LineInRange" Stroke="\(color)" StrokeThickness="1" Opacity="\(opacity)" />
                </Grid>
        """
    }
}
