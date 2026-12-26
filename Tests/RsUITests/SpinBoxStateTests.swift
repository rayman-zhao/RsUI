import Foundation
import Testing

@testable import RsUI

@Suite struct SpinBoxStateTests {
    @Test func initClampsValueAndNormalizesDomain() {
        #expect(SpinBoxState(value: 200, minimum: 0, maximum: 100).value == 100)
        #expect(SpinBoxState(value: -5, minimum: 0, maximum: 100).value == 0)
        // 两端默认不限
        #expect(SpinBoxState(value: -1_000).value == -1_000)

        // 乱序的域自动交换，step 钳到 1
        let swapped = SpinBoxState(value: 50, minimum: 100, maximum: 0, step: -3)
        #expect(swapped.minimum == 0 && swapped.maximum == 100)
        #expect(swapped.step == 1)
        #expect(swapped.value == 50)
    }

    @Test func setValueReportsOnlyRealChanges() {
        var state = SpinBoxState(minimum: 0, maximum: 10)
        var changed = state.setValue(5)
        #expect(changed)
        #expect(state.value == 5)
        changed = state.setValue(5)
        #expect(!changed)
        // 越界的值收进范围，收进后与当前值不同仍算变化
        changed = state.setValue(99)
        #expect(changed)
        #expect(state.value == 10)
        changed = state.setValue(42)
        #expect(!changed)
    }

    @Test func stepsByStepAndStopsAtBounds() {
        var state = SpinBoxState(minimum: -3, maximum: 3, step: 2)
        var changed = state.step(up: true)
        #expect(changed)
        #expect(state.value == 2)
        // 2 + 2 越过上限，收到 3
        changed = state.step(up: true)
        #expect(changed)
        #expect(state.value == 3)
        changed = state.step(up: true)
        #expect(!changed)
        changed = state.step(up: false)
        #expect(changed)
        #expect(state.value == 1)
        changed = state.step(up: false)
        #expect(changed)
        changed = state.step(up: false)
        #expect(changed)
        #expect(state.value == -3)
        changed = state.step(up: false)
        #expect(!changed)
    }

    @Test func overflowStopsAtIntLimits() {
        var high = SpinBoxState(value: Int.max)
        var changed = high.step(up: true)
        #expect(!changed)
        #expect(high.value == Int.max)
        changed = high.step(up: false)
        #expect(changed)
        #expect(high.value == Int.max - 1)

        var low = SpinBoxState(value: Int.min)
        changed = low.step(up: false)
        #expect(!changed)
        #expect(low.value == Int.min)
        changed = low.step(up: true)
        #expect(changed)
        #expect(low.value == Int.min + 1)

        // 步长大到一越就溢出，同样停在对应的一端
        var wide = SpinBoxState(step: Int.max)
        changed = wide.step(up: true)
        #expect(changed)
        #expect(wide.value == Int.max)
        changed = wide.step(up: true)
        #expect(!changed)
        #expect(wide.value == Int.max)
        changed = wide.step(up: false)
        #expect(changed)
        #expect(wide.value == 0)
        changed = wide.step(up: false)
        #expect(changed)
        #expect(wide.value == -Int.max)
        // -Int.max - Int.max 下溢，落到下限 Int.min
        changed = wide.step(up: false)
        #expect(changed)
        #expect(wide.value == Int.min)
    }

    @Test func degenerateDomainIsPinned() {
        var state = SpinBoxState(value: 7, minimum: 5, maximum: 5)
        #expect(state.value == 5)
        var changed = state.step(up: true)
        #expect(!changed)
        changed = state.step(up: false)
        #expect(!changed)
    }

    @Test func setDomainRevalidates() {
        var state = SpinBoxState(value: 50, minimum: 0, maximum: 100, step: 10)
        // 收窄上限把值拉回
        var changed = state.setDomain(maximum: 30)
        #expect(changed)
        #expect(state.value == 30 && state.step == 10)
        // 域没碰到值时不报变化
        changed = state.setDomain(minimum: -10)
        #expect(!changed)
        // 只给一个端点且越过另一端：交换后域是 30...80，值 30 仍合法
        changed = state.setDomain(minimum: 80)
        #expect(!changed)
        #expect(state.minimum == 30 && state.maximum == 80)
        // 两个端点都给且不乱序：值不动
        changed = state.setDomain(minimum: 20, maximum: 60)
        #expect(!changed)
        #expect(state.minimum == 20 && state.maximum == 60)
        #expect(state.value == 30)
        // step 钳到 1
        changed = state.setDomain(step: 0)
        #expect(!changed)
        #expect(state.step == 1)
        changed = state.step(up: true)
        #expect(changed)
        #expect(state.value == 31)
    }

    @Test func resetTargetOfferedOnlyWhenResetWouldMoveTheValue() {
        var state = SpinBoxState(value: 12)
        // 没设归位值：没有归位按钮
        #expect(state.resetTarget(nil) == nil)
        #expect(state.resetTarget(0) == 0)
        let changed = state.setValue(0)
        #expect(changed)
        // 已经在归位值上：不再提供归位
        #expect(state.resetTarget(0) == nil)
    }

    @Test func resetTargetClampsToRange() {
        // 归位值落在范围外：按了只到最近的端点
        let state = SpinBoxState(value: 5, minimum: 1, maximum: 10)
        #expect(state.resetTarget(0) == 1)
        #expect(state.resetTarget(20) == 10)
        // 值已经停在那个端点上，往范围外归位就没有可动的
        let atBound = SpinBoxState(value: 1, minimum: 1, maximum: 10)
        #expect(atBound.resetTarget(0) == nil)
    }
}
