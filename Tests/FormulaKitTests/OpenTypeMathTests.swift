import Foundation
import XCTest

@testable import FormulaKit

final class OpenTypeMathTests: XCTestCase {
    func testSTIXMathConstants() throws {
        let url = try XCTUnwrap(TestFonts.stixURL)
        let face = try TrueTypeMathFace(path: url.path)
        let math = try XCTUnwrap(face.mathConstants)
        XCTAssertEqual(math["ScriptPercentScaleDown"], 70)
        XCTAssertEqual(math["ScriptScriptPercentScaleDown"], 55)
        XCTAssertEqual(math["AxisHeight"], 258)
        XCTAssertEqual(math["SubscriptShiftDown"], 210)
        XCTAssertEqual(math["SuperscriptShiftUp"], 360)
        XCTAssertEqual(math["FractionRuleThickness"], 68)
        XCTAssertEqual(math["RadicalRuleThickness"], 68)
        XCTAssertEqual(math["RadicalDegreeBottomRaisePercent"], 55)
    }

    func testCompositeGlyphsHaveOutlines() throws {
        let url = try XCTUnwrap(TestFonts.stixURL)
        let face = try TrueTypeMathFace(path: url.path)
        for scalar: UInt32 in [0x3A, 0x2026, 0x00E4] {
            let gid = try XCTUnwrap(face.cmap[scalar])
            let path = try XCTUnwrap(face.buildPath(for: gid, scale: 1))
            XCTAssertGreaterThan(path.elements.count, 0)
            let metrics = face.measureGlyph(
                postScriptName: face.postScriptName,
                character: String(UnicodeScalar(scalar)!),
                fontSize: 16,
                openTypeGlyphName: nil,
                isCaligraphicCapital: false,
                inkSlackPt: 0,
                isItalicSlot: false
            )
            XCTAssertNotNil(metrics)
            XCTAssertGreaterThan(metrics?.boundingBox.width ?? 0, 0)
        }
    }

    func testSTIXAndFeiMathUseTheirOwnMetrics() throws {
        let previous = MathFont.backend
        defer { MathFont.backend = previous }

        let stixFace = try TrueTypeMathFace(path: try XCTUnwrap(TestFonts.stixURL).path)
        MathFont.backend = stixFace
        let stix = STIXMathFontProvider()
        let stixMetrics = stix.metrics
        XCTAssertEqual(stixMetrics.xHeight, 0.473, accuracy: 0.005)
        XCTAssertEqual(stixMetrics.axisHeight, 0.258, accuracy: 0.001)
        XCTAssertEqual(stixMetrics.defaultRuleThickness, 0.068, accuracy: 0.001)
        XCTAssertEqual(stixMetrics.sub1, 0.210, accuracy: 0.001)
        XCTAssertEqual(stixMetrics.scriptScale, 0.70, accuracy: 0.001)
        XCTAssertEqual(stixMetrics.scriptScriptScale, 0.55, accuracy: 0.001)
        XCTAssertEqual(stix.layout.subscriptExtraGapEm, 0.040, accuracy: 0.001)
        let options = FormulaKit.Options(fontSize: 16, mathFont: .stix)
        XCTAssertEqual(options.withStyle(.script).fontSize, 11.2, accuracy: 0.001)
        XCTAssertEqual(options.withStyle(.scriptScript).fontSize, 8.8, accuracy: 0.001)

        let feiFace = try TrueTypeMathFace(path: try XCTUnwrap(FeiMath.bundledFontURL).path)
        MathFont.backend = feiFace
        let fei = FeiMathFontProvider()
        let feiMetrics = fei.metrics
        XCTAssertEqual(feiMetrics.xHeight, 0.468, accuracy: 0.005)
        XCTAssertEqual(feiMetrics.axisHeight, 0.258, accuracy: 0.001)
        XCTAssertEqual(fei.layout.subscriptExtraGapEm, 0.060, accuracy: 0.001)
        XCTAssertNotEqual(stixMetrics.xHeight, feiMetrics.xHeight)
    }
}
