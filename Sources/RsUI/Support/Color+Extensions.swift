import UWP

extension UWP.Color {
    /// 0xRRGGBB 转不透明颜色，高于 24 位的位丢弃。
    public static func make(rgb: Int) -> UWP.Color {
        UWP.Color(a: 255, r: UInt8(rgb >> 16 & 0xFF), g: UInt8(rgb >> 8 & 0xFF), b: UInt8(rgb & 0xFF))
    }
}
