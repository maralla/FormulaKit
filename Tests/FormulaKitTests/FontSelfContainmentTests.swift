import Foundation
import XCTest

@testable import FormulaKit

/// Each font adapter must be **self-contained**: every glyph name its resolver
/// emits has to exist in that font's own binary. Nothing may be assumed from
/// another font's naming (the two bundled builds even name their math-italic
/// letters differently: `u1D44E` in Fei Math vs `aitalic`-less cmap-only in
/// STIX Two Math).
final class FontSelfContainmentTests: XCTestCase {
    private let bigOps: [Character] = ["∑", "∏", "∐", "∫", "∮", "∬", "∭", "⋁", "⋀", "⋂", "⋃", "⨁", "⨂", "⨄", "⨆"]
    private let delimiters: [Character] = ["(", ")", "[", "]", "{", "}", "|", "‖", "⌊", "⌋", "⌈", "⌉", "⟨", "⟩"]

    /// The adapters must not reference each other: STIX resolves its own names,
    /// Fei resolves its own. The previously shared paths are gone.
    func testDisplayIntegralsUseEachFontsOwnNames() throws {
        XCTAssertEqual(
            STIX.openTypeGlyphName(logicalFontName: "Size2-Regular", character: "∫", textMode: false),
            "uni222B.dsp"
        )
        XCTAssertEqual(
            FeiMath.openTypeGlyphName(logicalFontName: "Size2-Regular", character: "∑", textMode: false),
            "uni2211.s1"
        )
    }
}
