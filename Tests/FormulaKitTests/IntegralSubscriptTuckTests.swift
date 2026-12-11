import Foundation
import XCTest

@testable import FormulaKit

/// The integral subscript must **tuck** under the sign's slant (TeX Rule 18):
/// it is kerned left by the operator's italic metric instead of sitting past
/// the advance. Ground truth, measured from rendered references at 28pt:
/// MathJax (STIX-Web) places the subscript baseline at 0.585em; KaTeX applies
/// `margin-left: -0.4445em` in display and `-0.1945em` inline. Vertical
/// placement was verified against the same renderers (Y ink bottom 0.945em
/// below the baseline vs 0.958em here).
final class IntegralSubscriptTuckTests: XCTestCase {
    private func installFace() throws {
        try TestFonts.installSTIX()
    }

    private func runs(_ tex: String, display: Bool) -> [MathTextRun] {
        var options = FormulaKit.Options(fontSize: 28, mathFont: .stix)
        options.style = display ? .display : .text
        return (try? FormulaKit.layout(tex, options: options))?.textRuns ?? []
    }

    func testDisplaySubscriptTucksUnderTheSlant() throws {
        try installFace()
        let y = runs(#"\int_Y g"#, display: true).first { $0.string == "Y" }
        XCTAssertNotNil(y)
        // Tuck target: display advance (1.032em) - 0.4445em = 0.5875em = 16.45pt.
        XCTAssertEqual(y!.baselineOrigin.x, 16.45, accuracy: 0.3, "subscript must nest under the slant")
        // Foot placement from STIX's own MATH metrics: SubscriptShiftDown
        // (0.210em) and x-height (0.473em), not the old Computer Modern
        // constants (0.150em / 0.431em).
        XCTAssertEqual(y!.baselineOrigin.y, -28.756, accuracy: 0.3)
    }

    func testBothScriptsTuckTheSubscript() throws {
        try installFace()
        let rs = runs(#"\int_Y^2 g"#, display: true)
        let y = rs.first { $0.string == "Y" }
        XCTAssertNotNil(y)
        XCTAssertEqual(y!.baselineOrigin.x, 16.45, accuracy: 0.3)
    }

    func testInlineSubscriptTucksToo() throws {
        try installFace()
        let y = runs(#"\int_Y g"#, display: false).first { $0.string == "Y" }
        XCTAssertNotNil(y)
        // Inline advance 0.684em - 0.1945em (small-sign metric) = 0.4895em = 13.7pt.
        // The full display tuck would over-kern the small sign to a zero/negative gap.
        XCTAssertEqual(y!.baselineOrigin.x, 13.71, accuracy: 0.3)
    }

    /// The metric belongs to the font layer (see ``STIX/bigOperatorSubTuckEm``):
    /// the layout only asks the provider. The values are the TeX cmex10/cmsy10
    /// italic metrics that KaTeX and MathJax reproduce.
    func testProviderOwnsTheMetric() {
        let stix = STIXMathFontProvider()
        XCTAssertEqual(stix.bigOperatorSubTuckEm(character: "∫", displayStyle: true), 0.4445)
        XCTAssertEqual(stix.bigOperatorSubTuckEm(character: "∫", displayStyle: false), 0.1945)
        XCTAssertEqual(stix.bigOperatorSubTuckEm(character: "∮", displayStyle: true), 0.4445)
        XCTAssertEqual(stix.bigOperatorSubTuckEm(character: "∑", displayStyle: true), 0)
        XCTAssertEqual(stix.bigOperatorSubTuckEm(character: "∑", displayStyle: false), 0)
    }

    func testNonIntegralOperatorsDoNotTuck() throws {
        try installFace()
        // \sum keeps its subscript at the advance (its MATH italic metric is small).
        let sumRuns = runs(#"\sum_Y g"#, display: true)
        let sum = sumRuns.first { $0.string == "∑" }
        let y = sumRuns.first { $0.string == "Y" }
        XCTAssertNotNil(sum); XCTAssertNotNil(y)
        XCTAssertGreaterThan(y!.baselineOrigin.x, sum!.baselineOrigin.x, "\\sum subscript stays outside the sign")
    }
}
