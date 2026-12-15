import Foundation
import XCTest

@testable import FormulaKit

/// Lays out a real transcript's formulas with `TrueTypeMathFace` installed as
/// the metrics backend. If any of them throws, a host's `try?` swallows it
/// and silently falls back to text — which is exactly what happened.
final class FaceCorpusTests: XCTestCase {
    private static let face: TrueTypeMathFace? = {
        guard
            let url = Bundle.module.url(
                forResource: "FeiMath-Regular",
                withExtension: "ttf",
                subdirectory: "Fixtures"
            )
        else {
            return nil
        }
        return try? TrueTypeMathFace(path: url.path)
    }()

    private let corpus = [
        #"(X,\Sigma)"#, #"(Y,\mathcal{T})"#, #"f\colon X\to Y"#, #"f_*\mu"#,
        #"(f_*\mu)(B) \;=\; \mu\big(f^{-1}(B)\big), \qquad B\in\mathcal{T}."#,
        #"f^{-1}(B)\in\Sigma"#, #"f_*\mu(Y)=\mu(X)"#, #"\Rightarrow"#,
        #"g\colon Y\to\mathbb{R}"#, #"g\circ f\in L^1(\mu)"#,
        #"\int_Y g \,d(f_*\mu) \;=\; \int_X (g\circ f)\,d\mu ."#,
        #"(g\circ f)_*\mu = g_*(f_*\mu)"#, #"(\mathrm{id})_*\mu=\mu"#,
        #"(f_*\mu)(Y\setminus f(X))=0"#, #"\mu\ll\nu \Rightarrow f_*\mu \ll f_*\nu"#,
        #"\sigma(f)=f^{-1}(\mathcal{T})"#, #"C^1"#, #"\mu=\rho\,dx"#,
        #"\rho(f^{-1}(y))\,\lvert\det Df^{-1}(y)\rvert"#,
        #"f_*\delta_x = \delta_{f(x)}"#, #"X=[0,1]"#, #"f(x)=x^2"#,
        #"\frac{1}{2\sqrt{y}}"#, #"x\mapsto\sqrt{x}"#,
        #"\frac{1}{2\sqrt{y}}\mathbf{1}_{[0,1]}(y)"#,
        #"\lambda\{x:x^2\le y\}=\sqrt{y}"#, #"\sum_{i=1}^{n} x_i"#,
        #"\big(\partial_t+V_{[\eta]}\cdot\nabla\big)u"#,
    ]

    func testEveryFormulaLaysOutWithTheFace() throws {
        let face = try XCTUnwrap(Self.face, "face did not load")
        MathFont.backend = face
        var failures: [String] = []
        for latex in corpus {
            for display in [true, false] {
                var o = FormulaKit.Options(fontSize: 28, mathFont: .feiMath)
                o.style = display ? .display : .text
                do { _ = try FormulaKit.layout(latex, options: o) } catch {
                    failures.append("\(display ? "D" : "T") \(latex) -> \(error)")
                }
            }
        }
        XCTAssertTrue(
            failures.isEmpty,
            "\(failures.count) formula(s) failed with the face installed:\n"
                + failures.joined(separator: "\n")
        )
    }
}
