import CoreGraphics
import Testing
@testable import Nooksi

struct MenuBarGapTests {
    /// Real widths of a 1440 pt wide display, from right to left.
    private let widths: [CGFloat] = [143, 42, 40, 74, 31, 38, 33, 32, 38, 33, 44, 40, 35]

    @Test func itemsPartAtTheFirstOneThatFits() {
        let gap = MenuBarGap.resolve(widths: widths, screenMaxX: 1_440, island: 549...891)
        #expect(gap == .init(trailing: 892, width: 343, isNeeded: true))
    }

    @Test func fewItemsNeedNoGap() {
        #expect(!MenuBarGap.resolve(widths: [143, 42], screenMaxX: 1_440, island: 549...891).isNeeded)
        #expect(!MenuBarGap.resolve(widths: [], screenMaxX: 1_440, island: 549...891).isNeeded)
    }

    /// A narrow item must not jump back past a wide one that did not fit.
    @Test func orderIsKept() {
        let gap = MenuBarGap.resolve(widths: [300, 300, 10], screenMaxX: 1_440, island: 549...891)
        #expect(gap.trailing == 1_140)
    }
}
