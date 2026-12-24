import RsUI
import Testing
import UWP
import WinUI

@Suite
struct CornerRadiusTests {
    @Test
    func makeSetsEveryCorner() {
        let radius = WinUI.CornerRadius.make(uniformRadius: 6)
        #expect(radius == WinUI.CornerRadius(topLeft: 6, topRight: 6, bottomRight: 6, bottomLeft: 6))
    }
}

@Suite
struct ColorTests {
    @Test
    func makeReadsRRGGBB() {
        #expect(UWP.Color.make(rgb: 0x1A2B3C) == UWP.Color(a: 255, r: 0x1A, g: 0x2B, b: 0x3C))
    }

    @Test
    func makeDropsBitsAboveRGB() {
        #expect(UWP.Color.make(rgb: 0x1234_5678) == UWP.Color(a: 255, r: 0x34, g: 0x56, b: 0x78))
    }
}
