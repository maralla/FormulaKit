import Foundation
import XCTest

@testable import FormulaKit

/// The horizontal clearance between an integral's ink and its subscript,
/// measured **within the subscript's vertical band** — the concave gap the
/// tuck exists to create. This is the defect that survived every attempt to
/// fix it by eye: the layout reserved the *text* glyph's advance while the
/// renderer drew the display glyph, leaving a hole. The test measures from
/// the same outlines the renderer draws, so a change either keeps the sign
/// and its limit nested or fails here.
final class IntegralGapTests: XCTestCase {
    override func setUp() {
        super.setUp()
        try? TestFonts.installSTIX()
    }

    /// Gap in em between the sign's ink (inside the subscript's band) and the
    /// subscript's ink, for the display integral at 28pt.
    private func gap(_ latex: String = #"\int_Y g"#, size: CGFloat = 28) throws -> CGFloat {
        guard let url = TestFonts.stixURL else { return -1 }
        let face = try TrueTypeMathFace(path: url.path)
        var options = FormulaKit.Options(fontSize: size, mathFont: .stix)
        options.style = .display
        let layout = try FormulaKit.layout(latex, options: options)
        guard
            let sign = layout.textRuns.first(where: { $0.string == "∫" }),
            let sub = layout.textRuns.first(where: { $0.string == "Y" }),
            let signGID = face.nameToGlyph["uni222B.dsp"],
            let subGID = face.cmap[0x1D44E]
        else { return -1 }
        let signScale = sign.fontSize / face.unitsPerEm
        let subScale = sub.fontSize / face.unitsPerEm
        guard
            let signPath = face.buildPath(for: signGID, scale: signScale),
            let subPath = face.buildPath(for: subGID, scale: subScale)
        else { return -1 }

        let subBBox = subPath.boundingBoxOfPath
        // The subscript's vertical band, in math y-up coordinates.
        let bandTop = sub.baselineOrigin.y + subBBox.maxY
        let bandBottom = sub.baselineOrigin.y + subBBox.minY
        var inkRightInBand: CGFloat = -.infinity
        for element in signPath.elements {
            let points: [CGPoint]
            switch element {
            case .moveTo(let p): points = [p]
            case .lineTo(let p): points = [p]
            case .quadTo(let c, let p): points = [c, p]
            case .closeSubpath: points = []
            }
            for p in points where p.y >= bandBottom && p.y <= bandTop {
                inkRightInBand = max(inkRightInBand, p.x)
            }
        }
        guard inkRightInBand.isFinite else { return -.infinity }
        let subInkLeft = sub.baselineOrigin.x + subBBox.minX
        return (subInkLeft - inkRightInBand) / options.fontSize
    }

    /// Measured against the bundled fixture font: the tucked subscript keeps a
    /// small positive clearance (0.244em). Before the tuck existed the
    /// subscript sat past the advance and the band gap was far larger; a
    /// collision would make it negative.
    func testSubscriptClearsTheSignWithoutDetaching() throws {
        let g = try gap()
        XCTAssertGreaterThan(g, 0, "subscript must not collide with the sign's ink")
        XCTAssertLessThanOrEqual(g, 0.3, "subscript must stay nested under the slant")
    }

    /// The subscript nests *inside* the sign's advance — the tuck, not the
    /// untucked placement at `advance + gap`.
    func testSubscriptSitsInsideTheAdvance() throws {
        var options = FormulaKit.Options(fontSize: 28, mathFont: .stix)
        options.style = .display
        let layout = try FormulaKit.layout(#"\int_Y g"#, options: options)
        let sign = layout.textRuns.first { $0.string == "∫" }
        let sub = layout.textRuns.first { $0.string == "Y" }
        XCTAssertNotNil(sign); XCTAssertNotNil(sub)
        XCTAssertLessThan(
            sub!.baselineOrigin.x,
            sign!.baselineOrigin.x + 28,
            "subscript must tuck left of the operator's advance"
        )
    }
}
