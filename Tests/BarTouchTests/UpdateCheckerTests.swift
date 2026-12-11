import Testing
@testable import BarTouch

struct UpdateCheckerTests {
    @Test(arguments: [("v0.3.0", "0.2.0", true), ("0.10.0", "0.9.1", true), ("v1.0", "0.9.9", true),
                      ("v0.2.0", "0.2.0", false), ("v0.2", "0.2.0", false), ("v0.1.9", "0.2.0", false),
                      ("nightly", "0.2.0", false)])
    func comparesVersions(tag: String, current: String, newer: Bool) {
        #expect(UpdateChecker.isNewer(tag, than: current) == newer)
    }
}
