import Foundation
import XCTest

@testable import FormulaKit

final class EvaluateTests: XCTestCase {

    private func ev(_ src: String, _ vars: [String: Double] = [:]) throws -> Double {
        try FormulaKit.evaluate(src, vars)
    }

    // MARK: - Arithmetic

    func testArithmetic() throws {
        XCTAssertEqual(try ev("1 + 2"), 3, accuracy: 1e-12)
        XCTAssertEqual(try ev("2 * 3 + 4"), 10, accuracy: 1e-12)
        XCTAssertEqual(try ev("2 + 3 * 4"), 14, accuracy: 1e-12)
        XCTAssertEqual(try ev("10 / 4"), 2.5, accuracy: 1e-12)
        XCTAssertEqual(try ev("2^10"), 1024, accuracy: 1e-12)
        XCTAssertEqual(try ev("2^{10}"), 1024, accuracy: 1e-12)
        XCTAssertEqual(try ev("-3 + 1"), -2, accuracy: 1e-12)
        XCTAssertEqual(try ev("3 - -2"), 5, accuracy: 1e-12)
    }

    func testVariables() throws {
        XCTAssertEqual(try ev("x", ["x": 3.5]), 3.5, accuracy: 1e-12)
        XCTAssertEqual(try ev("2x", ["x": 4]), 8, accuracy: 1e-12)
        XCTAssertEqual(try ev("x^2 + 1", ["x": 3]), 10, accuracy: 1e-12)
        XCTAssertEqual(try ev("x y", ["x": 2, "y": 5]), 10, accuracy: 1e-12)
        XCTAssertEqual(try ev("(x + 1)(x - 1)", ["x": 3]), 8, accuracy: 1e-12)
    }

    func testConstants() throws {
        XCTAssertEqual(try ev("\\pi"), .pi, accuracy: 1e-12)
        XCTAssertEqual(try ev("2\\pi"), 2 * .pi, accuracy: 1e-12)
        XCTAssertEqual(try ev("e"), M_E, accuracy: 1e-12)
    }

    // MARK: - Fractions, roots, scripts

    func testFractions() throws {
        XCTAssertEqual(try ev("\\frac{1}{2}"), 0.5, accuracy: 1e-12)
        XCTAssertEqual(try ev("\\frac12"), 0.5, accuracy: 1e-12)
        XCTAssertEqual(try ev("\\dfrac{3}{4}"), 0.75, accuracy: 1e-12)
        XCTAssertEqual(try ev("1 + \\frac{1}{2}"), 1.5, accuracy: 1e-12)
        XCTAssertEqual(try ev("\\frac{x+1}{2}", ["x": 3]), 2, accuracy: 1e-12)
        XCTAssertEqual(try ev("\\frac{1}{2} + \\frac{1}{3}"), 5.0 / 6.0, accuracy: 1e-12)
    }

    func testRoots() throws {
        XCTAssertEqual(try ev("\\sqrt{16}"), 4, accuracy: 1e-12)
        XCTAssertEqual(try ev("\\sqrt[3]{8}"), 2, accuracy: 1e-12)
        XCTAssertEqual(try ev("\\sqrt{x}", ["x": 9]), 3, accuracy: 1e-12)
    }

    func testPowers() throws {
        XCTAssertEqual(try ev("e^{-x^2}", ["x": 1]), exp(-1), accuracy: 1e-12)
        XCTAssertEqual(try ev("2^{x}", ["x": 3]), 8, accuracy: 1e-12)
        XCTAssertEqual(try ev("x^{2} + x", ["x": 2]), 6, accuracy: 1e-12)
    }

    // MARK: - Functions

    func testFunctions() throws {
        XCTAssertEqual(try ev("\\sin(x)", ["x": 0]), 0, accuracy: 1e-12)
        XCTAssertEqual(try ev("\\sin(x)", ["x": .pi / 2]), 1, accuracy: 1e-12)
        XCTAssertEqual(try ev("\\cos(0)"), 1, accuracy: 1e-12)
        XCTAssertEqual(try ev("\\sin x", ["x": .pi / 2]), 1, accuracy: 1e-12)
        XCTAssertEqual(try ev("\\exp(1)"), M_E, accuracy: 1e-12)
        XCTAssertEqual(try ev("\\ln(e)"), 1, accuracy: 1e-12)
        XCTAssertEqual(try ev("\\log(100)"), 2, accuracy: 1e-12)
        XCTAssertEqual(try ev("\\log_2 x", ["x": 8]), 3, accuracy: 1e-12)
        XCTAssertEqual(try ev("\\tanh(0)"), 0, accuracy: 1e-12)
        XCTAssertEqual(try ev("\\sqrt{\\frac{1}{4}}"), 0.5, accuracy: 1e-12)
    }

    func testFunctionPowers() throws {
        XCTAssertEqual(try ev("\\sin^2 x", ["x": .pi / 2]), 1, accuracy: 1e-12)
        XCTAssertEqual(try ev("\\sin^2 x + \\cos^2 x", ["x": 0.7]), 1, accuracy: 1e-12)
    }

    func testMinMax() throws {
        XCTAssertEqual(try ev("\\max(x, y)", ["x": 1, "y": 3]), 3, accuracy: 1e-12)
        XCTAssertEqual(try ev("\\min(x, y)", ["x": 1, "y": 3]), 1, accuracy: 1e-12)
        XCTAssertEqual(try ev("\\max(1, 2, 3)"), 3, accuracy: 1e-12)
    }

    // MARK: - Named operators

    func testOperatorName() throws {
        XCTAssertEqual(
            try ev("\\operatorname{softmax}(x)", ["x": 0]),
            0.5,
            accuracy: 1e-12
        )
        XCTAssertEqual(
            try ev("\\operatorname{sigmoid}(x)", ["x": 2]),
            1 / (1 + exp(-2)),
            accuracy: 1e-12
        )
        XCTAssertEqual(
            try ev("\\operatorname{relu}(x)", ["x": -3]),
            0,
            accuracy: 1e-12
        )
    }

    func testSoftmaxFormula() throws {
        // softmax(x) = e^x / (1 + e^x)
        let src = "\\frac{e^{x}}{1 + e^{x}}"
        for x in [-3.0, -0.5, 0.0, 0.5, 3.0] {
            XCTAssertEqual(try ev(src, ["x": x]), 1 / (1 + exp(-x)), accuracy: 1e-12)
        }
    }

    // MARK: - Sums and products

    func testSums() throws {
        XCTAssertEqual(try ev("\\sum_{i=1}^{10} i"), 55, accuracy: 1e-9)
        XCTAssertEqual(try ev("\\sum_{i=1}^{4} i^2"), 30, accuracy: 1e-9)
        XCTAssertEqual(try ev("\\sum_{i=0}^{3} x_i", ["x_0": 1, "x_1": 2, "x_2": 3, "x_3": 4]), 10, accuracy: 1e-9)
    }

    func testProducts() throws {
        XCTAssertEqual(try ev("\\prod_{i=1}^{4} i"), 24, accuracy: 1e-9)
    }

    func testSoftmaxOverClasses() throws {
        // softmax_i = e^{x_i} / \sum_j e^{x_j}
        let src = "\\frac{e^{x_i}}{\\sum_{j=1}^{3} e^{x_j}}"
        let vars = ["x_1": 1.0, "x_2": 2.0, "x_3": 3.0]
        let denom = exp(1.0) + exp(2.0) + exp(3.0)
        for (i, xi) in [1.0, 2.0, 3.0].enumerated() {
            var v = vars
            v["x_i"] = xi
            XCTAssertEqual(try ev(src, v), exp(xi) / denom, accuracy: 1e-9, "class \(i + 1)")
        }
    }

    // MARK: - Delimiters and comparisons

    func testLeftRight() throws {
        XCTAssertEqual(try ev("\\left( \\frac{1}{2} \\right)"), 0.5, accuracy: 1e-12)
        XCTAssertEqual(try ev("\\left( x + 1 \\right)^2", ["x": 1]), 4, accuracy: 1e-12)
    }

    func testComparisons() throws {
        XCTAssertEqual(try ev("x > 0", ["x": 1]), 1, accuracy: 1e-12)
        XCTAssertEqual(try ev("x > 0", ["x": -1]), 0, accuracy: 1e-12)
        XCTAssertEqual(try ev("x \\le 1", ["x": 1]), 1, accuracy: 1e-12)
    }

    // MARK: - Unbound names

    func testUnboundIsNaNByDefault() throws {
        XCTAssertTrue(try ev("nope + 1").isNaN)
        XCTAssertTrue(try ev("x", [:]).isNaN)
    }

    func testErrorOnUnbound() {
        XCTAssertThrowsError(
            try FormulaKit.evaluate("nope + 1", variables: [:], errorOnUnbound: true)
        ) { error in
            XCTAssertTrue(error is EvaluateError)
        }
    }

    // MARK: - Whole formulas

    func testGaussian() throws {
        for x in [-2.0, 0.0, 2.0] {
            XCTAssertEqual(try ev("e^{-x^2}", ["x": x]), exp(-x * x), accuracy: 1e-12)
        }
    }

    func testSigmoidDerivative() throws {
        // d/dx sigmoid = sigmoid (1 - sigmoid)
        for x in [-1.0, 0.0, 1.5] {
            let s = 1 / (1 + exp(-x))
            XCTAssertEqual(try ev("\\frac{e^{x}}{(1 + e^{x})^2}", ["x": x]), s * (1 - s), accuracy: 1e-12)
        }
    }
}
