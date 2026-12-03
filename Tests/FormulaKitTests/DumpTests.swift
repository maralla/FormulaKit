import Foundation
import XCTest

@testable import FormulaKit

/// The layout dump is the *contract* between FormulaKit and a host: two
/// renderers of the same TeX must produce identical dumps — a string
/// comparison instead of a screenshot.
final class DumpTests: XCTestCase {
    func testDumpIsDeterministicAndDescribesTheRuns() throws {
        var o = FormulaKit.Options(fontSize: 28, mathFont: .feiMath)
        o.style = .display
        let l = try FormulaKit.layout(#"\int_Y g\,d(f_*\mu) \;=\; \int_X (g\circ f)\,d\mu ."#, options: o)

        let dump = l.layoutDump
        XCTAssertFalse(dump.isEmpty)
        XCTAssert(dump.hasPrefix("box w="), "dump must start with the root box")
        // The display integral carries its display glyph and the runs are in
        // order with their faces and baseline origins.
        XCTAssert(dump.contains("run[0] ∫ face=Size2-Regular"), "integral run missing: \(dump)")
        XCTAssert(dump.contains("ot=uni222B.dsp"), "display glyph name missing: \(dump)")
        XCTAssert(dump.contains("run[1] Y face=Math-Italic"))
        // Determinism: the same input dumps identically.
        let l2 = try FormulaKit.layout(#"\int_Y g\,d(f_*\mu) \;=\; \int_X (g\circ f)\,d\mu ."#, options: o)
        XCTAssertEqual(l2.layoutDump, dump)
    }
}
