import Testing
@testable import BarTouch

@Suite(.serialized)
struct PercentTextTests {
    @Test(arguments: [(AppLanguage.en, "42%"), (AppLanguage.tr, "%42")])
    func followsAppLanguage(language: AppLanguage, expected: String) {
        let previous = AppSettings.currentLanguage
        defer { AppSettings.currentLanguage = previous }
        AppSettings.currentLanguage = language
        #expect(percentText(42) == expected)
    }
}
