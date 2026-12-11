import Testing
@testable import BarTouch

struct NetworkTotalsTests {
    @Test func readsSixtyFourBitCounters() {
        #expect(SystemStats.networkTotals() != nil)
    }
}
