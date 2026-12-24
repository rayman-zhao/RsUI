import WinUI

extension CornerRadius {
    /// 原生 CornerRadius 的单参构造 (四角等大)：投影只带了四参的那一个。
    public static func make(uniformRadius: Double) -> CornerRadius {
        CornerRadius(topLeft: uniformRadius, topRight: uniformRadius, bottomRight: uniformRadius, bottomLeft: uniformRadius)
    }
}
