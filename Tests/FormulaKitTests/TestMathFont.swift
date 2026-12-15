import Foundation
import XCTest

@testable import FormulaKit

/// The fonts tests measure with. FormulaKit ships exactly one *product* font —
/// its own, **FeiMath** — which is therefore always available. STIX Two Math
/// is **test data** (`Fixtures/`): the library does not ship it, but the tests
/// always have it, so the STIX-specific layout regressions run everywhere.
enum TestFonts {
    /// FormulaKit's own bundled face — always present.
    static var feiURL: URL? {
        Bundle.module.url(forResource: "FeiMath-Regular", withExtension: "ttf")
    }

    /// Installs FormulaKit's own face as the measuring backend.
    static func installFei() throws {
        let url = try XCTUnwrap(feiURL, "FeiMath-Regular.ttf missing from Resources")
        MathFont.backend = try TrueTypeMathFace(path: url.path)
    }

    /// The STIX test fixture — test data, not a shipped resource.
    static var stixURL: URL? {
        Bundle.module.url(
            forResource: "STIXTwoMath-Regular",
            withExtension: "ttf",
            subdirectory: "Fixtures"
        )
    }

    /// Installs the STIX fixture as the measuring backend.
    static func installSTIX() throws {
        let url = try XCTUnwrap(stixURL, "STIX fixture missing from TestResources")
        MathFont.backend = try TrueTypeMathFace(path: url.path)
    }
}
